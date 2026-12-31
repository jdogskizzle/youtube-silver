import SwiftUI

/// The progress line with SponsorBlock's segments drawn on it.
struct SeekTrack: View {
    let time: Double
    let duration: Double
    let segments: [Segment]
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / max(duration, 1)
            ZStack(alignment: .leading) {
                Color.white.opacity(0.35)
                Color.red.frame(width: min(time, duration) * scale)
                ForEach(segments) { segment in
                    // Points and chapter starts have no width of their own.
                    let isMark = segment.action == .poi || segment.action == .chapter
                    settings.color(segment.category)
                        .opacity(0.9)
                        .frame(width: isMark ? 3 : max(2, (min(segment.end, duration) - segment.start) * scale))
                        .offset(x: min(segment.start, duration) * scale)
                }
            }
        }
        .clipped()
    }
}

struct SeekBar: View {
    let time: Double
    let duration: Double
    let segments: [Segment]
    @Binding var scrubTime: Double?
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .leading) {
                SeekTrack(time: scrubTime ?? time, duration: duration, segments: segments)
                    .frame(height: scrubTime == nil ? 4 : 7)
                    .clipShape(Capsule())
                Circle().fill(Color.red)
                    .frame(width: scrubTime == nil ? 13 : 18)
                    .position(x: (scrubTime ?? time) / max(duration, 1) * width,
                              y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { scrubTime = min(max($0.location.x / width, 0), 1) * duration }
                .onEnded { _ in
                    if let time = scrubTime { onSeek(time) }
                    scrubTime = nil
                })
        }
        .frame(height: 28)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { time }, set: onSeek), in: 0...max(duration, 1))
                .accessibilityLabel("Position")
        }
    }
}
