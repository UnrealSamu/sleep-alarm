import SwiftUI

extension Color {
    static let moon = Color(red: 1, green: 0.82, blue: 0.56)
}

/// The moon fills up during the night: a crescent in the evening, full when the
/// chosen hours of sleep are complete.
struct MoonView: View {
    /// 0 is dark, 1 is full.
    let phase: Double
    /// The part not lit yet. Tinted watch faces only keep the opacity.
    var dark = Color(red: 0.29, green: 0.25, blue: 0.57)

    /// Shown before falling asleep.
    nonisolated static let evening = 0.2

    nonisolated static func phase(onset: Date, alarm: Date, now: Date) -> Double {
        let total = alarm.timeIntervalSince(onset)
        guard total > 0 else { return 1 }
        let slept = min(max(now.timeIntervalSince(onset) / total, 0), 1)
        return evening + (1 - evening) * slept
    }

    var body: some View {
        ZStack {
            Circle().fill(dark)
            LitPart(phase: phase).fill(LinearGradient(
                colors: [Color(red: 1, green: 0.91, blue: 0.72), Color(red: 1, green: 0.74, blue: 0.49)],
                startPoint: .top, endPoint: .bottom))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The left edge of the disc, closed by the curved line between light and dark.
    private struct LitPart: Shape {
        let phase: Double

        func path(in rect: CGRect) -> Path {
            let radius = min(rect.width, rect.height) / 2
            let steps = 60
            var edge: [CGPoint] = []
            var shadow: [CGPoint] = []
            for i in 0...steps {
                let angle = Double.pi * (Double(i) / Double(steps) - 0.5)
                let y = rect.midY + radius * CGFloat(sin(angle))
                let half = radius * CGFloat(cos(angle))
                edge.append(CGPoint(x: rect.midX - half, y: y))
                shadow.append(CGPoint(x: rect.midX + half * CGFloat(2 * phase - 1), y: y))
            }
            var path = Path()
            path.addLines(edge + shadow.reversed())
            path.closeSubpath()
            return path
        }
    }
}

/// "8 ore", "8 h 30 min", "20 min".
func sleepText(minutes: Int) -> String {
    let hours = minutes / 60, rest = minutes % 60
    if hours == 0 { return "\(rest) min" }
    if rest > 0 { return "\(hours) h \(rest) min" }
    return hours == 1 ? "1 ora" : "\(hours) ore"
}

/// Rounded up, so that it never says 0 while the alarm is still to come.
func minutesLeft(until date: Date, from now: Date) -> Int {
    max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
}
