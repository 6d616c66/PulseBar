import AppKit
import SwiftUI

enum MenuBarFontDesign: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case rounded = "rounded"
    case monospaced = "monospaced"

    var id: String { rawValue }

    func localized(_ lang: ResolvedLanguage) -> String {
        switch (self, lang) {
        case (.system, .zh): return "系统"
        case (.rounded, .zh): return "圆体"
        case (.monospaced, .zh): return "等宽"
        case (.system, .en): return "System"
        case (.rounded, .en): return "Rounded"
        case (.monospaced, .en): return "Mono"
        }
    }

    var swiftUIDesign: Font.Design {
        switch self {
        case .system: return .default
        case .rounded: return .rounded
        case .monospaced: return .monospaced
        }
    }

    var nsDescriptorDesign: NSFontDescriptor.SystemDesign {
        switch self {
        case .system: return .default
        case .rounded: return .rounded
        case .monospaced: return .monospaced
        }
    }
}

enum MenuBarFontWeight: String, CaseIterable, Identifiable, Sendable {
    case regular = "regular"
    case medium = "medium"
    case semibold = "semibold"
    case bold = "bold"

    var id: String { rawValue }

    func localized(_ lang: ResolvedLanguage) -> String {
        switch (self, lang) {
        case (.regular, .zh): return "常规"
        case (.medium, .zh): return "中等"
        case (.semibold, .zh): return "半粗"
        case (.bold, .zh): return "粗体"
        case (.regular, .en): return "Reg"
        case (.medium, .en): return "Med"
        case (.semibold, .en): return "Semi"
        case (.bold, .en): return "Bold"
        }
    }

    var nsWeight: NSFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    var swiftUIWeight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

enum MenuBarAppearanceDefaults {
    static let fontDesign: MenuBarFontDesign = .system
    static let numberFontSize: Double = 9.3
    static let numberFontWeight: MenuBarFontWeight = .medium
    static let labelFontSize: Double = 7.4
    static let labelFontWeight: MenuBarFontWeight = .semibold
    static let labelOpacity: Double = 0.82
    static let unitFontSize: Double = 7.5
    static let unitFontWeight: MenuBarFontWeight = .regular
    static let columnSpacing: Double = 9.0

    static let numberColorHex = "#FFFFFF"
    static let labelColorHex = "#D6E4FF"
    static let uploadColorHex = "#61E6FF"
    static let downloadColorHex = "#57F094"
    static let warningColorHex = "#FFD147"
    static let criticalColorHex = "#FF7070"
}

enum MenuBarVisualPreset: String, CaseIterable, Identifiable, Sendable {
    case native = "native"
    case highContrast = "highContrast"
    case cyberNeon = "cyberNeon"
    case warmRounded = "warmRounded"

    var id: String { rawValue }

    func localized(_ lang: ResolvedLanguage) -> String {
        switch (self, lang) {
        case (.native, .zh): return "原厂纯净"
        case (.highContrast, .zh): return "高对比锐利"
        case (.cyberNeon, .zh): return "霓虹等宽"
        case (.warmRounded, .zh): return "圆润暖光"
        case (.native, .en): return "Native"
        case (.highContrast, .en): return "Crisp"
        case (.cyberNeon, .en): return "Neon"
        case (.warmRounded, .en): return "Warm"
        }
    }

    var accentSwatchHex: String {
        switch self {
        case .native: return "#FFFFFF"
        case .highContrast: return "#E2F1FF"
        case .cyberNeon: return "#61E6FF"
        case .warmRounded: return "#FFD147"
        }
    }
}

enum MenuBarFontFactory {
    static func nsFont(
        size: CGFloat,
        weight: MenuBarFontWeight,
        design: MenuBarFontDesign,
        monospacedDigits: Bool
    ) -> NSFont {
        let clamped = min(max(size, 6.0), 14.0)
        switch design {
        case .system:
            return monospacedDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: clamped, weight: weight.nsWeight)
                : NSFont.systemFont(ofSize: clamped, weight: weight.nsWeight)
        case .monospaced:
            return NSFont.monospacedSystemFont(ofSize: clamped, weight: weight.nsWeight)
        case .rounded:
            let base = monospacedDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: clamped, weight: weight.nsWeight)
                : NSFont.systemFont(ofSize: clamped, weight: weight.nsWeight)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let rounded = NSFont(descriptor: desc, size: clamped) {
                return rounded
            }
            return base
        }
    }
}

enum MenuBarColorHex {
    static func parseRGB(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    static func nsColor(from hex: String, fallback: NSColor = .white) -> NSColor {
        guard let rgb = parseRGB(hex) else { return fallback }
        return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
    }

    static func swiftUIColor(from hex: String, fallback: Color = .white) -> Color {
        guard let rgb = parseRGB(hex) else { return fallback }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    static func hexString(from color: Color, fallback: String = "#FFFFFF") -> String {
        let ns = NSColor(color)
        guard let srgb = ns.usingColorSpace(.sRGB) else { return fallback }
        let r = Int((min(max(srgb.redComponent, 0), 1) * 255.0).rounded())
        let g = Int((min(max(srgb.greenComponent, 0), 1) * 255.0).rounded())
        let b = Int((min(max(srgb.blueComponent, 0), 1) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
