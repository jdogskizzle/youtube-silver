import SwiftUI

/// Shows how many tabs are open, and opens the list of them.
struct TabsButton: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { router.sheet = .tabs } label: {
            Text("\(player.list.tabs.count)")
                .font(.caption.weight(.bold).monospacedDigit())
                .frame(minWidth: 22, minHeight: 22)
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(lineWidth: 1.8) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Tabs")
        .accessibilityValue("\(player.list.tabs.count)")
    }
}

/// The open tabs along the bottom of the watch screen.
struct TabStrip: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 0) {
            Button { player.isExpanded = false } label: {
                Image(systemName: "house").frame(width: 44, height: 48)
            }
            .accessibilityLabel("Browse videos")
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(player.list.tabs) { chip($0).id($0.id) }
                    }
                }
                .onAppear { scroll.scrollTo(player.list.currentID, anchor: .center) }
                .onChange(of: player.list.currentID) { id in
                    withAnimation { scroll.scrollTo(id, anchor: .center) }
                }
            }
            TabsButton()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .frame(height: 52)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func chip(_ tab: VideoTab) -> some View {
        let isCurrent = tab.id == player.list.currentID
        return HStack(spacing: 6) {
            Button { player.select(tab.id) } label: {
                HStack(spacing: 6) {
                    VideoThumbnail(video: tab.video, progress: nil, showsBadges: false)
                        .frame(width: 50, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    VideoTitle(video: tab.video)
                        .font(.caption2.weight(isCurrent ? .semibold : .regular))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(width: 84, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("strip-tab")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if isCurrent {
                Button { player.close(tab.id) } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.bold))
                        .foregroundColor(.secondary).frame(width: 26, height: 36)
                }
                .accessibilityLabel("Close current tab")
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 40)
        .background(isCurrent ? Color(.systemFill) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }
}

struct TabsView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(player.list.tabs) { card($0) }
                }
                .padding(14)
                if !player.recentlyClosed.isEmpty { recentlyClosed }
            }
            .navigationTitle("Tabs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close all", role: .destructive) {
                        player.closeAll()
                        router.sheet = nil
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { router.sheet = nil }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { player.saveProgress() } // Brings the progress bars up to date.
    }

    private var recentlyClosed: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recently closed").font(.headline)
            ForEach(player.recentlyClosed.prefix(20)) { tab in
                Button {
                    player.reopenClosed(tab.id)
                    router.sheet = nil
                } label: {
                    HStack(spacing: 10) {
                        VideoThumbnail(
                            video: tab.video,
                            progress: tab.watch.duration > 0 ? tab.watch.time / tab.watch.duration : nil,
                            showsBadges: false)
                            .frame(width: 80, height: 45)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VideoTitle(video: tab.video).font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("closed-tab")
            }
        }
        .padding(14)
    }

    private func card(_ tab: VideoTab) -> some View {
        let isCurrent = tab.id == player.list.currentID
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                player.select(tab.id)
                router.sheet = nil
            } label: {
                VideoThumbnail(
                    video: tab.video,
                    progress: tab.duration > 0 ? tab.time / tab.duration : nil)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.accentColor, lineWidth: isCurrent ? 3 : 0)
                    }
            }
            .accessibilityLabel(tab.video.title)
            .accessibilityIdentifier("tab")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .overlay(alignment: .topTrailing) {
                Button {
                    player.close(tab.id)
                    if player.list.tabs.isEmpty { router.sheet = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.7))
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close \(tab.video.title)")
            }
            VideoTitle(video: tab.video).font(.caption.weight(.medium)).lineLimit(2)
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
    }
}
