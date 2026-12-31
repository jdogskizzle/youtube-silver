import SwiftUI

struct PlayerControls: View {
    @ObservedObject var playback: Playback
    let isFullScreen: Bool
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @State private var isVisible = true
    @State private var scrubTime: Double?
    /// Changes on every touch, restarting the countdown to hide.
    @State private var activity = 0

    private static let rates = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    var body: some View {
        ZStack {
            Color.black.opacity(isVisible ? 0.4 : 0.001)
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.15)) { isVisible.toggle() }
                    activity += 1
                }
                .accessibilityLabel("Video controls")
            if let error = player.error {
                errorView(error)
            } else if player.isParked {
                icon("play.fill", "Play", size: 34) { player.togglePlay() }
            } else if player.isStarting || playback.state.isBuffering {
                ProgressView().tint(.white).scaleEffect(1.4)
            } else if isVisible {
                transport
            }
            if isVisible {
                VStack {
                    topBar
                    Spacer()
                    if player.error == nil && !player.isStarting && !player.isParked { bottomBar }
                }
                .padding(.horizontal, 8)
            }
        }
        .foregroundColor(.white)
        .task(id: "\(activity)-\(playback.state.isPaused)") {
            guard isVisible, !playback.state.isPaused else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled, scrubTime == nil { withAnimation { isVisible = false } }
        }
    }

    private var transport: some View {
        HStack(spacing: 44) {
            icon("gobackward.10", "Back 10 seconds") { player.seek(to: playback.state.time - 10) }
            icon(playback.state.isEnded ? "arrow.counterclockwise"
                    : playback.state.isPaused ? "play.fill" : "pause.fill",
                 playback.state.isPaused ? "Play" : "Pause", size: 34) { player.togglePlay() }
            icon("goforward.10", "Forward 10 seconds") { player.seek(to: playback.state.time + 10) }
        }
    }

    private var topBar: some View {
        HStack {
            if !isFullScreen {
                icon("chevron.down", "Minimize", size: 17) { player.isExpanded = false }
            }
            Spacer()
            TabsButton()
            qualityMenu
            Menu {
                ForEach(Self.rates, id: \.self) { rate in
                    Button { player.setRate(rate) } label: {
                        if rate == playback.state.rate {
                            Label("\(rate.formatted())×", systemImage: "checkmark")
                        } else {
                            Text("\(rate.formatted())×")
                        }
                    }
                }
            } label: {
                Text("\(playback.state.rate.formatted())×")
                    .font(.footnote.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Speed")
        }
    }

    private var qualityMenu: some View {
        Menu {
            if player.qualities.isEmpty {
                Text("YouTube offers no choice for this video")
            } else {
                qualityOption("Auto", height: nil)
                ForEach(player.qualities) { qualityOption($0.label, height: $0.height) }
            }
        } label: {
            Text(playback.state.height > 0 ? "\(playback.state.height)p" : "Auto")
                .font(.footnote.weight(.semibold)).frame(minWidth: 52, minHeight: 44)
        }
        .accessibilityLabel("Quality")
    }

    private func qualityOption(_ label: String, height: Int?) -> some View {
        let isChosen = player.preferredHeight
            .flatMap { Quality.best(for: $0, in: player.qualities)?.height } == height
        return Button { player.setPreferredHeight(height) } label: {
            if isChosen { Label(label, systemImage: "checkmark") } else { Text(label) }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if playback.state.duration > 0 {
                Text(timestamp(scrubTime ?? playback.state.time))
                Slider(
                    value: Binding(get: { scrubTime ?? playback.state.time }, set: { scrubTime = $0 }),
                    in: 0...playback.state.duration
                ) { isEditing in
                    if !isEditing, let time = scrubTime {
                        player.seek(to: time)
                        scrubTime = nil
                    }
                    activity += 1
                }
                .tint(.red)
                .accessibilityLabel("Position")
                Text(timestamp(playback.state.duration))
            } else {
                Text("LIVE")
                Spacer()
            }
            icon(isFullScreen ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                 isFullScreen ? "Exit full screen" : "Full screen", size: 15) {
                rotate(toLandscape: !isFullScreen)
            }
        }
        .font(.caption.monospacedDigit())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text(message).font(.footnote).multilineTextAlignment(.center)
                .accessibilityIdentifier("player-error")
            if let id = player.video?.id {
                Button("Open on YouTube's site") {
                    router.sheet = .web(URL(string: "https://m.youtube.com/watch?v=\(id)")!)
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .padding(.horizontal, 40)
    }

    private func icon(
        _ name: String, _ label: String, size: CGFloat = 24, action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            activity += 1
        } label: {
            Image(systemName: name).font(.system(size: size, weight: .semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(label)
    }

    private func timestamp(_ seconds: Double) -> String {
        let total = Int(seconds)
        let tail = String(format: "%02d:%02d", total / 60 % 60, total % 60)
        return total >= 3600 ? "\(total / 3600):\(tail)" : tail
    }

    private func rotate(toLandscape landscape: Bool) {
        if #available(iOS 16, *) {
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            scene?.requestGeometryUpdate(
                .iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait))
        } else {
            let orientation: UIInterfaceOrientation = landscape ? .landscapeRight : .portrait
            UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
        }
    }
}
