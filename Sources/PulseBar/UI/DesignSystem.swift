import SwiftUI

enum PulsePalette {
    // Luminous Nano Banana 3 Liquid Glass Telemetry Palette
    static let download = Color(red: 0.20, green: 0.88, blue: 0.62)      // Crisp Emerald
    static let upload = Color(red: 0.22, green: 0.82, blue: 0.98)        // Electric Cyan
    static let cpuCyan = Color(red: 0.25, green: 0.88, blue: 0.98)       // Bright Cyan
    static let cpuBlue = Color(red: 0.30, green: 0.56, blue: 0.99)       // Sapphire Blue
    static let memApp = Color(red: 0.28, green: 0.60, blue: 0.99)        // Sapphire
    static let memWired = Color(red: 0.98, green: 0.65, blue: 0.20)      // Warm Amber
    static let memCompressed = Color(red: 0.64, green: 0.44, blue: 0.98) // Luminous Violet
    static let diskStart = Color(red: 0.54, green: 0.42, blue: 0.98)     // Indigo-Violet
    static let diskEnd = Color(red: 0.68, green: 0.48, blue: 1.00)       // Bright Violet
    static let warning = Color(red: 0.98, green: 0.64, blue: 0.22)
    static let critical = Color(red: 0.98, green: 0.34, blue: 0.38)
    static let cool = Color(red: 0.22, green: 0.86, blue: 0.64)
    static let warm = Color(red: 0.98, green: 0.78, blue: 0.26)

    static let thermalSpectrumColors: [Color] = [
        Color(red: 0.22, green: 0.82, blue: 0.98),
        Color(red: 0.22, green: 0.86, blue: 0.62),
        Color(red: 0.98, green: 0.78, blue: 0.24),
        Color(red: 0.98, green: 0.52, blue: 0.22),
        Color(red: 0.96, green: 0.32, blue: 0.36)
    ]

    static func cpuColor(_ usage: Double) -> Color {
        if usage >= 85 { return critical }
        if usage >= 65 { return warning }
        return cpuCyan
    }

    static func cpuArcColors(_ usage: Double) -> [Color] {
        if usage >= 85 { return [warning, critical] }
        if usage >= 65 { return [warm, warning] }
        return [cpuCyan, Color(red: 0.24, green: 0.72, blue: 0.99), cpuBlue]
    }

    static func thermalColor(_ celsius: Double?) -> Color {
        guard let c = celsius else { return .secondary }
        if c >= 85 { return critical }
        if c >= 72 { return warning }
        if c >= 58 { return warm }
        return cool
    }

    static func pressureColor(_ level: MemoryPressureLevel) -> Color {
        switch level {
        case .normal: return cool
        case .warning: return warning
        case .critical: return critical
        }
    }

    static func diskColor(_ percent: Double) -> Color {
        if percent >= 92 { return critical }
        if percent >= 85 { return warning }
        return diskEnd
    }
}

/// Sculpted Liquid Glass Bento card matching Nano Banana 3 depth & hairline specular rims.
struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = 12
    var cornerRadius: CGFloat = 14
    var accentTint: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color(red: 0.14, green: 0.16, blue: 0.21).opacity(0.56)
                            : Color.white.opacity(0.68)
                    )
                if let accentTint {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    accentTint.opacity(colorScheme == .dark ? 0.065 : 0.045),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.16), Color.white.opacity(0.055)]
                            : [Color.white.opacity(0.92), Color.black.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.05),
            radius: 7,
            x: 0,
            y: 3
        )
    }
}

/// Inner recessed glass tile used inside Bento cards (e.g., Download/Upload, Thermal Core).
struct RecessedGlassWell<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 11
    var tint: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.042)
                                : Color.black.opacity(0.032)
                        )
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [
                                        tint.opacity(colorScheme == .dark ? 0.18 : 0.10),
                                        tint.opacity(colorScheme == .dark ? 0.04 : 0.02)
                                    ],
                                    center: .bottom,
                                    startRadius: 4,
                                    endRadius: 90
                                )
                            )
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        tint.map { $0.opacity(colorScheme == .dark ? 0.28 : 0.22) }
                            ?? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.075)),
                        lineWidth: 0.75
                    )
            }
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var showDot: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if showDot {
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
            }
            Text(text)
                .font(.system(size: 9.5, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.32), lineWidth: 0.7)
        )
    }
}

struct FrostedMetaBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 2.5)
            .background(
                colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08),
                        lineWidth: 0.65
                    )
            )
    }
}

struct HoverIconButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle()
                    .fill(
                        configuration.isPressed
                            ? Color.primary.opacity(0.15)
                            : (isHovering
                                ? Color.primary.opacity(0.10)
                                : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)))
                    )
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(isHovering ? 0.22 : 0.12) : Color.black.opacity(0.09),
                        lineWidth: 0.75
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

struct SubtlePillButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Capsule()
                    .fill(
                        configuration.isPressed
                            ? Color.primary.opacity(0.14)
                            : (isHovering
                                ? Color.primary.opacity(0.095)
                                : (colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.04)))
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(isHovering ? 0.22 : 0.12)
                            : Color.black.opacity(isHovering ? 0.14 : 0.08),
                        lineWidth: 0.7
                    )
            )
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

extension View {
    /// Cross-version onChange compatible with macOS 13 (Ventura) through macOS 26 without deprecation warnings.
    @ViewBuilder
    func onValueChange<V: Equatable>(of value: V, perform action: @escaping () -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onChange(of: value) { _, _ in
                action()
            }
        } else {
            self.onChange(of: value) { _ in
                action()
            }
        }
    }
}
