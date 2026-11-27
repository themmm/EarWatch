import AppKit
import EarWatchCore
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    private(set) var connection: ConnectionState = .waiting
    private(set) var batteryPercent: Int?
    /// The latest "as shown" picture for the live view.
    private(set) var liveImage: CGImage?
    private(set) var recordingStartedAt: Date?
    private(set) var lastCapture: CaptureResult?
    /// A short message shown briefly over the live view.
    private(set) var notice: String?

    private(set) var liveView: LiveViewState {
        didSet {
            if liveView.persisted != oldValue.persisted { Preferences.liveView = liveView.persisted }
        }
    }

    var saveMode: SaveMode {
        didSet { Preferences.saveMode = saveMode }
    }

    private(set) var saveFolder: URL {
        didSet { Preferences.saveFolder = saveFolder }
    }

    var isRecording: Bool { recordingStartedAt != nil }
    var isConnected: Bool { connection == .connected }

    @ObservationIgnored private let pipeline = FramePipeline()
    @ObservationIgnored private var link: EarCameraLink!
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init() {
        liveView = LiveViewState(restoring: Preferences.liveView)
        saveMode = Preferences.saveMode
        saveFolder = Preferences.saveFolder
        link = EarCameraLink { [weak self] event in
            // The main queue keeps events in order (lost before waiting, frames in sequence).
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event) } }
        }
        link.start()
    }

    // MARK: - Ear camera

    private func handle(_ event: EarCameraEvent) {
        switch event {
        case .connectionChanged(let state):
            if state == .lost, isRecording {
                stopRecording(notice: "Connection lost. Recording saved.")
            }
            connection = state
            if state != .connected { liveImage = nil }
        case .frame(let frame):
            liveView.apply(.accelerometer(frame.accelerometer))
            pipeline.process(frame, parameters: RenderParameters(liveView)) { [weak self] image in
                guard let self, self.isConnected else { return }
                self.liveImage = image
            }
        case .battery(let percent):
            batteryPercent = percent
        case .cameraButtonPressed:
            takePhoto()
        }
    }

    /// Stops the stream cleanly (and finishes a running recording) before the app quits.
    func prepareForQuit(completion: @escaping @MainActor () -> Void) {
        let group = DispatchGroup()
        if isRecording {
            group.enter()
            recordingStartedAt = nil
            pipeline.stopRecording { _ in group.leave() }
        }
        group.enter()
        link.stop { group.leave() }
        group.notify(queue: .main) { MainActor.assumeIsolated { completion() } }
    }

    // MARK: - Live view

    func apply(_ action: LiveViewAction) {
        liveView.apply(action)
    }

    // MARK: - Captures

    func takePhoto() {
        guard isConnected else { return }
        let url: URL
        do { url = try nextCaptureURL(extension: "jpg") } catch { return show(error) }
        pipeline.takePhoto(mode: saveMode, to: url) { [weak self] result in
            Task { @MainActor in self?.finishedCapture(result) }
        }
    }

    func toggleRecording() {
        if isRecording { stopRecording(notice: nil) } else { startRecording() }
    }

    private func startRecording() {
        guard isConnected else { return }
        let url: URL
        do { url = try nextCaptureURL(extension: "mp4") } catch { return show(error) }
        // Counts as recording right away, so a connection loss or quit before the writer is
        // ready still stops it (the pipeline handles start and stop in order).
        recordingStartedAt = .now
        pipeline.startRecording(mode: saveMode, to: url) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                self?.recordingStartedAt = nil
                self?.show(error)
            }
        }
    }

    private func stopRecording(notice: String?) {
        guard isRecording else { return }
        recordingStartedAt = nil
        pipeline.stopRecording { [weak self] result in
            Task { @MainActor in
                self?.finishedCapture(result)
                if let notice, case .success = result { self?.show(notice: notice) }
            }
        }
    }

    private func finishedCapture(_ result: Result<CaptureResult, Error>) {
        switch result {
        case .success(let capture): lastCapture = capture
        case .failure(let error): show(error)
        }
    }

    func revealLastCapture() {
        guard let url = lastCapture?.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Save location

    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = saveFolder
        panel.prompt = "Choose"
        panel.message = "Choose where EarWatch saves photos and recordings."
        if panel.runModal() == .OK, let url = panel.url { saveFolder = url }
    }

    func showSaveFolderInFinder() {
        try? FileManager.default.createDirectory(at: saveFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(saveFolder)
    }

    private func nextCaptureURL(extension fileExtension: String) throws -> URL {
        try FileManager.default.createDirectory(at: saveFolder, withIntermediateDirectories: true)
        return CaptureNaming.uniqueURL(in: saveFolder, date: .now, fileExtension: fileExtension)
    }

    // MARK: - Notices

    private func show(_ error: Error) {
        show(notice: error.localizedDescription)
    }

    private func show(notice text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}

/// Captures are named like macOS screenshots: "EarWatch 2026-11-27 at 18.42.05.jpg".
enum CaptureNaming {
    static func baseName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "EarWatch \(formatter.string(from: date))"
    }

    static func uniqueURL(in folder: URL, date: Date, fileExtension: String) -> URL {
        let base = baseName(for: date)
        var url = folder.appendingPathComponent(base).appendingPathExtension(fileExtension)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(counter))").appendingPathExtension(fileExtension)
            counter += 1
        }
        return url
    }
}

/// What EarWatch remembers across launches, in user defaults.
@MainActor
enum Preferences {
    private static let defaults = UserDefaults.standard

    static var liveView: LiveViewPreferences {
        get {
            defaults.data(forKey: "liveView").flatMap { try? JSONDecoder().decode(LiveViewPreferences.self, from: $0) }
                ?? LiveViewPreferences()
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "liveView") }
    }

    static var saveMode: SaveMode {
        get { defaults.string(forKey: "saveMode").flatMap(SaveMode.init(rawValue:)) ?? .asShown }
        set { defaults.set(newValue.rawValue, forKey: "saveMode") }
    }

    static var saveFolder: URL {
        get {
            defaults.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("EarWatch", isDirectory: true)
        }
        set { defaults.set(newValue.path, forKey: "saveFolder") }
    }
}
