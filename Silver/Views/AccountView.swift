import SwiftUI

extension Router.Sheet {
    static let signIn = web(google("ServiceLogin"), isSignIn: true)
    static let addAccount = web(google("AddSession"), isSignIn: true)

    /// The address YouTube's own sign-in button opens.
    private static func google(_ page: String) -> URL {
        URL(string: "https://accounts.google.com/\(page)?service=youtube&uilel=3&passive=true"
            + "&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue"
            + "%26app%3Dm%26next%3D%252F")!
    }
}

struct AccountView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router
    @State private var confirmsSignOut = false

    var body: some View {
        SheetStack {
            List {
                if page.isSignedIn { signedIn } else {
                    Section {
                        Button("Sign in") { router.sheet = .signIn }
                    } footer: {
                        Text("You sign in on Google's own page. Silver never sees your password.")
                    }
                }
                Section("Settings") {
                    NavigationLink("Playback and captions") { PlaybackSettingsView() }
                    NavigationLink("SponsorBlock") { SponsorBlockSettingsView() }
                    NavigationLink("DeArrow") { DeArrowSettingsView() }
                    #if os(iOS)
                    NavigationLink("Tabs on all devices") { SyncSettingsView() }
                    #endif
                }
                Section {
                    Button("Open YouTube") { router.sheet = .web(YouTubePage.home) }
                    Button("Diagnostics") { router.sheet = .diagnostics }
                }
            }
            .navigationTitle("Account and settings")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .done) { Button("Done") { router.sheet = nil } } }
        }
        .task { await page.refreshAccounts() }
    }

    @ViewBuilder
    private var signedIn: some View {
        Section {
            if page.accounts.isEmpty { Text("Signed in") }
            ForEach(page.accounts) { account in
                Button {
                    router.sheet = nil
                    Task { await page.switchTo(account) }
                } label: { row(account) }
                    .buttonStyle(.plain)
                    .disabled(account.isSelected || account.switchPath == nil)
            }
            Button("Add another account") { router.sheet = .addAccount }
        }
        Section {
            Button("Manage Google Account") {
                router.sheet = .web(URL(string: "https://myaccount.google.com/")!)
            }
            Button("Sign out", role: .destructive) { confirmsSignOut = true }
                .confirmationDialog(
                    "Sign out of every account in Silver?", isPresented: $confirmsSignOut,
                    titleVisibility: .visible
                ) {
                    Button("Sign out", role: .destructive) { Task { await page.signOut() } }
                }
        } footer: {
            Text("Signing out removes all accounts from this app. Your open tabs stay.")
        }
    }

    private func row(_ account: Account) -> some View {
        HStack(spacing: 12) {
            Avatar(url: account.avatar, size: 40)
            VStack(alignment: .leading) {
                Text(account.name)
                if let handle = account.handle {
                    Text(handle).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            if account.isSelected { Image(systemName: "checkmark").foregroundColor(.accentColor) }
        }
        .contentShape(Rectangle())
    }
}
