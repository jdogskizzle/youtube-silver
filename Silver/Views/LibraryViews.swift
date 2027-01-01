import SwiftUI

/// Recent history and playlists, like the page of the same name on YouTube.
struct LibraryView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @State private var history: [Video] = []
    @State private var playlists: [Playlist] = []
    @State private var error: String?
    @State private var isLoading = true

    var body: some View {
        List {
            if page.isSignedIn {
                Group {
                    heading("History") { router.open(.history) }
                    if !history.isEmpty { recent }
                    Text("Playlists").font(.headline).padding(12).accessibilityAddTraits(.isHeader)
                    ForEach([Playlist.watchLater, .liked] + playlists) { PlaylistRow(playlist: $0) }
                    if isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
                    if let error = error { Text(error).foregroundColor(.secondary).padding(12) }
                    if player.video != nil { Color.clear.frame(height: Platform.miniPlayerHeight) }
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay { if !page.isSignedIn { SignInPrompt() } }
        .pageTitle("Library")
        .refreshable { await load() }
        .task(id: "\(page.isSignedIn)-\(page.session)") {
            history = []
            playlists = []
            if page.isSignedIn { await load() }
        }
    }

    private func load() async {
        isLoading = true
        error = nil
        async let recent = try? page.feed(.history)
        do { playlists = try await page.libraryPlaylists() } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
        if let videos = await recent?.videos { history = Array(videos.prefix(12)) }
        isLoading = false
    }

    private func heading(_ title: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("View all", action: action).font(.subheadline).buttonStyle(.borderless)
        }
        .padding(12)
    }

    private var recent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(history) { video in
                    Button { player.play(video) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            VideoThumbnail(video: video, progress: video.progress)
                                .frame(width: 150)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VideoTitle(video: video).font(.caption.weight(.medium))
                                .lineLimit(2).multilineTextAlignment(.leading)
                            Text(video.channelName ?? "").font(.caption2)
                                .foregroundColor(.secondary).lineLimit(1)
                        }
                        .frame(width: 150, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
        .frame(height: 146)
    }
}

struct PlaylistRow: View {
    let playlist: Playlist
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { router.open(.playlist(playlist)) } label: {
            HStack(spacing: 12) {
                Color(.secondarySystemBackground)
                    .frame(width: 112, height: 63)
                    .overlay {
                        AsyncImage(url: playlist.thumbnail) { $0.resizable().scaledToFill() } placeholder: {
                            Image(systemName: icon).foregroundColor(.secondary)
                        }
                        .allowsHitTesting(false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.title).font(.subheadline.weight(.medium)).lineLimit(2)
                    if let detail = playlist.detail {
                        Text(detail).font(.caption).foregroundColor(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("playlist")
    }

    private var icon: String {
        playlist == .watchLater ? "clock" : playlist == .liked ? "hand.thumbsup" : "list.and.film"
    }
}

struct PlaylistView: View {
    let playlist: Playlist
    @State private var title: String?

    var body: some View {
        FeedView(source: .playlist(playlist.id), isNumbered: true, onLoad: { title = $0.title }) { EmptyView() }
            .environment(\.playlist, Playlist(id: playlist.id, title: name))
            .pageTitle(name)
    }

    private var name: String { playlist.title.isEmpty ? title ?? "Playlist" : playlist.title }
}

/// Chooses which playlists hold a video. Changes are made as they are tapped.
struct SaveView: View {
    let video: Video
    @EnvironmentObject private var page: YouTubePage
    @Environment(\.dismiss) private var dismiss
    @State private var options: [SaveOption]?
    @State private var error: String?
    @State private var newTitle = ""
    @State private var isCreating = false

    var body: some View {
        SheetStack {
            List {
                if let error = error { Text(error).foregroundColor(.red) }
                Section {
                    ForEach(options ?? []) { option in
                        Button { toggle(option) } label: {
                            HStack {
                                Text(option.title).foregroundColor(.primary)
                                Spacer()
                                if option.isSaved { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityAddTraits(option.isSaved ? .isSelected : [])
                    }
                    if options == nil && error == nil { ProgressView() }
                }
                Section {
                    TextField("New playlist name", text: $newTitle)
                    Button("Create private playlist") { create() }
                        .disabled(isCreating || newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("Save to playlist")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .done) { Button("Done") { dismiss() } } }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            var found = try await page.saveOptions(for: video.id)
            if found.isEmpty {
                // Without YouTube's own list, saving still works, but whether
                // the video is already in one is unknown.
                found = (try await [Playlist.watchLater] + page.libraryPlaylists())
                    .map { SaveOption(id: $0.id, title: $0.title, isSaved: false) }
            }
            options = found
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func toggle(_ option: SaveOption) {
        set(option.id, !option.isSaved)
        error = nil
        Task {
            do { try await page.setSaved(!option.isSaved, video.id, in: option.id) } catch {
                set(option.id, option.isSaved)
                self.error = error.localizedDescription
            }
        }
    }

    private func set(_ id: String, _ saved: Bool) {
        if let index = options?.firstIndex(where: { $0.id == id }) { options?[index].isSaved = saved }
    }

    private func create() {
        isCreating = true
        error = nil
        Task {
            defer { isCreating = false }
            do {
                try await page.createPlaylist(newTitle, with: video.id)
                page.show("Saved to \(newTitle)")
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
