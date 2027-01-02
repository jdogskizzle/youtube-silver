import SwiftUI

/// Appears over the video while the mouse moves.
struct MacPlayerControls: View {
    @ObservedObject var playback: Playback
    let isFullScreen: Bool
    let width: CGFloat
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var window: WindowState
    @State private var isActive = false
    @State private var isInside = false
    @State private var scrubTime: Double?
    @State private var activity = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.001)
                .onTapGesture { if player.isExpanded { player.togglePlay() } else { player.isExpanded = true } }
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    if player.isExpanded { window.toggleFullScreen() }
                })
                .accessibilityLabel("Video")
            if let error = player.error {
                errorView(error)
            } else if player.isStarting || playback.state.isBuffering {
                ProgressView().controlSize(.large).colorScheme(.dark).allowsHitTesting(false)
            } else if player.isParked {
                Image(systemName: "play.fill").font(.system(size: 36)).allowsHitTesting(false)
            } else if playback.state.isFloating {
                Text("Playing in Picture in Picture").allowsHitTesting(false)
            }
            Group { if player.isExpanded { bar } else { smallBar } }
                .opacity(isVisible ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: isVisible)
            if let notice = player.notice, isPlayable {
                SkipNoticeView(notice: notice)
                    .padding(.trailing, 14)
                    .padding(.bottom, player.isExpanded ? 74 : 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .foregroundColor(.white)
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .onContinuousHover { phase in
            if case .active = phase { isInside = true; wake() } else { isInside = false }
        }
        .onChange(of: window.keyPresses) { _ in wake() }
        .task(id: activity) {
            // Tests need longer on slow machines.
            let seconds = UserDefaults.standard.object(forKey: "controlsSeconds") == nil
                ? 2.5 : UserDefaults.standard.double(forKey: "controlsSeconds")
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            isActive = false
            if isInside, isFullScreen, !playback.state.isPaused { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    private func wake() {
        isActive = true
        activity += 1
    }

    private var isPlayable: Bool { player.error == nil && !player.isStarting && !player.isParked }

    private var isVisible: Bool {
        isActive || scrubTime != nil || (player.isExpanded && isPlayable && playback.state.isPaused)
    }

    private var bar: some View {
        VStack(spacing: 2) {
            if playback.state.duration > 0 {
                SeekBar(time: playback.state.time, duration: playback.state.duration,
                        segments: player.plan.segments, scrubTime: $scrubTime) {
                    player.seek(to: $0)
                    wake()
                }
            }
            HStack(spacing: 6) {
                icon(playback.state.isEnded ? "arrow.counterclockwise"
                        : playback.state.isPaused ? "play.fill" : "pause.fill",
                     playback.state.isPaused ? "Play" : "Pause", size: 18) { player.togglePlay() }
                if player.queue != nil {
                    icon("backward.end.fill", "Previous in playlist") { player.previous.map(player.go) }
                        .disabled(player.previous == nil)
                    icon("forward.end.fill", "Next in playlist") { player.next.map(player.go) }
                        .disabled(player.next == nil)
                }
                if width > 620 {
                    let skip = settings.values.playback.skipSeconds
                    icon("gobackward.\(skip)", "Back \(skip) seconds") { player.skip(-1) }
                    icon("goforward.\(skip)", "Forward \(skip) seconds") { player.skip(1) }
                }
                icon(player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", "Mute") { player.toggleMute() }
                if width > 540 {
                    Slider(value: $player.volume).controlSize(.mini).frame(width: 80).tint(.white)
                        .accessibilityLabel("Volume")
                }
                Text(times).font(.callout.monospacedDigit()).lineLimit(1).fixedSize()
                    .accessibilityIdentifier("times")
                if settings.values.sponsorBlock.showsSegmentName, width > 700,
                   let segment = player.plan.current(at: scrubTime ?? playback.state.time) {
                    Text("· \(segment.title)").font(.callout).lineLimit(1)
                }
                Spacer()
                if settings.values.sponsorBlock.keepsHighlightButton,
                   player.plan.offersHighlight, let highlight = player.plan.highlight {
                    icon("star.fill", "Skip to highlight") { player.seek(to: highlight.start) }
                        .foregroundColor(settings.color(.highlight))
                }
                CaptionMenu()
                QualityMenu(height: playback.state.height)
                SpeedMenu(rate: playback.state.rate)
                icon(playback.state.isFloating ? "pip.exit" : "pip.enter",
                     playback.state.isFloating ? "Leave Picture in Picture" : "Picture in Picture") {
                    player.toggleFloating()
                }
                icon(isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                     isFullScreen ? "Exit full screen" : "Full screen") { window.toggleFullScreen() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 40)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .opacity(isPlayable ? 1 : 0)
        .allowsHitTesting(isPlayable)
    }

    private var smallBar: some View {
        ZStack {
            Color.black.opacity(0.4).allowsHitTesting(false)
            icon(playback.state.isPaused ? "play.fill" : "pause.fill",
                 playback.state.isPaused ? "Play" : "Pause", size: 30) { player.togglePlay() }
            HStack {
                icon("arrow.up.backward.and.arrow.down.forward", "Back to the video") { player.isExpanded = true }
                Spacer()
                icon("xmark", "Close video") { player.list.currentID.map(player.close) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            SeekTrack(time: playback.state.time, duration: playback.state.duration, segments: player.plan.segments)
                .frame(height: 4)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
        }
    }

    private var times: String {
        let state = playback.state
        guard state.duration > 0 else { return "LIVE" }
        let base = "\(timestamp(scrubTime ?? state.time)) / \(timestamp(state.duration))"
        guard settings.values.sponsorBlock.showsTimeWithoutSegments,
              let shorter = player.plan.durationWithoutSegments(state.duration) else { return base }
        return base + " (\(timestamp(shorter)))"
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text(message).multilineTextAlignment(.center).accessibilityIdentifier("player-error")
            if player.isExpanded, let id = player.video?.id {
                Button("Open in your browser") {
                    Platform.open(URL(string: "https://www.youtube.com/watch?v=\(id)")!)
                }
                .fontWeight(.semibold)
            }
        }
        .padding(30)
    }

    private func icon(
        _ name: String, _ label: String, size: CGFloat = 15, action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            wake()
        } label: {
            Image(systemName: name).font(.system(size: size, weight: .semibold))
                .frame(minWidth: 34, minHeight: 36).contentShape(Rectangle())
        }
        .help(label)
        .accessibilityLabel(label)
    }
}
