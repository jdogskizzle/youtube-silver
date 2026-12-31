import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    @Published var values: AppSettings {
        didSet {
            if values != oldValue {
                UserDefaults.standard.set(try? JSONEncoder().encode(values), forKey: Self.key)
            }
        }
    }
    /// Videos switched between DeArrow's and YouTube's version by hand.
    @Published var swapped: Set<String> = []

    private static let key = "settings"

    init() {
        values = UserDefaults.standard.data(forKey: Self.key).map(AppSettings.load) ?? AppSettings()
    }

    func toggleSwap(_ id: String) {
        if swapped.remove(id) == nil { swapped.insert(id) }
    }
}
