import SwiftUI
import StorageCore

/// Selects SwiftUI's `State` property wrapper directly so Command Line Tools builds
/// succeed without requiring the Xcode-only `SwiftUIMacros` plugin.
typealias ViewState<Value> = SwiftUI.State<Value>

/// Central design tokens for Codex Storage, aligned with Apple Human Interface Guidelines
/// for macOS 27 Liquid Glass while preserving native fidelity on macOS 14 through macOS 25.
enum StorageTheme {
    enum Panel {
        static let width: CGFloat = 536
        /// Vertical room kept free between the popover and the screen edges.
        static let screenMargin: CGFloat = 80
        static let horizontalPadding: CGFloat = 16
        static let verticalPadding: CGFloat = 14
        static let sectionSpacing: CGFloat = 12
        static let headerHeight: CGFloat = 56
        static let footerHeight: CGFloat = 34
    }

    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 14
        static let row: CGFloat = 8
        static let iconBadge: CGFloat = 6.5
        static let pill: CGFloat = 999
        static let bar: CGFloat = 4
    }

    enum Row {
        static let topLevelHeight: CGFloat = 34
        static let nestedHeight: CGFloat = 28
        static let indentation: CGFloat = 18
        static let spacing: CGFloat = 2
        static let actionColumnWidth: CGFloat = 82
    }

    enum Typography {
        static let heroMetric = Font.system(.title, design: .rounded, weight: .bold)
        static let panelTitle = Font.headline
        static let panelSubtitle = Font.caption
        static let sectionHeader = Font.caption2.weight(.semibold)
        static let topRowTitle = Font.callout.weight(.medium)
        static let nestedRowTitle = Font.callout
        static let metric = Font.callout.weight(.medium)
        static let nestedMetric = Font.caption
        static let action = Font.caption.weight(.medium)
        static let badge = Font.caption2.weight(.medium)
        static let footer = Font.caption2
    }

    enum Surface {
        static func cardFill(_ scheme: ColorScheme, reduceTransparency: Bool = false) -> Color {
            if reduceTransparency {
                return scheme == .dark ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .windowBackgroundColor)
            }
            return scheme == .dark
                ? Color.white.opacity(0.055)
                : Color.black.opacity(0.032)
        }

        static func cardBorder(_ scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> Color {
            let boosted = contrast == .increased
            if scheme == .dark {
                return Color.white.opacity(boosted ? 0.28 : 0.11)
            }
            return Color.black.opacity(boosted ? 0.24 : 0.075)
        }

        static func rowHover(_ scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color.white.opacity(0.075)
                : Color.black.opacity(0.048)
        }

        static func divider(_ scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> Color {
            let boosted = contrast == .increased
            if scheme == .dark {
                return Color.white.opacity(boosted ? 0.22 : 0.08)
            }
            return Color.black.opacity(boosted ? 0.18 : 0.065)
        }

        static func barTrack(_ scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color.white.opacity(0.09)
                : Color.black.opacity(0.07)
        }
    }

    enum Motion {
        static func standard(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0.02)
        }

        static func subtle(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .easeOut(duration: 0.16)
        }
    }
}

/// Maps each top-level Codex storage category to a consistent SF Symbol and system color
/// so the overview capacity bar and category list share one visual language.
struct CategoryVisual: Sendable {
    let symbol: String
    let color: Color
    let shortLabel: String

    static func resolve(for row: DiskRow, layout: StorageCore.Layout) -> CategoryVisual {
        let path = URL(fileURLWithPath: row.path).standardizedFileURL.path
        if let projects = layout.projects, path == projects.standardizedFileURL.path {
            return CategoryVisual(symbol: "folder.fill", color: .blue, shortLabel: "Projects")
        }
        switch path {
        case layout.chatRoot.standardizedFileURL.path:
            return CategoryVisual(symbol: "bubble.left.and.bubble.right.fill", color: .indigo, shortLabel: "Chats")
        case layout.worktreeRoot.standardizedFileURL.path:
            return CategoryVisual(symbol: "arrow.triangle.branch", color: .purple, shortLabel: "Worktrees")
        case layout.activeSessions.standardizedFileURL.path:
            return CategoryVisual(symbol: "bolt.horizontal.circle.fill", color: .teal, shortLabel: "Active")
        case layout.archivedSessions.standardizedFileURL.path:
            return CategoryVisual(symbol: "archivebox.fill", color: .orange, shortLabel: "Archived")
        case layout.codexHome.standardizedFileURL.path:
            return CategoryVisual(symbol: "sparkles", color: .yellow, shortLabel: "Caches")
        case layout.support.standardizedFileURL.path:
            return CategoryVisual(symbol: "internaldrive.fill", color: .gray, shortLabel: "App Data")
        case layout.systemCacheBundle.standardizedFileURL.path:
            return CategoryVisual(symbol: "shippingbox.fill", color: .cyan, shortLabel: "System")
        default:
            if row.role == .cache {
                return CategoryVisual(symbol: "sparkles", color: .yellow, shortLabel: row.title)
            }
            if row.role == .sizeOnly {
                return CategoryVisual(symbol: "internaldrive.fill", color: .gray, shortLabel: row.title)
            }
            return CategoryVisual(symbol: "folder.fill", color: .accentColor, shortLabel: row.title)
        }
    }
}

/// Applies a translucent grouped card surface with continuous corners and a hairline stroke
/// that adapts to Increase Contrast and Reduce Transparency accessibility settings.
struct GroupedCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var cornerRadius: CGFloat = StorageTheme.Radius.card

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(StorageTheme.Surface.cardFill(colorScheme, reduceTransparency: reduceTransparency))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        StorageTheme.Surface.cardBorder(colorScheme, contrast: colorSchemeContrast),
                        lineWidth: colorSchemeContrast == .increased ? 1 : 0.75
                    )
            )
    }
}

extension View {
    func groupedCard(cornerRadius: CGFloat = StorageTheme.Radius.card) -> some View {
        modifier(GroupedCardModifier(cornerRadius: cornerRadius))
    }
}
