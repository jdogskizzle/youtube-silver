import Foundation

/// Tolerant access to YouTube's deeply nested, frequently changing responses.
struct JSON {
    let raw: Any?

    init(_ raw: Any?) { self.raw = raw }

    init(data: Data) throws {
        raw = try JSONSerialization.jsonObject(with: data)
    }

    subscript(key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }

    var array: [JSON] { (raw as? [Any] ?? []).map(JSON.init) }
    var string: String? { raw as? String }
    var double: Double? { (raw as? NSNumber)?.doubleValue }
    var exists: Bool { raw != nil }

    /// Text in any of the forms YouTube uses for it.
    var text: String? {
        let text = string ?? self["content"].string ?? self["simpleText"].string
            ?? self["runs"].array.compactMap { $0["text"].string }.joined()
        return text.isEmpty ? nil : text
    }

    /// Every value stored under one of `keys`, at any depth, in display order.
    /// Does not look inside anything stored under `ignored`.
    func all(_ keys: Set<String>, except ignored: Set<String> = []) -> [(key: String, value: JSON)] {
        var found: [(key: String, value: JSON)] = []
        func walk(_ value: Any) {
            if let list = value as? [Any] {
                list.forEach(walk)
            } else if let object = value as? [String: Any] {
                // Sorted because dictionaries have no order of their own.
                for (key, child) in object.sorted(by: { $0.key < $1.key }) where !ignored.contains(key) {
                    if keys.contains(key) { found.append((key, JSON(child))) } else { walk(child) }
                }
            }
        }
        if let raw = raw { walk(raw) }
        return found
    }

    func first(_ key: String) -> JSON { all([key]).first?.value ?? JSON(nil) }
}
