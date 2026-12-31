import Foundation

enum SegmentCategory: String, Codable, CaseIterable, Identifiable {
    case sponsor, selfpromo
    case exclusiveAccess = "exclusive_access"
    case interaction
    case highlight = "poi_highlight"
    case intro, outro, preview, hook, filler
    case chapter
    case music = "music_offtopic"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sponsor: return "Sponsor"
        case .selfpromo: return "Unpaid/Self Promotion"
        case .exclusiveAccess: return "Exclusive Access"
        case .interaction: return "Interaction Reminder"
        case .highlight: return "Highlight"
        case .intro: return "Intermission/Intro"
        case .outro: return "Endcards/Credits"
        case .preview: return "Preview/Recap"
        case .hook: return "Hook/Greetings"
        case .filler: return "Tangents/Jokes"
        case .chapter: return "Chapter"
        case .music: return "Non-Music Section"
        }
    }

    var summary: String {
        switch self {
        case .sponsor: return "Paid promotions and direct advertisements."
        case .selfpromo: return "Merchandise, donations and unpaid shoutouts."
        case .exclusiveAccess: return "Labels whole videos made with free or subsidized access."
        case .interaction: return "Short reminders to like, subscribe or follow."
        case .highlight: return "The part most people are looking for."
        case .intro: return "Intervals without content, such as intro animations."
        case .outro: return "Credits and end cards."
        case .preview: return "Clips of what is coming up or already happened."
        case .hook: return "Trailers for the video itself, greetings and goodbyes."
        case .filler: return "Tangents and jokes. This one is aggressive."
        case .chapter: return "Named sections written by the community."
        case .music: return "Parts of music videos without music."
        }
    }

    /// The SponsorBlock extension's own colors.
    var defaultColor: String {
        switch self {
        case .sponsor: return "#00d400"
        case .selfpromo: return "#ffff00"
        case .exclusiveAccess: return "#008a5c"
        case .interaction: return "#cc00ff"
        case .highlight: return "#ff1684"
        case .intro: return "#00ffff"
        case .outro: return "#0202ed"
        case .preview: return "#008fd6"
        case .hook: return "#395699"
        case .filler: return "#7300ff"
        case .chapter: return "#ffd983"
        case .music: return "#ff9900"
        }
    }

    var defaultBehavior: SegmentBehavior {
        switch self {
        case .sponsor: return .auto
        case .highlight: return .ask
        case .exclusiveAccess, .chapter: return .show
        default: return .off
        }
    }

    var behaviors: [SegmentBehavior] {
        self == .exclusiveAccess || self == .chapter ? [.off, .show] : SegmentBehavior.allCases
    }
}

enum SegmentBehavior: String, Codable, CaseIterable {
    case off, show, ask, auto

    func title(for category: SegmentCategory) -> String {
        switch (self, category) {
        case (.off, _): return "Disabled"
        case (.show, .exclusiveAccess): return "Show label"
        case (.show, .chapter): return "Show chapters"
        case (.show, _): return "Show in seek bar"
        case (.ask, .highlight): return "Ask when video loads"
        case (.ask, _): return "Manual skip"
        case (.auto, .highlight): return "Skip to it automatically"
        case (.auto, _): return "Auto skip"
        }
    }
}

struct Segment: Identifiable, Equatable {
    enum Action: String { case skip, mute, full, poi, chapter }

    let id: String
    let category: SegmentCategory
    let action: Action
    let start: Double
    let end: Double
    var name = ""

    var title: String { name.isEmpty ? category.title : name }

    /// Reads the server's reply, which covers every video sharing a hash prefix.
    static func parse(_ data: Data, videoID: String) throws -> [Segment] {
        try JSON(data: data).array
            .filter { $0["videoID"].string == videoID }
            .flatMap { $0["segments"].array }
            .compactMap { item in
                let times = item["segment"].array.compactMap(\.double)
                guard let id = item["UUID"].string, times.count == 2,
                      let category = item["category"].string.flatMap(SegmentCategory.init),
                      let action = item["actionType"].string.flatMap(Action.init)
                else { return nil } // Something newer than this app knows about.
                return Segment(id: id, category: category, action: action,
                               start: times[0], end: times[1], name: item["description"].string ?? "")
            }
            .sorted { $0.start < $1.start }
    }
}

/// Applies the settings to one video's segments.
struct SkipPlan: Equatable {
    /// Everything to draw on the seek bar and list.
    let segments: [Segment]
    /// Set when the whole video belongs to a category.
    let label: SegmentCategory?
    private let automatic: Set<String>
    private let offered: Set<String>

    static let empty = SkipPlan([], settings: SponsorBlockSettings(), channelID: nil)

    init(_ all: [Segment], settings: SponsorBlockSettings, channelID: String?) {
        guard settings.isEnabled, !settings.disabledChannels.keys.contains(channelID ?? "") else {
            (segments, label, automatic, offered) = ([], nil, [], [])
            return
        }
        let enabled = all.filter { settings[$0.category].behavior != .off }
        label = settings.showsFullVideoLabels ? enabled.first { $0.action == .full }?.category : nil
        segments = enabled.filter { segment in
            switch segment.action {
            case .full: return false
            case .mute: return settings.allowsMuting && segment.end - segment.start >= settings.minimumDuration
            case .skip: return segment.end - segment.start >= settings.minimumDuration
            case .poi, .chapter: return true
            }
        }

        let skipsAll = settings.skipsAllOnMusicVideos
            && segments.contains { $0.category == .music && $0.action == .skip }
        let fullLabel = enabled.first { $0.action == .full }?.category
        var automatic = Set<String>(), offered = Set<String>()
        for segment in segments where segment.action != .chapter {
            var behavior = settings[segment.category].behavior
            if skipsAll && segment.action == .skip { behavior = .auto }
            // Skipping an ad throughout a video that is one would skip it all.
            if settings.asksOnFullVideos && segment.category == fullLabel && behavior == .auto {
                behavior = .ask
            }
            if behavior == .auto { automatic.insert(segment.id) }
            if behavior == .ask { offered.insert(segment.id) }
        }
        self.automatic = automatic
        self.offered = offered
    }

    private func contains(_ segment: Segment, _ time: Double) -> Bool {
        time >= segment.start && time < segment.end - 0.25
    }

    /// The segment to skip now, and where to: past any others that overlap it.
    func skip(at time: Double, except done: Set<String>) -> (segment: Segment, to: Double)? {
        let candidates = segments.filter {
            $0.action == .skip && automatic.contains($0.id) && !done.contains($0.id)
        }
        guard let first = candidates.first(where: { contains($0, time) }) else { return nil }
        var end = first.end
        while let next = candidates.first(where: { $0.start <= end && $0.end > end }) { end = next.end }
        return (first, end)
    }

    func offer(at time: Double) -> Segment? {
        segments.first { $0.action == .skip && offered.contains($0.id) && contains($0, time) }
    }

    func mute(at time: Double, except done: Set<String>) -> Segment? {
        segments.first {
            $0.action == .mute && automatic.contains($0.id) && !done.contains($0.id) && contains($0, time)
        }
    }

    /// The next automatic skip, for timing it exactly or announcing it.
    func upcoming(after time: Double, except done: Set<String>) -> Segment? {
        segments.first {
            $0.action == .skip && automatic.contains($0.id) && !done.contains($0.id) && $0.start > time
        }
    }

    var highlight: Segment? { segments.first { $0.action == .poi } }
    var skipsToHighlight: Bool { highlight.map { automatic.contains($0.id) } ?? false }
    var offersHighlight: Bool { highlight.map { offered.contains($0.id) } ?? false }

    /// The most specific segment playing now, for naming it.
    func current(at time: Double) -> Segment? {
        segments.filter { $0.action != .poi && time >= $0.start && time < $0.end }
            .min { $0.end - $0.start < $1.end - $1.start }
    }

    /// Length of the video without its skippable segments, or nil if it has none.
    func durationWithoutSegments(_ duration: Double) -> Double? {
        var removed = 0.0, covered = 0.0
        for segment in segments where segment.action == .skip {
            let start = max(segment.start, covered), end = min(segment.end, duration)
            if end > start { removed += end - start }
            covered = max(covered, end)
        }
        return removed > 0 ? duration - removed : nil
    }
}
