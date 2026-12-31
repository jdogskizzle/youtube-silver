import SwiftUI

// The menus are views of their own so that they redraw only when their own
// values change. Redrawing an open menu resets its scrolling.

struct CaptionMenu: View {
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

struct QualityMenu: View {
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

struct SpeedMenu: View {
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

func choice(_ label: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        if isChosen { Label(label, systemImage: "checkmark") } else { Text(label) }
    }
}
