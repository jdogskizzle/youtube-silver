import Foundation

struct AppSettings: Codable, Equatable {
    var playback = PlaybackSettings()
    var captions = CaptionSettings()
    var sponsorBlock = SponsorBlockSettings()
    var deArrow = DeArrowSettings()

    /// Settings saved by an older version lack newer ones, so the saved values
    /// are laid over the defaults rather than decoded alone.
    static func load(_ data: Data) -> AppSettings {
        guard let saved = try? JSONSerialization.jsonObject(with: data),
              let encoded = try? JSONEncoder().encode(AppSettings()),
              let defaults = try? JSONSerialization.jsonObject(with: encoded),
              let merged = try? JSONSerialization.data(withJSONObject: merge(defaults, saved)),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: merged)
        else { return AppSettings() }
        return settings
    }

    private static func merge(_ base: Any, _ top: Any) -> Any {
        guard let base = base as? [String: Any], let top = top as? [String: Any] else { return top }
        return base.merging(top, uniquingKeysWith: merge)
    }
}

struct PlaybackSettings: Codable, Equatable {
    static let resolutions = [2160, 1440, 1080, 720, 480, 360, 240, 144]
    enum Leaving: String, Codable, CaseIterable {
        case sound, pictureInPicture, pause

        var title: String {
            switch self {
            case .sound: return "Keep playing sound"
            case .pictureInPicture: return "Picture in Picture"
            case .pause: return "Pause"
            }
        }
    }

    /// All of these exist as symbols with the number in them.
    static let skips = [5, 10, 15, 30, 45, 60]

    /// How many seconds a double tap skips.
    var skipSeconds = 10
    /// Zero leaves the choice to YouTube.
    var resolution = 1080
    /// What a playing video does when the app is closed or the phone locked.
    var whenLeaving = Leaving.sound
    var showsDislikes = true
    /// On the Mac, fills the screen without moving to a space of its own.
    var fillsScreenInPlace = false
}

struct CaptionSettings: Codable, Equatable {
    enum Background: String, Codable, CaseIterable { case none, shaded, solid }
    enum Color: String, Codable, CaseIterable { case white, yellow, green, cyan }

    var isOn = false
    /// Empty means the phone's language.
    var language = ""
    var allowsAutomatic = true
    var translates = false
    /// YouTube's own scale, where 0 is normal.
    var size = 0
    var background = Background.shaded
    var color = Color.white
}

struct SponsorBlockSettings: Codable, Equatable {
    struct Category: Codable, Equatable {
        var behavior: SegmentBehavior
        var color: String
    }

    enum NoticeStyle: String, Codable, CaseIterable {
        case full, smallForAuto, small, fadedForAuto, faded

        var title: String {
            switch self {
            case .full: return "Full size"
            case .smallForAuto: return "Small for auto skip"
            case .small: return "Always small"
            case .fadedForAuto: return "Faded for auto skip"
            case .faded: return "Always faded"
            }
        }
    }

    static let defaultServer = "https://sponsor.ajay.app"

    var isEnabled = true
    /// Keyed by the category's raw value, so it can be saved as an object.
    var categories = Dictionary(uniqueKeysWithValues: SegmentCategory.allCases.map {
        ($0.rawValue, Category(behavior: $0.defaultBehavior, color: $0.defaultColor))
    })
    var skipsAllOnMusicVideos = false
    var allowsMuting = true
    var showsFullVideoLabels = true
    var showsLabelsOnThumbnails = true
    var asksOnFullVideos = false
    var minimumDuration = 0.0
    var showsNotice = true
    var showsUpcomingNotice = false
    var noticeStyle = NoticeStyle.fadedForAuto
    var noticeDuration = 4.0
    var playsSound = false
    var keepsHighlightButton = true
    var showsTimeWithoutSegments = true
    var showsSegmentName = true
    var countsSkips = true
    /// Channel names by ID.
    var disabledChannels: [String: String] = [:]
    var server = defaultServer

    subscript(category: SegmentCategory) -> Category {
        get {
            categories[category.rawValue]
                ?? Category(behavior: category.defaultBehavior, color: category.defaultColor)
        }
        set { categories[category.rawValue] = newValue }
    }
}

struct DeArrowSettings: Codable, Equatable {
    enum TitleFormat: String, Codable, CaseIterable {
        case off, titleCase, sentenceCase, lowerCase, firstLetter, capitalizeWords

        var title: String {
            switch self {
            case .off: return "Disabled"
            case .titleCase: return "Title Case"
            case .sentenceCase: return "Sentence case"
            case .lowerCase: return "lower case"
            case .firstLetter: return "First letter uppercase"
            case .capitalizeWords: return "Capitalize Words"
            }
        }
    }

    enum Fallback: String, Codable, CaseIterable {
        case randomTime, original, blank, automatic

        var title: String {
            switch self {
            case .randomTime: return "A random moment"
            case .original: return "The original thumbnail"
            case .blank: return "A blank box"
            case .automatic: return "One generated by YouTube"
            }
        }
    }

    enum Moment: Int, Codable, CaseIterable {
        case start = 1, middle, end
        var title: String { ["Start", "Middle", "End"][rawValue - 1] }
    }

    static let casualCategories = ["funny", "creative", "clever", "descriptive", "other"]
    static let defaultImageServer = "https://dearrow-thumb.ajay.app"

    var isEnabled = true
    var replacesTitles = true
    var replacesThumbnails = true
    var usesCommunityTitles = true
    var defaultsToOriginal = false
    var titleFormat = TitleFormat.titleCase
    var formatsOriginalTitles = true
    var formatsCommunityTitles = true
    var removesEmoji = true
    var capitalizesOtherLanguages = false
    var fallback = Fallback.randomTime
    var fallbackMoment = Moment.start
    var showsAvatarOnUpcoming = true
    var hidesWhileLoading = true
    var titleLines = 3
    var saturation = 100.0
    var showsSwapButtonInLists = true
    var showsSwapButtonForFormatted = true
    var casualMode = false
    /// Votes needed in each category to keep the original. Zero ignores it.
    var casualVotes = Dictionary(uniqueKeysWithValues: casualCategories.map { ($0, 1) })
    /// Channel names by ID.
    var disabledChannels: [String: String] = [:]
    var server = SponsorBlockSettings.defaultServer
    var imageServer = defaultImageServer
}
