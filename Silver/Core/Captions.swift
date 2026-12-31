import Foundation

struct CaptionTrack: Identifiable, Equatable {
    let id: String
    let name: String
    let language: String
    let isAutomatic: Bool

    /// The track to turn on by default, and the language to translate it to if
    /// it is not already in that language.
    static func preferred(
        in tracks: [CaptionTrack], settings: CaptionSettings, phoneLanguage: String
    ) -> (track: CaptionTrack, translation: String?)? {
        let wanted = settings.language.isEmpty ? phoneLanguage : settings.language
        func base(_ code: String) -> Substring { code.split(separator: "-").first ?? "" }
        let usable = tracks.filter { settings.allowsAutomatic || !$0.isAutomatic }
            // Written captions are better than automatic ones.
            .sorted { !$0.isAutomatic && $1.isAutomatic }
        if let match = usable.first(where: { $0.language == wanted })
            ?? usable.first(where: { base($0.language) == base(wanted) }) {
            return (match, nil)
        }
        return settings.translates ? usable.first.map { ($0, wanted) } : nil
    }
}
