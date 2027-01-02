import SwiftUI

struct PlayerControls: View {
    @ObservedObject var playback: Playback
    let isFullScreen: Bool
    /// Space to keep clear of the notch and home bar.
    let insets: EdgeInsets
    let setFullScreen: (Bool) -> Void
    /// Nil where the sidebar is in view or there is none.
    var showSidebar: (() -> Void)?
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore
    @State private var isVisible = true
    @State private var scrubTime: Double?
    /// Changes on every touch, restarting the countdown to hide.
    @State private var activity = 0
    @State private var skipper = TapSkipper()
    /// Where the video was before the first of a row of skips.
    @State private var skipStart = 0.0
    @State private var skipped: (side: TapSkipper.Side, seconds: Int)?
    @State private var tapTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.opacity(isVisible ? 0.4 : 0.001).allowsHitTesting(false)
            touchArea
            if let skipped = skipped { skipLabel(skipped.side, skipped.seconds) }
            if let error = player.error {
                errorView(error)
            } else if player.isParked {
                icon("play.fill", "Play", size: 34) { player.togglePlay() }
            } else if player.isStarting || playback.state.isBuffering {
                ProgressView().tint(.white).scaleEffect(1.4)
            } else if isVisible {
                HStack(spacing: 44) {
                    if player.queue != nil {
                        icon("backward.end.fill", "Previous in playlist") { player.previous.map(player.go) }
                            .disabled(player.previous == nil).opacity(player.previous == nil ? 0.4 : 1)
                    }
                    icon(playback.state.isEnded ? "arrow.counterclockwise"
                            : playback.state.isPaused ? "play.fill" : "pause.fill",
                         playback.state.isPaused ? "Play" : "Pause", size: 34) { player.togglePlay() }
                    if player.queue != nil {
                        icon("forward.end.fill", "Next in playlist") { player.next.map(player.go) }
                            .disabled(player.next == nil).opacity(player.next == nil ? 0.4 : 1)
                    }
                }
            }
            if playback.state.isFloating && !isVisible {
                Text("Playing in Picture in Picture").font(.footnote)
            }
            Group {
                VStack {
                    topBar
                    Spacer()
                    if isPlayable { bottomBar }
                }
                .padding(.top, insets.top)
                .padding(.leading, max(8, insets.leading))
                .padding(.trailing, max(8, insets.trailing))
                .padding(.bottom, insets.bottom / 2)
            }
            // Hidden rather than removed, which would close an open menu.
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            if !isVisible && isPlayable && !isFullScreen && playback.state.duration > 0 {
                SeekTrack(time: playback.state.time, duration: playback.state.duration,
                          segments: player.plan.segments)
                    .frame(height: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
            if let notice = player.notice, isPlayable {
                SkipNoticeView(notice: notice)
                    .padding(.bottom, isVisible ? 66 : 14)
                    .padding(.trailing, max(12, insets.trailing))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .foregroundColor(.white)
        .task(id: "\(activity)-\(playback.state.isPaused)") {
            guard isVisible, !playback.state.isPaused else { return }
            // Tests on slow machines need longer to reach the buttons.
            let seconds = UserDefaults.standard.object(forKey: "controlsSeconds") == nil
                ? 3 : UserDefaults.standard.double(forKey: "controlsSeconds")
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled, scrubTime == nil { withAnimation { isVisible = false } }
        }
    }

    private var isPlayable: Bool { player.error == nil && !player.isStarting && !player.isParked }

    // MARK: Touches

    private var canSkip: Bool { isPlayable && playback.state.duration > 0 }
    private var skipLength: Int { settings.values.playback.skipSeconds }

    /// One tap shows or hides the controls. Two on a side skip.
    private var touchArea: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                touchZone(.back).frame(width: geometry.size.width * 0.35)
                touchZone(nil)
                touchZone(.forward).frame(width: geometry.size.width * 0.35)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Video controls")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggleControls() }
        .accessibilityAction(named: "Back \(skipLength) seconds") { skipOnce(.back) }
        .accessibilityAction(named: "Forward \(skipLength) seconds") { skipOnce(.forward) }
    }

    private func touchZone(_ side: TapSkipper.Side?) -> some View {
        Color.clear.contentShape(Rectangle()).onTapGesture { tapped(canSkip ? side : nil) }
    }

    private func tapped(_ side: TapSkipper.Side?) {
        tapTask?.cancel()
        let count = skipper.tap(side, at: Date())
        guard let side = side else { return toggleControls() }
        if count == 0 {
            tapTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(TapSkipper.wait * 1_000_000_000))
                if !Task.isCancelled { toggleControls() }
            }
            return
        }
        if count == 1 { skipStart = playback.state.time }
        player.seek(to: skipStart + side.rawValue * Double(count * skipLength))
        activity += 1
        withAnimation(.easeOut(duration: 0.1)) { skipped = (side, count * skipLength) }
        tapTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { withAnimation { skipped = nil } }
        }
    }

    private func skipOnce(_ side: TapSkipper.Side) {
        if canSkip { player.skip(side.rawValue) }
    }

    private func toggleControls() {
        withAnimation(.easeOut(duration: 0.15)) {
            isVisible.toggle()
            skipped = nil
        }
        activity += 1
    }

    private func skipLabel(_ side: TapSkipper.Side, _ seconds: Int) -> some View {
        VStack(spacing: 6) {
            Image(systemName: side == .back ? "backward.fill" : "forward.fill").font(.title3)
            Text("\(seconds) seconds").font(.caption.weight(.semibold))
        }
        .padding(14)
        .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .padding(.leading, max(24, insets.leading))
        .padding(.trailing, max(24, insets.trailing))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .back ? .leading : .trailing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Bars

    private var topBar: some View {
        HStack {
            if !isFullScreen {
                icon("chevron.down", "Minimize", size: 17) { player.isExpanded = false }
                if let show = showSidebar { icon("sidebar.left", "Show sidebar", size: 17, action: show) }
            }
            Spacer()
            if settings.values.sponsorBlock.keepsHighlightButton, isPlayable,
               player.plan.offersHighlight, let highlight = player.plan.highlight {
                icon("star.fill", "Skip to highlight", size: 15) { player.seek(to: highlight.start) }
                    .foregroundColor(settings.color(.highlight))
            }
            if isFullScreen { TabsButton() }
            if isPlayable {
                icon(playback.state.isFloating ? "pip.exit" : "pip.enter",
                     playback.state.isFloating ? "Leave Picture in Picture" : "Picture in Picture",
                     size: 16) { player.toggleFloating() }
            }
            CaptionMenu()
            QualityMenu(height: playback.state.height)
            SpeedMenu(rate: playback.state.rate)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if playback.state.duration > 0 {
                    Text(times)
                    if settings.values.sponsorBlock.showsSegmentName,
                       let segment = player.plan.current(at: scrubTime ?? playback.state.time) {
                        Text("· \(segment.title)").lineLimit(1)
                    }
                } else {
                    Text("LIVE")
                }
                Spacer()
                icon(isFullScreen ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                     isFullScreen ? "Exit full screen" : "Full screen", size: 15) {
                    setFullScreen(!isFullScreen)
                }
            }
            .frame(height: 34)
            if playback.state.duration > 0 {
                SeekBar(time: playback.state.time, duration: playback.state.duration,
                        segments: player.plan.segments, scrubTime: $scrubTime) {
                    player.seek(to: $0)
                    activity += 1
                }
            }
        }
        .font(.caption.monospacedDigit())
    }

    /// Such as "1:05 / 10:00 (9:12)", with the length without segments last.
    private var times: String {
        let state = playback.state
        let base = "\(timestamp(scrubTime ?? state.time)) / \(timestamp(state.duration))"
        guard settings.values.sponsorBlock.showsTimeWithoutSegments,
              let shorter = player.plan.durationWithoutSegments(state.duration) else { return base }
        return base + " (\(timestamp(shorter)))"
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
}
