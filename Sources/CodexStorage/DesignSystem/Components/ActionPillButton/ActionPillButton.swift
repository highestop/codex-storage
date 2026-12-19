import SwiftUI

/// System-styled compact action button used for `Remove` and `Remove All` actions.
/// Inline list actions live in the content layer, so they use the standard bordered push button
/// (not Liquid Glass, which Apple reserves for the floating navigation/control layer) with a
/// semantic label tint, reserving prominent red fills for the final confirmation popover.
struct ActionPillButton: View {
    enum Tone {
        case destructive
        case neutral
    }

    let title: String
    let tone: Tone
    let isRunning: Bool
    let tooltip: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Group {
                if isRunning {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel(title + " in progress")
                } else {
                    Text(title)
                        .font(StorageTheme.Typography.action)
                        .foregroundStyle(labelColor)
                        .opacity(isEnabled ? 1 : 0.45)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(minWidth: 34, minHeight: 14)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(width: StorageTheme.Row.actionColumnWidth, alignment: .trailing)
        .help(tooltip)
    }

    private var labelColor: Color {
        switch tone {
        case .destructive: return .red
        case .neutral: return .primary
        }
    }
}
