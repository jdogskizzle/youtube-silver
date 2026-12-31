import SwiftUI

struct PlayerControls: View {
    @ObservedObject var playback: Playback
    let isFullScreen: Bool
    /// Space to keep clear of the notch and home bar.
    let insets: EdgeInsets
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore
    @State private var isVisible = true
    @State private var scrubTime: Double?
    /// Changes on every touch, restarting the countdown to hide.
    @State private var activity = 0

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
            if playback.state.isFloating && !isVisible {
                Text("Playing in Picture in Picture").font(.footnote)
            }
            Group {
                VStack {
                    topBar
                    Spacer()
                    if isPlayable { bottomBar }
                }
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
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled, scrubTime == nil { withAnimation { isVisible = false } }
        }
    }

    private var isPlayable: Bool { player.error == nil && !player.isStarting && !player.isParked }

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
                    rotate(toLandscape: !isFullScreen)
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

// The menus are views of their own so that they redraw only when their own
// values change. Redrawing an open menu resets its scrolling.

private struct CaptionMenu: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        Menu {
            if player.captionTracks.isEmpty {
                Text("No captions for this video")
            } else {
                choice("Off", isChosen: player.captionID == nil) { player.setCaptions(nil) }
                ForEach(player.captionTracks) { track in
                    choice(track.name, isChosen: player.captionID == track.id) {
                        player.setCaptions(track.id)
                    }
                }
                if let id = player.captionID ?? player.captionTracks.first?.id,
                   !player.captionLanguages.isEmpty {
                    Menu("Translate to") {
                        ForEach(player.captionLanguages) { language in
                            choice(language.name, isChosen: player.captionTranslation == language) {
                                player.setCaptions(id, translation: language)
                            }
                        }
                    }
                }
            }
        } label: {
            Image(systemName: player.captionID == nil ? "captions.bubble" : "captions.bubble.fill")
                .font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Captions")
    }
}

private struct QualityMenu: View {
    let height: Int
    @EnvironmentObject private var player: Player

    var body: some View {
        Menu {
            if player.qualities.isEmpty {
                Text("YouTube offers no choice for this video")
            } else {
                let best = Quality.best(for: player.targetHeight, in: player.qualities)
                choice("Auto", isChosen: player.targetHeight == 0) { player.setHeight(0) }
                ForEach(player.qualities) { quality in
                    choice(quality.label, isChosen: player.targetHeight > 0 && quality == best) {
                        player.setHeight(quality.height)
                    }
                }
            }
        } label: {
            Text(verbatim: height > 0 ? "\(height)p" : "Auto")
                .font(.footnote.weight(.semibold)).frame(minWidth: 52, minHeight: 44)
        }
        .accessibilityLabel("Quality")
    }
}

private struct SpeedMenu: View {
    let rate: Double
    @EnvironmentObject private var player: Player

    var body: some View {
        Menu {
            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { option in
                choice("\(option.formatted())×", isChosen: option == rate) { player.setRate(option) }
            }
        } label: {
            Text("\(rate.formatted())×")
                .font(.footnote.weight(.semibold)).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Speed")
    }
}

private func choice(_ label: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        if isChosen { Label(label, systemImage: "checkmark") } else { Text(label) }
    }
}
