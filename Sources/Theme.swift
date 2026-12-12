import SwiftUI
import AppKit

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum Theme {
    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    static let bgDeep = dynamic(
        light: NSColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1),
        dark: NSColor(srgbRed: 0.110, green: 0.110, blue: 0.118, alpha: 1)
    )
    static let bgRaised = dynamic(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1),
        dark: NSColor(srgbRed: 0.137, green: 0.137, blue: 0.149, alpha: 1)
    )
    static let bgCard = dynamic(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1),
        dark: NSColor(srgbRed: 0.173, green: 0.173, blue: 0.180, alpha: 1)
    )
    static let bgSubtle = dynamic(
        light: NSColor(srgbRed: 0.925, green: 0.925, blue: 0.941, alpha: 1),
        dark: NSColor(srgbRed: 0.200, green: 0.200, blue: 0.212, alpha: 1)
    )
    static let stroke = dynamic(
        light: NSColor.black.withAlphaComponent(0.08),
        dark: NSColor.white.withAlphaComponent(0.09)
    )
    static let textHi = dynamic(
        light: NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1),
        dark: NSColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1)
    )
    static let textMed = dynamic(
        light: NSColor(srgbRed: 0.431, green: 0.431, blue: 0.451, alpha: 1),
        dark: NSColor(srgbRed: 0.596, green: 0.596, blue: 0.616, alpha: 1)
    )
    static let textLow = dynamic(
        light: NSColor(srgbRed: 0.525, green: 0.525, blue: 0.545, alpha: 1),
        dark: NSColor(srgbRed: 0.455, green: 0.455, blue: 0.475, alpha: 1)
    )
    static let accent = dynamic(
        light: NSColor(srgbRed: 0.000, green: 0.478, blue: 1.000, alpha: 1),
        dark: NSColor(srgbRed: 0.039, green: 0.518, blue: 1.000, alpha: 1)
    )
    /// Alias preserved for secondary views; mapped to Apple System Blue.
    static let gold = accent
    static let aqua = dynamic(
        light: NSColor(srgbRed: 0.000, green: 0.443, blue: 0.643, alpha: 1),
        dark: NSColor(srgbRed: 0.392, green: 0.824, blue: 1.000, alpha: 1)
    )
    static let success = dynamic(
        light: NSColor(srgbRed: 0.141, green: 0.541, blue: 0.239, alpha: 1),
        dark: NSColor(srgbRed: 0.188, green: 0.820, blue: 0.345, alpha: 1)
    )
    static let warning = dynamic(
        light: NSColor(srgbRed: 0.698, green: 0.314, blue: 0.000, alpha: 1),
        dark: NSColor(srgbRed: 1.000, green: 0.624, blue: 0.039, alpha: 1)
    )
    static let danger = dynamic(
        light: NSColor(srgbRed: 0.843, green: 0.000, blue: 0.082, alpha: 1),
        dark: NSColor(srgbRed: 1.000, green: 0.271, blue: 0.227, alpha: 1)
    )
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.bgCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func anbCard() -> some View { modifier(CardStyle()) }
}
