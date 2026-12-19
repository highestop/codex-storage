import SwiftUI

/// Circular toolbar action control styled with native Liquid Glass on macOS 26+
/// and a clean bordered circular surface on macOS 14–25.
struct GlassIconButton: View {
    let title: String
    let symbol: String
    var shortcut: KeyEquivalent? = nil
    var tint: Color? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var isHovered = false

    private var helpText: String {
        guard let shortcut else { return title }
        return "\(title) (⌘\(String(shortcut.character).uppercased()))"
    }

    var body: some View {
        Group {
            if let shortcut {
                baseButton.keyboardShortcut(shortcut, modifiers: .command)
            } else {
                baseButton
            }
        }
        .help(helpText)
        .accessibilityLabel(title)
        .accessibilityHint(helpText)
    }

    private var baseButton: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(GlassCircleSurface(isHovered: isHovered, colorScheme: colorScheme))
        .onHover { isHovered = $0 }
        .opacity(isEnabled ? 1 : 0.45)
    }

    private var foregroundColor: Color {
        if let tint { return tint }
        return isHovered ? .primary : .primary.opacity(0.84)
    }
}

private struct GlassCircleSurface: ViewModifier {
    let isHovered: Bool
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(
                    Circle()
                        .fill(
                            isHovered
                                ? StorageTheme.Surface.rowHover(colorScheme)
                                : StorageTheme.Surface.cardFill(colorScheme)
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(StorageTheme.Surface.cardBorder(colorScheme), lineWidth: 0.75)
                )
        }
    }
}

/// Groups adjacent `GlassIconButton` controls into a shared Liquid Glass container on macOS 26+.
struct GlassToolbarCluster<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    init(spacing: CGFloat = StorageTheme.Spacing.xs, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                HStack(spacing: spacing) {
                    content
                }
            }
        } else {
            HStack(spacing: spacing) {
                content
            }
        }
    }
}
