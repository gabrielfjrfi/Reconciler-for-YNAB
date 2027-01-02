import SwiftUI

enum AppTheme {
    static let card = Color(red: 14 / 255, green: 16 / 255, blue: 40 / 255)
    static let featureCard = Color(red: 35 / 255, green: 42 / 255, blue: 91 / 255)
    static let accent = Color(red: 115 / 255, green: 124 / 255, blue: 255 / 255)
    /// A lighter accent that stays readable as small text: suggested categories.
    static let suggestion = Color(red: 169 / 255, green: 175 / 255, blue: 255 / 255)
    static let standout = Color(red: 255 / 255, green: 126 / 255, blue: 45 / 255)

    // What a category has left, in YNAB's own colours (its dark theme).
    static let overspent = Color(red: 0xBF / 255, green: 0x2E / 255, blue: 0x3B / 255)
    static let overspentText = Color(red: 1, green: 1, blue: 1)
    static let underfunded = Color(red: 0xF6 / 255, green: 0xC9 / 255, blue: 0x1D / 255)
    static let underfundedText = Color(red: 0x36 / 255, green: 0x2C / 255, blue: 0x05 / 255)
    static let empty = Color(red: 0x3C / 255, green: 0x3E / 255, blue: 0x53 / 255)
    static let emptyText = Color(red: 0x9B / 255, green: 0x9C / 255, blue: 0xAA / 255)
    static let funded = Color(red: 0x77 / 255, green: 0xBA / 255, blue: 0x21 / 255)
    static let fundedText = Color(red: 0x1D / 255, green: 0x30 / 255, blue: 0x0D / 255)
    /// What a send changed, on `empty`.
    static let changeText = Color(red: 0xE4 / 255, green: 0xE5 / 255, blue: 0xEE / 255)
}

struct AppGradientBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 68 / 255, green: 55 / 255, blue: 184 / 255),
                    Color(red: 50 / 255, green: 106 / 255, blue: 160 / 255),
                    Color(red: 0 / 255, green: 168 / 255, blue: 117 / 255)
                ],
                startPoint: .topLeading,
                endPoint: .topTrailing
            )

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.25),
                    .init(color: Color(red: 7 / 255, green: 19 / 255, blue: 41 / 255), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

private struct AppListSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(AppGradientBackground())
            .environment(\.colorScheme, .dark)
            .tint(AppTheme.accent)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

extension View {
    func appListSurface() -> some View {
        modifier(AppListSurfaceModifier())
    }

    func appCardRows() -> some View {
        listRowBackground(AppTheme.card.opacity(0.96))
    }
}
