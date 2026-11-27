import CoreImage
import EarWatchCore
import Foundation
import os

/// How captures are saved.
enum SaveMode: String, CaseIterable, Sendable {
    /// Rotation, adjustments and the round field of view applied (square).
    case asShown
    /// The ear camera's unaltered picture (640×480).
    case original

    var title: String {
        switch self {
        case .asShown: "As shown"
        case .original: "Original"
        }
    }
}

/// A finished capture, for the last-capture thumbnail.
struct CaptureResult: Sendable {
    let url: URL
    let thumbnail: CGImage?
}

/// Decodes and renders frames off the main thread, and feeds the recording writer.
/// All state lives on one serial queue; frames that arrive while it is busy are skipped.
final class FramePipeline: @unchecked Sendable {
    private let queue = DispatchQueue(label: "EarWatch.FramePipeline", qos: .userInteractive)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let renderer = LiveViewRenderer()
    private let autoEnhancer = AutoEnhancer()

    // Queue-confined state.
    private var lastJPEG: Data?
    private var lastRendered: CGImage?
    private var recording: (writer: RecordingWriter, mode: SaveMode, thumbnail: CGImage?)?
    private struct Pending: Sendable {
        var frame: EarCameraFrame
        var parameters: RenderParameters
        var arrival: ContinuousClock.Instant
        var display: @MainActor @Sendable (CGImage) -> Void
    }

    /// The newest frame not yet rendered, and whether a drain is already scheduled.
    private let pendingFrame = OSAllocatedUnfairLock<(pending: Pending?, isDraining: Bool)>(initialState: (nil, false))

    /// Renders `frame` and calls `display` on the main actor with the "as shown" picture.
    /// If rendering falls behind, older frames are replaced by newer ones.
    func process(
        _ frame: EarCameraFrame, parameters: RenderParameters,
        display: @escaping @MainActor @Sendable (CGImage) -> Void
    ) {
        let shouldSchedule = pendingFrame.withLock { state in
            state.pending = Pending(frame: frame, parameters: parameters, arrival: .now, display: display)
            defer { state.isDraining = true }
            return !state.isDraining
        }
        guard shouldSchedule else { return }
        queue.async { [self] in
            while let next = pendingFrame.withLock({ state -> Pending? in
                defer { state.pending = nil }
                if state.pending == nil { state.isDraining = false }
                return state.pending
            }) {
                if let image = render(next.frame, next.parameters, arrival: next.arrival) {
                    let display = next.display
                    DispatchQueue.main.async { MainActor.assumeIsolated { display(image) } }
                }
            }
        }
    }

    private func render(_ frame: EarCameraFrame, _ parameters: RenderParameters, arrival: ContinuousClock.Instant) -> CGImage? {
        guard let picture = renderer.decode(frame.jpeg) else { return nil } // corrupt JPEG: skip silently
        let enhanced = parameters.isAutoEnhanced ? autoEnhancer.apply(to: picture) : picture
        let shown = renderer.asShown(enhanced, parameters)
        guard let image = context.createCGImage(shown, from: shown.extent) else { return nil }
        lastJPEG = frame.jpeg
        lastRendered = image
        if let recording {
            let source = recording.mode == .asShown ? shown : picture
            recording.writer.append(source, at: arrival, context: context)
            if recording.thumbnail == nil {
                self.recording?.thumbnail = recording.mode == .asShown ? image : context.createCGImage(picture, from: picture.extent)
            }
        }
        return image
    }

    func takePhoto(mode: SaveMode, to url: URL, completion: @escaping @Sendable (Result<CaptureResult, Error>) -> Void) {
        queue.async { [self] in
            completion(Result {
                switch mode {
                case .asShown:
                    guard let image = lastRendered else { throw CaptureError.noPicture }
                    try PhotoWriter.write(image, to: url)
                    return CaptureResult(url: url, thumbnail: image)
                case .original:
                    guard let jpeg = lastJPEG else { throw CaptureError.noPicture }
                    try PhotoWriter.write(jpeg, to: url)
                    let thumbnail = renderer.decode(jpeg).flatMap { context.createCGImage($0, from: $0.extent) }
                    return CaptureResult(url: url, thumbnail: thumbnail)
                }
            })
        }
    }

    func startRecording(mode: SaveMode, to url: URL, completion: @escaping @Sendable (Error?) -> Void) {
        queue.async { [self] in
            do {
                let size = switch mode {
                case .asShown: CGSize(width: LiveViewRenderer.outputSide, height: LiveViewRenderer.outputSide)
                case .original: CGSize(width: 640, height: 480)
                }
                recording = (try RecordingWriter(url: url, size: size), mode, nil)
                completion(nil)
            } catch {
                completion(error)
            }
        }
    }

    func stopRecording(completion: @escaping @Sendable (Result<CaptureResult, Error>) -> Void) {
        queue.async { [self] in
            guard let recording else { return completion(.failure(CaptureError.noPicture)) }
            self.recording = nil
            let thumbnail = recording.thumbnail
            recording.writer.finish { result in
                completion(result.map { CaptureResult(url: $0, thumbnail: thumbnail) })
            }
        }
    }
}
