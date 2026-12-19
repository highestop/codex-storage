import SwiftUI

// Select the property wrapper when the command-line SDK lacks SwiftUIMacros.
private typealias PopoverState = SwiftUI.State<Bool>

/// Wraps `ActionPillButton` with an anchored confirmation popover before moving items to Trash.
struct RemoveConfirmationButton: View {
    let title: String
    let sizeLabel: String?
    let scope: String
    let tooltip: String
    let isRemoving: Bool
    let action: () -> Void

    @PopoverState private var isConfirming = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ActionPillButton(
            title: title,
            tone: .destructive,
            isRunning: isRemoving,
            tooltip: tooltip
        ) {
            isConfirming = true
        }
        .popover(isPresented: $isConfirming, attachmentAnchor: .rect(.bounds), arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: StorageTheme.Spacing.md) {
                HStack(spacing: StorageTheme.Spacing.sm) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.red.opacity(0.14))
                        Image(systemName: "trash.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Move to Trash?")
                            .font(.headline)
                        if let sizeLabel {
                            Text("Measured size: \(sizeLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }

                Text(scope)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: StorageTheme.Spacing.sm) {
                    Spacer()
                    Button("Cancel") { isConfirming = false }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(.bordered)
                    Button(title, role: .destructive) {
                        isConfirming = false
                        action()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help(tooltip)
                }
                .controlSize(.regular)
            }
            .padding(StorageTheme.Spacing.lg)
            .frame(width: 296)
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { isConfirming = false }
        }
        .onDisappear { isConfirming = false }
    }
}
