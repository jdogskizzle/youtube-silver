import Foundation

/// Calms shouted titles while leaving names and abbreviations alone.
enum TitleFormatter {
    private static let minorWords: Set<String> = [
        "a", "an", "the", "and", "but", "or", "nor", "for", "so", "yet", "as", "at", "by", "in",
        "of", "on", "per", "to", "via", "vs", "vs.", "from", "into", "with",
    ]
    private static let acronyms: Set<String> = [
        "AI", "AMD", "API", "ASMR", "BBC", "CEO", "CIA", "CPU", "DIY", "DJ", "DVD", "EU", "EV", "FAQ",
        "FBI", "GPU", "GTA", "HD", "HDR", "IBM", "IQ", "LED", "LEGO", "MIT", "NASA", "NBA", "NES",
        "NFL", "PC", "PS4", "PS5", "RC", "RGB", "RPG", "RTX", "SNES", "SSD", "SUV", "TED", "TV",
        "UFO", "UK", "UN", "US", "USA", "USB", "VFX", "VR", "WWI", "WWII",
    ]
    /// Short words often written in capitals for emphasis, not as acronyms.
    private static let shouted: Set<String> = [
        "ALL", "AND", "ARE", "BAD", "BEST", "BIG", "BUT", "BUY", "CAN", "DAY", "DID", "DO", "DONT",
        "EVER", "FAST", "FOR", "FREE", "FROM", "FULL", "GET", "GO", "GOOD", "GOT", "HAS", "HAVE", "HE",
        "HER", "HIS", "HOW", "HUGE", "IN", "IS", "IT", "ITS", "JUST", "LAST", "LIVE", "MADE", "MAKE",
        "MORE", "MOST", "MY", "NEW", "NO", "NOT", "NOW", "OF", "OFF", "OLD", "ON", "ONE", "ONLY",
        "OR", "OUR", "OUT", "OVER", "REAL", "SAD", "SHE", "SO", "STOP", "THAT", "THE", "THEY",
        "THIS", "TO", "TOO", "TOP", "TWO", "UP", "VERY", "WAR", "WAS", "WAY", "WE", "WHAT", "WHEN",
        "WHO", "WHY", "WILL", "WITH", "WOW", "YES", "YOU", "YOUR",
    ]

    static func format(
        _ title: String, as format: DeArrowSettings.TitleFormat, removingEmoji: Bool
    ) -> String {
        let source = removingEmoji ? removeEmoji(title) : title
        let words = source.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return title }

        let isShouting = share(of: words) { letters($0).count > 1 && isUppercase($0) } > 0.5
        // If most words are capitalized, capitals say nothing about names.
        let isTitleCase = share(of: words.filter { letters($0).count > 3 }) { startsUppercase($0) } > 0.7

        var startsSentence = true
        let result = words.enumerated().map { index, word -> String in
            defer { startsSentence = endsSentence(word) }
            // Submitters mark words that must keep their capitals with ">".
            if word.hasPrefix(">"), word.count > 1 { return String(word.dropFirst()) }
            if format == .off || keepsCapitals(word, isShouting: isShouting) { return word }
            if ["i", "i'm", "i'll", "i've", "i'd"].contains(bare(word)) { return capitalize(word) }

            switch format {
            case .off: return word
            case .lowerCase: return word.lowercased()
            case .capitalizeWords: return capitalize(word)
            case .titleCase:
                let isEdge = startsSentence || index == words.count - 1
                return !isEdge && minorWords.contains(bare(word)) ? word.lowercased() : capitalize(word)
            case .firstLetter: return startsSentence ? capitalize(word) : word.lowercased()
            case .sentenceCase:
                let mayBeName = !isShouting && !isTitleCase && startsUppercase(word) && !isUppercase(word)
                return startsSentence || mayBeName ? capitalize(word) : word.lowercased()
            }
        }
        return result.joined(separator: " ")
    }

    static func removeEmoji(_ text: String) -> String {
        let kept = text.unicodeScalars.filter { scalar in
            let properties = scalar.properties
            let isJoiner = scalar.value == 0x200D || (0xFE00...0xFE0F).contains(scalar.value)
            return !(properties.isEmojiPresentation || properties.isEmojiModifier || isJoiner
                || (properties.isEmoji && scalar.value > 0x238C))
        }
        let result = String(String.UnicodeScalarView(kept))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return result.isEmpty ? text : result
    }

    private static func keepsCapitals(_ word: String, isShouting: Bool) -> Bool {
        if word.hasPrefix("@") || word.hasPrefix("#") || word.contains("://") { return true }
        let letters = self.letters(word)
        guard letters.contains(where: \.isUppercase) else { return false }
        if !isUppercase(word) {
            // Capitals inside a word, as in iPhone, are deliberate. Hyphenated
            // words are not: each part just starts with one.
            return word.split(whereSeparator: { "-/’'".contains($0) })
                .contains { self.letters(String($0)).dropFirst().contains(where: \.isUppercase) }
        }
        let core = letters.uppercased()
        if acronyms.contains(core) || word.contains(where: \.isNumber) { return true }
        return !isShouting && (2...4).contains(letters.count) && !shouted.contains(core)
    }

    /// Raises the first letter, and those after hyphens, and lowers the rest.
    private static func capitalize(_ word: String) -> String {
        var isStart = true
        return String(word.flatMap { character -> String in
            defer { isStart = "-/(\"“[".contains(character) || (isStart && !character.isLetter && !character.isNumber) }
            return isStart ? character.uppercased() : character.lowercased()
        })
    }

    private static func endsSentence(_ word: String) -> Bool {
        word.last.map { ".!?:|-–—".contains($0) } ?? false
    }

    private static func letters(_ word: String) -> String { word.filter(\.isLetter) }
    private static func bare(_ word: String) -> String {
        word.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: ",!?:;\"“”()[]"))
    }
    private static func isUppercase(_ word: String) -> Bool {
        let letters = self.letters(word)
        return !letters.isEmpty && letters.allSatisfy(\.isUppercase)
    }
    private static func startsUppercase(_ word: String) -> Bool { letters(word).first?.isUppercase ?? false }
    private static func share(of words: [String], where test: (String) -> Bool) -> Double {
        let relevant = words.filter { !letters($0).isEmpty }
        return relevant.isEmpty ? 0 : Double(relevant.filter(test).count) / Double(relevant.count)
    }
}
