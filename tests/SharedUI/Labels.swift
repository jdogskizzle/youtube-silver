import XCTest

extension XCUIApplication {
    /// The labels of everything with that identifier, read all at once because
    /// a list can change while its elements are read one by one.
    func labels(of identifier: String) -> Set<String> {
        var found = Set<String>()
        func walk(_ element: XCUIElementSnapshot) {
            if element.identifier == identifier {
                found.insert(element.label.isEmpty ? element.value as? String ?? "" : element.label)
            }
            element.children.forEach(walk)
        }
        if let all = try? snapshot() { walk(all) }
        return found
    }
}
