import SwiftUI
import StorageCore

/// Hero storage summary card displaying the total allocated footprint, scan state,
/// informational tooltip, and proportional category capacity bar.
struct StorageOverviewCard: View {
    let result: ScanResult
    let layout: StorageCore.Layout
    let hasCleanupChanges: Bool
    let helpText: String
    let onRescan: () -> Void

    private var segments: [StorageBar.Segment] {
        result.rows.map { row in
            let visual = CategoryVisual.resolve(for: row, layout: layout)
            return StorageBar.Segment(
                id: row.id,
                title: row.title,
                shortLabel: visual.shortLabel,
                bytes: row.measurement.allocated,
                color: visual.color
            )
        }
    }

    private var subtitleText: String {
        if result.scanning {
            return "Allocated so far · measuring…"
        }
        if result.cancelled {
            return "Partial measurement · scan cancelled"
        }
        if hasCleanupChanges {
            return "Allocated · updated after cleanup"
        }
        return "Total allocated across Codex"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StorageTheme.Spacing.md) {
            HStack(alignment: .top, spacing: StorageTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(bytes(result.totalAllocated))
                            .font(StorageTheme.Typography.heroMetric)
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText())
                        Image(systemName: "info.circle")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .help(helpText)
                            .accessibilityLabel("Storage measurement details")
                            .accessibilityHint(helpText)
                    }
                    Text(subtitleText)
                        .font(StorageTheme.Typography.panelSubtitle)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: StorageTheme.Spacing.sm)

                statusAccessory
            }

            StorageBar(
                segments: segments,
                totalBytes: result.totalAllocated,
                isScanning: result.scanning
            )
        }
        .padding(StorageTheme.Spacing.lg - 2)
        .groupedCard()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var statusAccessory: some View {
        if result.scanning {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Scanning")
                    .font(StorageTheme.Typography.badge)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: Capsule(style: .continuous))
        } else if result.cancelled {
            Button(action: onRescan) {
                Label("Rescan", systemImage: "arrow.clockwise")
                    .font(StorageTheme.Typography.action)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        } else if hasCleanupChanges {
            StatusBadge(text: "Last scan", tone: .accent)
                .help("Measurements reflect the last scan minus removed items. Run Scan to refresh.")
        } else {
            Text("Logical \(bytes(result.totalLogical))")
                .font(StorageTheme.Typography.footer)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .help(helpText)
        }
    }
}
