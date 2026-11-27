import AppKit
import EarWatchCore
import SwiftUI

@main
struct EarWatchApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Window("EarWatch", id: "main") {
            ContentView(model: appDelegate.model)
                .frame(minWidth: 520, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 880, height: 960)
        .commands { EarWatchCommands(model: appDelegate.model) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.prepareForQuit { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

/// Keyboard shortcuts: Space photo, R record, L rotation lock, U set upright, 0 reset rotation,
/// ⌘+/⌘- zoom, M mirror.
struct EarWatchCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Camera") {
            Button("Take Photo") { model.takePhoto() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!model.isConnected)
            Button(model.isRecording ? "Stop Recording" : "Start Recording") { model.toggleRecording() }
                .keyboardShortcut("r", modifiers: [])
                .disabled(!model.isConnected && !model.isRecording)
            Divider()
            Button("Show Captures in Finder") { model.showSaveFolderInFinder() }
        }
        CommandGroup(after: .toolbar) {
            Button(model.liveView.isRotationLocked ? "Unlock Rotation" : "Lock Rotation") {
                model.apply(.toggleRotationLock)
            }
            .keyboardShortcut("l", modifiers: [])
            Button("Set Upright") { model.apply(.setUpright) }
                .keyboardShortcut("u", modifiers: [])
            Button("Reset Rotation") { model.apply(.resetRotation) }
                .keyboardShortcut("0", modifiers: [])
            Divider()
            Button("Zoom In") { model.apply(.zoomIn) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out") { model.apply(.zoomOut) }
                .keyboardShortcut("-", modifiers: .command)
            Button(model.liveView.isMirrored ? "Unmirror" : "Mirror") { model.apply(.toggleMirror) }
                .keyboardShortcut("m", modifiers: [])
            Divider()
        }
    }
}
