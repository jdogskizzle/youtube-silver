import Foundation

/// What the community has submitted for one video.
struct Branding: Equatable {
    struct Title: Equatable {
        let text: String
        let isOriginal: Bool
    }

    /// Nil when nothing trustworthy was submitted.
    var title: Title?
    var hasThumbnail = false
    /// Nil if the community chose the original thumbnail.
    var thumbnailTime: Double?
    /// A point between 0 and 1 that avoids promotional segments.
    var randomPoint: Double?
    var duration: Double?
    var casualVotes: [String: Int] = [:]

    /// Reads the server's reply, which covers every video sharing a hash prefix.
    static func parse(_ data: Data) throws -> [String: Branding] {
        guard let videos = try JSON(data: data).raw as? [String: Any] else { return [:] }
        return videos.mapValues { Branding(JSON($0)) }
    }

    init() {}

    init(_ json: JSON) {
        // The server sorts by preference. Negative votes mean unreviewed.
        func trusted(_ item: JSON) -> Bool {
            item["locked"].raw as? Bool == true || (item["votes"].double ?? -1) >= 0
        }
        if let item = json["titles"].array.first, trusted(item), let text = item["title"].string {
            title = Title(text: text, isOriginal: item["original"].raw as? Bool ?? false)
        }
        if let item = json["thumbnails"].array.first, trusted(item) {
            hasThumbnail = true
            thumbnailTime = item["original"].raw as? Bool == true ? nil : item["timestamp"].double
        }
        randomPoint = json["randomTime"].double
        duration = json["videoDuration"].double
        for vote in json["casualVotes"].array {
            if let id = vote["id"].string { casualVotes[id, default: 0] += Int(vote["count"].double ?? 0) }
        }
    }
}

/// The title and thumbnail to show for a video.
struct VideoFace: Equatable {
    enum Picture: Equatable {
        case original, blank, avatar
        case moment(Double)
        case generated(Int)
    }

    var title: String
    var picture = Picture.original
    /// Whether the community's version is in use, rather than just reformatted.
    var isReplaced = false

    static func original(_ video: Video) -> VideoFace { VideoFace(title: video.title) }

    static func deArrowed(
        _ video: Video, branding: Branding, settings: DeArrowSettings,
        isEnglish: (String) -> Bool = { _ in true }
    ) -> VideoFace {
        guard settings.isEnabled,
              !settings.disabledChannels.keys.contains(video.channel?.id ?? "") else { return original(video) }

        let isCasual = settings.casualMode && branding.casualVotes.contains { id, count in
            let needed = settings.casualVotes[id] ?? 0
            return needed > 0 && count >= needed
        }
        var face = original(video)
        if settings.replacesTitles {
            var isCustom = false
            if settings.usesCommunityTitles, !isCasual, let title = branding.title, !title.isOriginal {
                face.title = title.text
                isCustom = true
            }
            face.isReplaced = isCustom
            var format = settings.titleFormat
            if isCustom ? !settings.formatsCommunityTitles : !settings.formatsOriginalTitles { format = .off }
            if format == .titleCase, !isEnglish(face.title) {
                format = settings.capitalizesOtherLanguages ? .capitalizeWords : .sentenceCase
            }
            face.title = TitleFormatter.format(face.title, as: format, removingEmoji: settings.removesEmoji)
        }
        if settings.replacesThumbnails, !isCasual {
            face.picture = picture(video, branding, settings)
            if branding.thumbnailTime != nil { face.isReplaced = true }
        }
        return face
    }

    private static func picture(
        _ video: Video, _ branding: Branding, _ settings: DeArrowSettings
    ) -> Picture {
        if video.isUpcoming == true { return settings.showsAvatarOnUpcoming ? .avatar : .original }
        if branding.hasThumbnail { return branding.thumbnailTime.map(Picture.moment) ?? .original }
        switch settings.fallback {
        case .original: return .original
        case .blank: return .blank
        case .automatic: return .generated(settings.fallbackMoment.rawValue)
        case .randomTime:
            guard !video.isLive, let duration = branding.duration ?? video.seconds else { return .original }
            // Without a suggestion, pick a point that stays the same every time.
            let hash = video.id.unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 9973 }
            return .moment((branding.randomPoint ?? Double(hash) / 9973 * 0.9) * duration)
        }
    }
}
