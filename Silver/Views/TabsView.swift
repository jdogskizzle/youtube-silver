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
            Text(tab.video.title).font(.caption.weight(.medium)).lineLimit(2)
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
    }
}
