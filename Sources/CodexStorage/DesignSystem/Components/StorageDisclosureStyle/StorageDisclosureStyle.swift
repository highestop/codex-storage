import SwiftUI

/// Consistent disclosure group layout with animated chevron rotation, subtle hover feedback,
/// and a quiet vertical guide line for expanded child trees.
struct StorageDisclosureStyle: DisclosureGroupStyle {
    let title: String
    let isTopLevel: Bool

    func makeBody(configuration: Configuration) -> some View {
        DisclosureRowBody(configuration: configuration, title: title, isTopLevel: isTopLevel)
    }
}

private struct DisclosureRowBody: View {
    let configuration: DisclosureGroupStyleConfiguration
    let title: String
    let isTopLevel: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered = false

    private var rowHeight: CGFloat {
        isTopLevel ? StorageTheme.Row.topLevelHeight : StorageTheme.Row.nestedHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StorageTheme.Row.spacing) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(StorageTheme.Motion.standard(reduceMotion: reduceMotion)) {
                        configuration.isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isHovered ? .primary : .secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .animation(StorageTheme.Motion.subtle(reduceMotion: reduceMotion), value: configuration.isExpanded)
                        .frame(width: 14, height: rowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel((configuration.isExpanded ? "Collapse " : "Expand ") + title)

                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: rowHeight)
            .padding(.horizontal, StorageTheme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: StorageTheme.Radius.row, style: .continuous)
                    .fill(isHovered ? StorageTheme.Surface.rowHover(colorScheme) : Color.clear)
            )
            .onHover { isHovered = $0 }

            if configuration.isExpanded {
                HStack(alignment: .top, spacing: 0) {
                    Rectangle()
                        .fill(StorageTheme.Surface.divider(colorScheme))
                        .frame(width: 1)
                        .padding(.leading, 12)
                        .padding(.vertical, 3)

                    VStack(alignment: .leading, spacing: StorageTheme.Row.spacing) {
                        configuration.content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, StorageTheme.Spacing.xs)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}
