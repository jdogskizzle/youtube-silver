import SwiftUI

struct ChannelView: View {
    let channel: Channel
    @EnvironmentObject private var page: YouTubePage
    @State private var showsHome = false
    @State private var sort = 0
    @State private var sorts: [String] = []
    @State private var header: ChannelHeader?

    var body: some View {
        FeedView(source: source, onLoad: loaded) {
            VStack(alignment: .leading, spacing: 12) {
                if let banner = header?.banner {
                    Color(.secondarySystemBackground).aspectRatio(6, contentMode: .fit)
                        .overlay { AsyncImage(url: banner) { $0.resizable().scaledToFill() } placeholder: { Color.clear } }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                HStack(spacing: 12) {
                    Avatar(url: header?.avatar, size: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.title3.weight(.bold)).lineLimit(2)
                        Text((header?.details ?? []).joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if let header = header {
                        SubscribeButton(isSubscribed: header.isSubscribed ?? false, onChange: subscribe)
                    }
                }
                Picker("Section", selection: $showsHome) {
                    Text("Home").tag(true)
                    Text("Videos").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if !showsHome && !sorts.isEmpty { sortButtons }
            }
            .padding(12)
        }
        .pageTitle(name)
    }

    private var name: String { header?.name ?? channel.name }

    private var source: FeedSource {
        if showsHome { return .channelHome(channel.id) }
        return sort > 0 && sort < sorts.count ? .token(sorts[sort]) : .channel(channel.id)
    }

    private var sortButtons: some View {
        HStack(spacing: 8) {
            ForEach(Array(["Newest", "Most viewed", "Oldest"].enumerated()), id: \.offset) { index, title in
                Button(title) { sort = index }
                    .font(.footnote.weight(.medium))
                    .foregroundColor(sort == index ? Color(.systemBackground) : .primary)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(sort == index ? Color.primary : Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityAddTraits(sort == index ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }

    private func loaded(_ result: FeedPage) {
        if let found = result.header { header = found }
        if result.sorts.count == 3, sort == 0 { sorts = result.sorts }
    }

    private func subscribe(_ subscribed: Bool) {
        header?.isSubscribed = subscribed
        Task {
            do { try await page.setSubscribed(subscribed, to: channel.id) } catch {
                header?.isSubscribed = !subscribed
                page.show("Not saved. \(error.localizedDescription)")
            }
        }
    }
}

/// The newest videos of every subscribed channel, or of one picked at the top.
struct SubscriptionsView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router
    @State private var channels: [ChannelSummary] = []
    @State private var selected: ChannelSummary?

    var body: some View {
        FeedView(source: selected.map { .channel($0.id) } ?? .subscriptions, onLoad: loaded) {
            VStack(alignment: .leading, spacing: 0) {
                if !channels.isEmpty { strip }
                if let selected = selected {
                    Button { router.open(.channel(selected.channel)) } label: {
                        HStack {
                            Text(selected.channel.name).font(.headline).lineLimit(1)
                            Spacer()
                            Text("View channel").font(.subheadline).foregroundColor(.accentColor)
                        }
                        .padding(12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .pageTitle("Subscriptions")
        .onChange(of: page.session) { _ in
            channels = []
            selected = nil
        }
    }

    private var strip: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 4) {
                    ForEach(channels) { channel in
                        Button { selected = selected?.id == channel.id ? nil : channel } label: { cell(channel) }
                            .accessibilityAddTraits(selected?.id == channel.id ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8)
            }
            Button("All") { router.open(.channels) }
                .font(.subheadline.weight(.semibold)).foregroundColor(.accentColor)
                .frame(width: 48, height: 60)
        }
        .buttonStyle(.plain)
        .frame(height: 88)
    }

    private func cell(_ channel: ChannelSummary) -> some View {
        VStack(spacing: 5) {
            Avatar(url: channel.avatar, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    if channel.hasNew {
                        Circle().fill(Color.accentColor).frame(width: 12, height: 12)
                            .overlay { Circle().stroke(Color(.systemBackground), lineWidth: 2) }
                    }
                }
            Text(channel.channel.name).font(.caption2).lineLimit(1)
        }
        .frame(width: 68)
        .padding(.vertical, 6)
        .background(selected?.id == channel.id ? Color(.secondarySystemFill) : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
        .opacity(selected == nil || selected?.id == channel.id ? 1 : 0.5)
    }

    private func loaded(_ result: FeedPage) {
        guard selected == nil else { return }
        if !result.subscriptions.isEmpty {
            channels = result.subscriptions
        } else if page.isSignedIn, channels.isEmpty {
            Task { channels = (try? await page.subscribedChannels()) ?? [] }
        }
    }
}

struct ChannelsView: View {
    @EnvironmentObject private var page: YouTubePage
    @State private var channels: [ChannelSummary]?
    @State private var text = ""

    var body: some View {
        List {
            ForEach(shown) { channel in
                ChannelRow(summary: channel).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            }
            Color.clear.frame(height: Platform.miniPlayerHeight).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .overlay {
            if channels == nil { ProgressView() }
            else if shown.isEmpty { Text("No channels").foregroundColor(.secondary) }
        }
        .filterField($text, prompt: "Find a channel")
        .pageTitle("Channels")
        .task { if channels == nil { channels = (try? await page.subscribedChannels()) ?? [] } }
    }

    private var shown: [ChannelSummary] {
        (channels ?? []).filter { text.isEmpty || $0.channel.name.localizedCaseInsensitiveContains(text) }
    }
}

struct ChannelRow: View {
    let summary: ChannelSummary
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { router.open(.channel(summary.channel)) } label: {
            HStack(spacing: 14) {
                Avatar(url: summary.avatar, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.channel.name).font(.subheadline.weight(.medium))
                    if let detail = summary.detail {
                        Text(detail).font(.caption).foregroundColor(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("channel")
    }
}
