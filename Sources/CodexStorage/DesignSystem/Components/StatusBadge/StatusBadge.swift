import SwiftUI

/// Compact capsule status badge for informational labels such as `Archived`, `Size only`,
/// or `Last scan`.
struct StatusBadge: View {
    enum Tone {
        case neutral
        case accent
        case subtle
    }

    let text: String
    var tone: Tone = .neutral

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(StorageTheme.Typography.badge)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(backgroundColor, in: Capsule(style: .continuous))
            .fixedSize()
    }

    private var foregroundColor: Color {
        switch tone {
        case .neutral: return .secondary
        case .accent: return .accentColor
        case .subtle: return .secondary.opacity(0.85)
        }
    }

    private var backgroundColor: Color {
        switch tone {
        case .neutral:
            return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055)
        case .accent:
            return Color.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.12)
        case .subtle:
            return colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
        }
    }
}
