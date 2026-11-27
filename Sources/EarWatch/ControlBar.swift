import EarWatchCore
import SwiftUI

/// Floating glass control bar: Photo, Record, Rotation lock, Adjustments, More.
struct ControlBar: View {
    let model: AppModel
    @State private var showsAdjustments = false
    @State private var showsMore = false

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button { model.takePhoto() } label: {
                    Label("Photo", systemImage: "camera.fill")
                }
                .help("Take photo (Space)")
                .disabled(!model.isConnected)

                Button { model.toggleRecording() } label: {
                    Label(model.isRecording ? "Stop" : "Record",
                          systemImage: model.isRecording ? "stop.fill" : "record.circle")
                }
                .tint(model.isRecording ? .red : nil)
                .help(model.isRecording ? "Stop recording (R)" : "Start recording (R)")
                .disabled(!model.isConnected && !model.isRecording)

                Button { model.apply(.toggleRotationLock) } label: {
                    Label("Rotation Lock",
                          systemImage: model.liveView.isRotationLocked ? "lock.rotation" : "arrow.trianglehead.2.clockwise.rotate.90")
                }
                .tint(model.liveView.isRotationLocked ? .accentColor : nil)
                .help(model.liveView.isRotationLocked ? "Unlock rotation (L)" : "Lock rotation (L)")

                Button { showsAdjustments.toggle() } label: {
                    Label("Adjustments", systemImage: "slider.horizontal.3")
                }
                .help("Adjustments")
                .popover(isPresented: $showsAdjustments, arrowEdge: .top) {
                    AdjustmentsPopover(model: model)
                }

                Button { showsMore.toggle() } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .help("Save options")
                .popover(isPresented: $showsMore, arrowEdge: .top) {
                    SaveOptionsPopover(model: model)
                }
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .controlSize(.extraLarge)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }
}

struct AdjustmentsPopover: View {
    let model: AppModel

    var body: some View {
        let state = model.liveView
        Form {
            Section {
                LabeledContent("Zoom") {
                    HStack {
                        Slider(value: binding(state.zoom) { .setZoom($0) }, in: LiveViewState.zoomRange)
                        Text(String(format: "%.1f×", state.zoom))
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Mirror", isOn: Binding(get: { state.isMirrored }, set: { _ in model.apply(.toggleMirror) }))
                LabeledContent("Brightness") {
                    Slider(value: binding(state.brightness) { .setBrightness($0) }, in: LiveViewState.brightnessRange)
                }
                LabeledContent("Contrast") {
                    Slider(value: binding(state.contrast) { .setContrast($0) }, in: LiveViewState.contrastRange)
                }
            }
            Section("Rotation") {
                LabeledContent("Manual rotation") {
                    HStack {
                        Slider(value: binding(state.manualRotation) { .setManualRotation($0) }, in: -180...180)
                        Text("\(Int(state.manualRotation.rounded()))°")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                HStack {
                    Button("Set Upright") { model.apply(.setUpright) }
                        .help("Declare the ear camera's current orientation as upright (U)")
                    Button("Reset Rotation") { model.apply(.resetRotation) }
                        .help("Set manual rotation back to zero (0)")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
    }

    private func binding(_ value: Double, _ action: @escaping (Double) -> LiveViewAction) -> Binding<Double> {
        Binding(get: { value }, set: { model.apply(action($0)) })
    }
}

struct SaveOptionsPopover: View {
    let model: AppModel

    var body: some View {
        Form {
            Picker("Save as", selection: Binding(get: { model.saveMode }, set: { model.saveMode = $0 })) {
                ForEach(SaveMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("As shown: rotation, adjustments and round field of view applied. Original: the ear camera's unaltered picture.")
            Section("Save location") {
                Text(model.saveFolder.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Change…") { model.chooseSaveFolder() }
                    Button("Show in Finder") { model.showSaveFolderInFinder() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 340)
    }
}
