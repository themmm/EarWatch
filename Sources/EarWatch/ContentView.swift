import EarWatchCore
import SwiftUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Group {
                if model.isConnected, let image = model.liveImage {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(Circle())
                        .shadow(color: .white.opacity(0.06), radius: 30)
                } else {
                    WaitingPlaceholder(connection: model.connection)
                }
            }
            .padding(.top, 64)
            .padding(.bottom, 92)
            .padding(.horizontal, 24)

            VStack {
                StatusCapsule(model: model)
                Spacer()
                ControlBar(model: model)
            }
            .padding(.vertical, 18)

            LastCaptureThumbnail(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(20)

            if let notice = model.notice {
                Text(notice)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 70)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.notice)
        .animation(.easeInOut(duration: 0.3), value: model.isConnected)
    }
}

struct WaitingPlaceholder: View {
    let connection: ConnectionState

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(0.12), style: StrokeStyle(lineWidth: 2, dash: [6, 8]))
                .aspectRatio(1, contentMode: .fit)
            VStack(spacing: 14) {
                Image(systemName: "ear")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.secondary)
                    .symbolEffect(.pulse, options: .repeating)
                Text("Waiting for ear camera")
                    .font(.title3.weight(.medium))
                Text("Turn the ear camera on and join its WiFi network (AIR-ES-…).\nEarWatch connects by itself.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(40)
        }
    }
}

struct StatusCapsule: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.isConnected ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(model.isConnected ? "Connected" : "Waiting for ear camera")
            }
            if model.isConnected, let percent = model.batteryPercent {
                Label("\(percent) %", systemImage: batterySymbol(percent))
                    .labelStyle(.titleAndIcon)
            }
            if let started = model.recordingStartedAt {
                HStack(spacing: 6) {
                    Circle().fill(.red).frame(width: 8, height: 8)
                    TimelineView(.periodic(from: started, by: 1)) { context in
                        Text(Self.duration(context.date.timeIntervalSince(started)))
                            .monospacedDigit()
                    }
                }
            }
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .animation(.default, value: model.isRecording)
    }

    private func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct LastCaptureThumbnail: View {
    let model: AppModel

    var body: some View {
        if let capture = model.lastCapture {
            Button {
                model.revealLastCapture()
            } label: {
                Group {
                    if let thumbnail = capture.thumbnail {
                        Image(decorative: thumbnail, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "doc").font(.title)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    if capture.url.pathExtension == "mp4" {
                        Image(systemName: "play.fill").shadow(radius: 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(4)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .help("Show \(capture.url.lastPathComponent) in Finder")
            .transition(.scale.combined(with: .opacity))
            .id(capture.url)
        }
    }
}
