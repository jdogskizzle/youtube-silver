import Foundation

/// Fetches the rest of a list part by part.
enum Paging {
    /// The next items that are not in the list yet, and where to go on after.
    /// Skips parts without any, such as those with only Shorts in them.
    static func more<Item: Identifiable>(
        after token: String, known: [Item], fetch: (String) async throws -> ([Item], String?)
    ) async throws -> (items: [Item], continuation: String?) {
        var seen = Set(known.map(\.id))
        var next = token
        for _ in 0..<5 {
            let (found, continuation) = try await fetch(next)
            let new = found.filter { seen.insert($0.id).inserted }
            if !new.isEmpty || continuation == nil { return (new, continuation) }
            next = continuation ?? ""
        }
        return ([], nil)
    }
}
