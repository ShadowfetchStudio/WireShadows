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

extension SettingsStore {
    var readingDesign: Font.Design { systemTypeface ? .default : .serif }
    var readingFont: Font { .system(size: CGFloat(readerSize), design: readingDesign) }
}

enum Theme {
    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    // Restrict tinted paper to the reading surface. Lists and controls use AppKit materials.
    static let paper = dynamic(
        light: NSColor(srgbRed: 0.988, green: 0.984, blue: 0.973, alpha: 1),
        dark: NSColor(srgbRed: 0.113, green: 0.118, blue: 0.129, alpha: 1)
    )
    static let bgCard = dynamic(
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1),
        dark: NSColor(srgbRed: 0.173, green: 0.173, blue: 0.180, alpha: 1)
    )
    static let stroke = dynamic(
        light: NSColor.black.withAlphaComponent(0.08),
        dark: NSColor.white.withAlphaComponent(0.09)
    )
    static let textMed = dynamic(
        light: NSColor(srgbRed: 0.330, green: 0.345, blue: 0.370, alpha: 1),
        dark: NSColor(srgbRed: 0.735, green: 0.750, blue: 0.775, alpha: 1)
    )
    static let textLow = textMed
    static let accent = Color.accentColor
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
