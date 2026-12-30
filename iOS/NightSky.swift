import SwiftUI

/// The background of every page.
struct NightSky: View {
    var stars = false
    /// In the morning the stars go out and the sky turns blue.
    var day = false

    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.18, green: 0.15, blue: 0.43), Color(red: 0.05, green: 0.05, blue: 0.16)],
            startPoint: .top, endPoint: .bottom
        )
        .overlay { if stars { points } }
        .overlay {
            LinearGradient(
                colors: [
                    Color(red: 0.36, green: 0.48, blue: 0.77), Color(red: 0.33, green: 0.38, blue: 0.66),
                    Color(red: 0.28, green: 0.27, blue: 0.53),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .opacity(day ? 1 : 0)
        }
        .ignoresSafeArea()
    }

    private var points: some View {
        Canvas { context, size in
            let places: [(x: Double, y: Double, radius: Double)] = [
                (0.12, 0.17, 1.4), (0.24, 0.29, 1), (0.85, 0.16, 1.2),
                (0.90, 0.25, 1.5), (0.09, 0.34, 1.1), (0.76, 0.335, 1),
            ]
            for star in places {
                let dot = CGRect(x: star.x * size.width, y: star.y * size.height,
                                 width: star.radius * 2, height: star.radius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.6)))
            }
        }
        .accessibilityHidden(true)
    }
}

extension Color {
    /// The same light veil for every card and row.
    static let veil = Color.white.opacity(0.08)
}

extension View {
    /// Lists and forms over the night sky, like the main screen.
    func nightList() -> some View {
        scrollContentBackground(.hidden).background { NightSky() }
    }
}
