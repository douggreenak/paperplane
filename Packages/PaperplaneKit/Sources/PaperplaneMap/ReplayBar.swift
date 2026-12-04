import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// Scrubs through the traffic seen earlier.
struct ReplayBar: View {
    let span: ClosedRange<Date>
    @Binding var time: Date?
    @State private var isPlaying = false

    /// Seconds of history shown per second of playback.
    private static let speed = 15.0

    var body: some View {
        let shown = min(max(time ?? span.lowerBound, span.lowerBound), span.upperBound)
        VStack(spacing: Spacing.small) {
            HStack {
                Text("Replay").font(.headline)
                Spacer()
                Text(shown, format: .dateTime.hour().minute().second()).monospacedDigit()
                Button("Close", systemImage: "xmark") { time = nil }
                    .labelStyle(.iconOnly)
            }
            HStack {
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    if !isPlaying && shown >= span.upperBound { time = span.lowerBound }
                    isPlaying.toggle()
                }
                .labelStyle(.iconOnly)
                Slider(
                    value: Binding(
                        get: { shown.timeIntervalSince(span.lowerBound) },
                        set: {
                            isPlaying = false
                            time = span.lowerBound.addingTimeInterval($0)
                        }),
                    in: 0...span.upperBound.timeIntervalSince(span.lowerBound)
                )
                .accessibilityLabel("Replay time")
            }
            Text("Only what was received in view while Paperplane was open.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: CornerRadius.card))
        .task(id: isPlaying) {
            guard isPlaying else { return }
            while (try? await Task.sleep(for: .milliseconds(200))) != nil {
                guard let current = time, current < span.upperBound else { break }
                time = current.addingTimeInterval(0.2 * Self.speed)
            }
            isPlaying = false
        }
    }
}
