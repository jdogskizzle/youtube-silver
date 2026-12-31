import SwiftUI

struct FaceDetails {
    /// Nil while waiting, if the original should stay hidden meanwhile.
    let face: VideoFace?
    /// Whether there is another version to switch to.
    let canSwap: Bool
}

/// Supplies the title and thumbnail to show, following the DeArrow settings.
struct WithFace<Content: View>: View {
    let video: Video
    @ViewBuilder let content: (FaceDetails) -> Content
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var community: CommunityData
    @State private var loaded: (id: String, branding: Branding)?

    var body: some View {
        content(details).task(id: video.id + settings.values.deArrow.server) {
            guard settings.values.deArrow.isEnabled else { return }
            let id = video.id
            let branding = await community.branding(for: id, server: settings.values.deArrow.server)
            if !Task.isCancelled { loaded = (id, branding) }
        }
    }

    private var details: FaceDetails {
        let options = settings.values.deArrow
        let original = VideoFace.original(video)
        guard options.isEnabled else { return FaceDetails(face: original, canSwap: false) }
        guard let branding = community.cachedBranding(for: video.id)
            ?? (loaded?.id == video.id ? loaded?.branding : nil)
        else { return FaceDetails(face: options.hidesWhileLoading ? nil : original, canSwap: false) }

        let face = VideoFace.deArrowed(
            video, branding: branding, settings: options, isEnglish: community.isEnglish)
        let isSwapped = settings.swapped.contains(video.id)
        let canSwap = face.isReplaced || (options.showsSwapButtonForFormatted && face != original)
        return FaceDetails(face: options.defaultsToOriginal != isSwapped ? original : face, canSwap: canSwap)
    }
}

struct VideoTitle: View {
    let video: Video

    var body: some View {
        WithFace(video: video) { details in
            Text(details.face?.title ?? video.title)
                .redacted(reason: details.face == nil ? .placeholder : [])
        }
    }
}

/// Switches a video between DeArrow's version and YouTube's.
struct SwapButton: View {
    let video: Video
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Button { settings.toggleSwap(video.id) } label: {
            Label(showsOriginal ? "Show DeArrow version" : "Show original title and thumbnail",
                  systemImage: "arrow.triangle.2.circlepath")
        }
    }

    private var showsOriginal: Bool {
        settings.values.deArrow.defaultsToOriginal != settings.swapped.contains(video.id)
    }
}

struct VideoThumbnail: View {
    let video: Video
    let progress: Double?
    var showsBadges = true
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var community: CommunityData
    @State private var label: SegmentCategory?

    var body: some View {
        WithFace(video: video) { details in
            Color(.secondarySystemBackground)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { picture(details.face?.picture).accessibilityHidden(true) }
                .clipped()
        }
        // Clipping hides the picture's overflow but it would still catch taps
        // meant for whatever is above or below.
        .allowsHitTesting(false)
        .background(Color(.secondarySystemBackground))
        .overlay(alignment: .bottomTrailing) {
            if showsBadges, let text = video.isLive ? "LIVE" : video.length {
                badge(text, video.isLive ? .red : .black.opacity(0.75))
            }
        }
        .overlay(alignment: .topLeading) {
            if let label = label, showsLabels { badge(label.title, settings.color(label)) }
        }
        #if os(iOS)
        .contentShape([.interaction, .contextMenuPreview], Rectangle())
        #endif
        .overlay(alignment: .bottomLeading) {
            if let progress = progress {
                GeometryReader { geometry in
                    Color.red.frame(width: geometry.size.width * min(progress, 1))
                }
                .frame(height: 3)
            }
        }
        .task(id: "\(video.id)\(showsLabels)") {
            label = nil
            guard showsLabels else { return }
            let found = await community.label(for: video.id, server: settings.values.sponsorBlock.server)
            if let found = found, !Task.isCancelled,
               settings.values.sponsorBlock[found].behavior != .off { label = found }
        }
    }

    private var showsLabels: Bool {
        let options = settings.values.sponsorBlock
        return showsBadges && options.isEnabled && options.showsFullVideoLabels && options.showsLabelsOnThumbnails
    }

    @ViewBuilder
    private func picture(_ picture: VideoFace.Picture?) -> some View {
        switch picture {
        case nil, .blank: Color.clear
        case .original: image(video.thumbnail)
        case .avatar: image(video.avatar)
        case .generated(let number): image(URL(string: "https://i.ytimg.com/vi/\(video.id)/hq\(number).jpg"))
        case .moment(let time):
            // Falls back to the original if the server cannot make this one.
            AsyncImage(url: momentURL(time)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else if phase.error != nil { self.image(video.thumbnail) }
            }
            .saturation(settings.values.deArrow.saturation / 100)
        }
    }

    private func image(_ url: URL?) -> some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            .saturation(settings.values.deArrow.isEnabled ? settings.values.deArrow.saturation / 100 : 1)
    }

    private func momentURL(_ time: Double) -> URL? {
        var components = URLComponents(string: settings.values.deArrow.imageServer + "/api/v1/getThumbnail")
        components?.queryItems = [URLQueryItem(name: "videoID", value: video.id),
                                  URLQueryItem(name: "time", value: "\(time)")]
        return components?.url
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundColor(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(color, in: RoundedRectangle(cornerRadius: 4))
            .padding(8)
    }
}
