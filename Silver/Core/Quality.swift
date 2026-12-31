import Foundation

struct Quality: Identifiable, Equatable {
    let id: String
    let label: String

    /// 1080 for a label such as "1080p60".
    var height: Int { Int(label.prefix { $0.isNumber }) ?? 0 }

    /// The closest option that does not exceed `height`, or else the lowest.
    static func best(for height: Int, in options: [Quality]) -> Quality? {
        options.filter { $0.height <= height }.max { $0.height < $1.height }
            ?? options.min { $0.height < $1.height }
    }
}
