import SwiftUI

@MainActor
private final class CommentsModel: ObservableObject {
    @Published private(set) var comments: [Comment] = []
    @Published private(set) var continuation: String?
    @Published private(set) var postingToken: String?
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false

    func load(_ token: String, from page: YouTubePage) async {
        comments = []
        continuation = nil
        error = nil
        isLoading = true
        defer { if !Task.isCancelled { isLoading = false } }
        do {
            let result = try await page.comments(token)
            if Task.isCancelled { return }
            comments = result.comments
            continuation = result.continuation
            postingToken = result.postingToken
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func loadMore(from page: YouTubePage) async throws {
        guard let token = continuation else { return }
        let more = try await Paging.more(after: token, known: comments) {
            let result = try await page.comments($0)
            return (result.comments, result.continuation)
        }
        guard continuation == token else { return } // The list has changed since.
        comments += more.items
        continuation = more.continuation
    }
}

struct CommentsView: View {
    let videoID: String
    let token: String
    let count: String?
    /// Nil where the comments always show.
    let onClose: (() -> Void)?
    @EnvironmentObject private var page: YouTubePage
    @StateObject private var model = CommentsModel()
    @State private var showsNewest = false
    @State private var draft = ""
    @State private var isPosting = false
    @State private var reloads = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Comments").font(.headline)
                Text(count ?? "").font(.footnote).foregroundColor(.secondary)
                Spacer()
                if newest != nil {
                    Menu {
                        Picker("Sort", selection: $showsNewest) {
                            Text("Top").tag(false)
                            Text("Newest").tag(true)
                        }
                    } label: {
                        Label(showsNewest ? "Newest" : "Top", systemImage: "arrow.up.arrow.down").font(.footnote)
                    }
                    .accessibilityLabel("Sort comments")
                }
                if let onClose = onClose {
                    Button(action: onClose) { Image(systemName: "xmark").frame(width: 40, height: 44) }
                        .accessibilityLabel("Close comments")
                }
            }
            .foregroundColor(.primary)
            .frame(minHeight: 32)
            .padding(.leading, 12)
            .padding(.trailing, onClose == nil ? 12 : 0)
            Divider()
            RowList {
                Group {
                    if let token = model.postingToken { postingField(token) }
                    ForEach(model.comments) { CommentRow(comment: $0) }
                    if model.isLoading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let error = model.error {
                        Text(error).foregroundColor(.secondary)
                    } else if model.comments.isEmpty {
                        Text("No comments").foregroundColor(.secondary)
                    } else if let token = model.continuation {
                        MoreRow { try await model.loadMore(from: page) }.id(token)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .task(id: "\(showsNewest)-\(reloads)") {
            await model.load(showsNewest ? newest ?? token : token, from: page)
        }
    }

    private var newest: String? { Parser.newestFirst(token, videoID: videoID) }

    private func postingField(_ token: String) -> some View {
        HStack {
            TextField("Add a comment", text: $draft).textFieldStyle(.roundedBorder)
            Button("Post") {
                isPosting = true
                Task {
                    defer { isPosting = false }
                    do {
                        try await page.postComment(draft, token: token)
                        draft = ""
                        page.show("Comment posted")
                        reloads += 1
                    } catch {
                        page.show("Not posted. \(error.localizedDescription)")
                    }
                }
            }
            .disabled(isPosting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

private struct CommentRow: View {
    let comment: Comment
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router
    @StateObject private var replies = CommentsModel()
    @State private var showsReplies = false
    @State private var isExpanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                if let id = comment.channelID { router.open(.channel(Channel(id: id, name: comment.author))) }
            } label: { Avatar(url: comment.avatar, size: 30) }
                .accessibilityLabel(comment.author)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(comment.author).fontWeight(.semibold)
                        .foregroundColor(comment.isByCreator ? .accentColor : .primary)
                    Text(comment.age ?? "").foregroundColor(.secondary)
                }
                .font(.caption).lineLimit(1)
                LinkedText(comment.text)
                    .font(.footnote)
                    .lineLimit(isExpanded ? nil : 6)
                    .accessibilityIdentifier("comment")
                if isLong {
                    Button(isExpanded ? "Show less" : "Read more") { isExpanded.toggle() }
                        .font(.caption).foregroundColor(.secondary)
                }
                HStack(spacing: 16) {
                    if let likes = comment.likes {
                        HStack(spacing: 4) { Image(systemName: "hand.thumbsup"); Text(likes) }
                            .foregroundColor(.secondary)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(likes) likes")
                    }
                    if let token = comment.repliesToken {
                        Button(showsReplies ? "Hide replies" : comment.replyCount ?? "Replies") {
                            showsReplies.toggle()
                            if showsReplies, replies.comments.isEmpty {
                                Task { await replies.load(token, from: page) }
                            }
                        }
                        .foregroundColor(.blue)
                    }
                }
                .font(.caption.weight(.medium))
                if showsReplies {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(replies.comments) { CommentRow(comment: $0) }
                        if replies.isLoading { ProgressView() }
                        if let error = replies.error { Text(error).font(.caption) }
                        if replies.continuation != nil {
                            Button("More replies") { Task { try? await replies.loadMore(from: page) } }
                                .font(.caption.weight(.medium)).foregroundColor(.blue)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var isLong: Bool {
        comment.text.text.count > 280 || comment.text.text.filter { $0 == "\n" }.count > 5
    }
}
