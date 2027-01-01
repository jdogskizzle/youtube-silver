import SwiftUI

/// Says what was skipped, or offers to skip, with a button to undo or accept.
struct SkipNoticeView: View {
    let notice: SkipNotice
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(settings.color(notice.segment.category)).frame(width: 9, height: 9)
            if !isSmall { Text(message).lineLimit(1) }
            Button(action: player.acceptNotice) { Text(button).fontWeight(.bold) }
            Button(action: player.dismissNotice) {
                Image(systemName: "xmark").font(.caption2.weight(.bold))
            }
            .accessibilityLabel("Dismiss")
        }
        .font(.footnote)
        .foregroundColor(.white)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Color.black.opacity(0.8), in: Capsule())
        .opacity(isFaded ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("skip-notice")
    }

    private var isAutomatic: Bool { notice.kind == .skipped || notice.kind == .muted }

    private var isSmall: Bool {
        let style = settings.values.sponsorBlock.noticeStyle
        return style == .small || (style == .smallForAuto && isAutomatic)
    }

    private var isFaded: Bool {
        let style = settings.values.sponsorBlock.noticeStyle
        return style == .faded || (style == .fadedForAuto && isAutomatic)
    }

    private var message: String {
        let title = notice.segment.title
        switch notice.kind {
        case .skipped: return notice.segment.action == .poi ? "Skipped to highlight" : "\(title) skipped"
        case .muted: return "\(title) muted"
        case .offer: return title
        case .upcoming: return "\(title) coming up"
        case .highlight: return "Highlight at \(timestamp(notice.segment.start))"
        }
    }

    private var button: String {
        switch notice.kind {
        case .skipped: return notice.segment.action == .poi ? "Go back" : "Unskip"
        case .muted: return "Unmute"
        case .offer, .highlight: return "Skip"
        case .upcoming: return "Don't skip"
        }
    }
}

/// Marks a video that belongs to one category from start to finish.
struct CategoryPill: View {
    let category: SegmentCategory
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        // A label would take on the look of the list it is in.
        HStack(spacing: 5) { Image(systemName: "info.circle.fill"); Text(category.title) }
            .accessibilityElement(children: .combine)
            .font(.caption.weight(.semibold))
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.5), radius: 1)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(settings.color(category), in: Capsule())
    }
}

struct SegmentList: View {
    let segments: [Segment]
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var settings: SettingsStore
    @State private var isOpen = true

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(spacing: 0) {
                ForEach(segments) { segment in
                    HStack(spacing: 10) {
                        Button { player.seek(to: segment.start) } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(settings.color(segment.category)).frame(width: 4, height: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(segment.title)
                                    Text(detail(segment)).font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        if segment.action == .skip {
                            Button { player.seek(to: segment.end) } label: {
                                Image(systemName: "forward.end.fill").frame(width: 40, height: 36)
                            }
                            .accessibilityLabel("Skip \(segment.title)")
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
            .buttonStyle(.plain)
            .disabled(player.isParked || player.isStarting || player.error != nil)
        } label: {
            Text("Segments (\(segments.count))").font(.subheadline.weight(.medium))
        }
        .font(.footnote)
        .tint(.secondary)
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("segments")
    }

    private func detail(_ segment: Segment) -> String {
        let start = timestamp(segment.start)
        if segment.action == .poi { return start }
        return "\(start) – \(timestamp(segment.end))" + (segment.action == .mute ? " · Mute" : "")
    }
}
