import SwiftUI

// Pieces that the iPhone's and the Mac's main screens have in common.

struct SheetContent: View {
    let sheet: Router.Sheet

    var body: some View {
        switch sheet {
        case .web(let url, let isSignIn): WebSheet(url: url, isSignIn: isSignIn)
        case .save(let video): SaveView(video: video)
        case .account: AccountView()
        case .diagnostics: DiagnosticsView()
        case .tabs:
            #if os(iOS)
            TabsView()
            #else
            EmptyView() // The sidebar lists them.
            #endif
        }
    }
}

struct Toast: View {
    @EnvironmentObject private var page: YouTubePage

    var body: some View {
        if let message = page.toast {
            HStack(spacing: 14) {
                Text(message)
                if page.toastUndo != nil {
                    Button("Undo") { page.undo() }.buttonStyle(.plain).foregroundColor(.accentColor)
                }
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .allowsHitTesting(page.toastUndo != nil)
        }
    }
}

/// Offers to pick up what another device is playing.
struct ContinueBanner: View {
    @EnvironmentObject private var cloud: CloudSync

    var body: some View {
        if let tab = cloud.elsewhere {
            HStack(spacing: 10) {
                Image(systemName: tab.watch.device.name == "Mac" ? "laptopcomputer" : "iphone")
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Playing on your \(tab.watch.device.name)").foregroundColor(.secondary)
                    VideoTitle(video: tab.video).font(.caption.weight(.medium))
                    #if os(macOS)
                    Button("Continue here") { cloud.continueHere() }.controlSize(.small).padding(.top, 3)
                    #endif
                }
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                #if os(iOS)
                Button("Continue here") { cloud.continueHere() }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                #endif
                Button { cloud.dismissElsewhere() } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                        .frame(width: 24, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide")
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 10)
        }
    }
}

struct AccountButton: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { router.sheet = .account } label: {
            if let avatar = page.accounts.first(where: \.isSelected)?.avatar {
                Avatar(url: avatar, size: 28)
            } else {
                Image(systemName: page.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
            }
        }
        .accessibilityLabel("Account and settings")
    }
}

struct RoutePage: View {
    let route: Route

    var body: some View {
        switch route {
        case .channel(let channel): ChannelView(channel: channel)
        case .playlist(let playlist): PlaylistView(playlist: playlist)
        case .history: FeedView(source: .history).pageTitle("History")
        case .channels: ChannelsView()
        case .search(let query): FeedView(source: .search(query)).pageTitle(query)
        }
    }
}
