import Sparkle
import SwiftUI

/// Finds, installs and restarts into new versions, using Sparkle. Builds made
/// without a signing key for updates never look for any.
@MainActor
final class Updater: ObservableObject {
    @Published private(set) var canCheck = false
    @Published var isAutomatic = false {
        didSet { if isAutomatic != controller?.updater.automaticallyDownloadsUpdates {
            controller?.updater.automaticallyDownloadsUpdates = isAutomatic
        } }
    }

    private let controller: SPUStandardUpdaterController?

    init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !key.isEmpty else {
            controller = nil
            return
        }
        let made = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller = made
        isAutomatic = made.updater.automaticallyDownloadsUpdates
        made.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    var isAvailable: Bool { controller != nil }

    func check() { controller?.checkForUpdates(nil) }
}

struct UpdateSettingsView: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Form {
            Section {
                Toggle("Install updates automatically", isOn: $updater.isAutomatic)
                Button("Check now") { updater.check() }.disabled(!updater.canCheck)
            } footer: {
                Text(updater.isAvailable
                    ? "Updates download in the background and are in place the next time you open Silver."
                    : "This copy was built without updates.")
            }
            .disabled(!updater.isAvailable)
            Section {
                Text("Version \(value("CFBundleShortVersionString")) (\(value("CFBundleVersion")))")
            }
        }
    }

    private func value(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?" }
}
