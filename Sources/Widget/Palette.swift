import SwiftUI

// The desktop can remove the container background or replace all hues with a tint.
struct WatchPalette {
    let dark: Bool
    let monochrome: Bool
    private func ink(_ pair: WatchColor) -> Color {
        let hex = dark ? pair.night : pair.day
        return Color(
            .sRGB, red: Double(hex >> 16) / 255,
            green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var primary: Color { monochrome ? .primary : ink(.primary) }
    var subtle: Color { monochrome ? .primary.opacity(0.76) : ink(.subtle) }
    var quota: Color { monochrome ? .primary : ink(.quota) }
    var edge: Color { monochrome ? .primary : ink(.edge) }
    var forecast: Color { monochrome ? .primary : ink(.forecast) }
    var low: Color { monochrome ? .primary : ink(.low) }
    var hairline: Color { primary.opacity(dark ? 0.18 : 0.13) }
    var background: LinearGradient {
        LinearGradient(
            colors: [
                ink(.base), ink(.middle),
                ink(.top),
            ], startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

struct WidgetSurface: View {
    @Environment(\.colorScheme) var scheme
    var body: some View { WatchPalette(dark: scheme == .dark, monochrome: false).background }
}
