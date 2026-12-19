import SwiftUI
import StorageCore

/// Proportional segmented capacity bar modeled after macOS System Settings › Storage.
struct StorageBar: View {
    struct Segment: Identifiable {
        let id: String
        let title: String
        let shortLabel: String
        let bytes: Int64
        let color: Color
    }

    let segments: [Segment]
    let totalBytes: Int64
    let isScanning: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visibleSegments: [Segment] {
        segments.filter { $0.bytes > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StorageTheme.Spacing.sm) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 0)
                let gap: CGFloat = 2
                let active = visibleSegments
                let totalGap = CGFloat(max(active.count - 1, 0)) * gap
                let usableWidth = max(width - totalGap, 0)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(StorageTheme.Surface.barTrack(colorScheme))

                    if !active.isEmpty, totalBytes > 0, usableWidth > 0 {
                        let widths = segmentWidths(for: active, usableWidth: usableWidth)
                        HStack(spacing: gap) {
                            ForEach(Array(active.enumerated()), id: \.element.id) { index, segment in
                                Rectangle()
                                    .fill(segment.color.gradient)
                                    .frame(width: widths[index])
                                    .help("\(segment.title) · \(bytes(segment.bytes)) (\(percentageText(for: segment.bytes)))")
                            }
                        }
                        .frame(width: width, alignment: .leading)
                        .animation(StorageTheme.Motion.standard(reduceMotion: reduceMotion), value: totalBytes)
                    }
                }
                .frame(width: width, alignment: .leading)
                .clipShape(Capsule(style: .continuous))
            }
            .frame(height: 9)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)

            if !visibleSegments.isEmpty {
                legendRow
            }
        }
    }

    private var legendRow: some View {
        let topLegend = Array(visibleSegments.prefix(5))
        return HStack(spacing: StorageTheme.Spacing.md) {
            ForEach(topLegend) { segment in
                HStack(spacing: 5) {
                    Circle()
                        .fill(segment.color)
                        .frame(width: 6.5, height: 6.5)
                    Text(segment.shortLabel)
                        .font(StorageTheme.Typography.footer)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .help("\(segment.title) · \(bytes(segment.bytes))")
            }
            Spacer(minLength: 0)
        }
    }

    /// Sizes segments against the track so tiny categories keep a visible minimum width while the
    /// combined width never exceeds it; the minimum is borrowed proportionally from larger segments.
    private func segmentWidths(for active: [Segment], usableWidth: CGFloat) -> [CGFloat] {
        let segmentTotal = active.reduce(Int64(0)) { $0 + $1.bytes }
        let denominator = CGFloat(max(totalBytes, segmentTotal))
        guard denominator > 0 else { return active.map { _ in 0 } }
        let minimum = min(4, usableWidth / CGFloat(active.count))
        let raw = active.map { usableWidth * CGFloat($0.bytes) / denominator }
        let reserved = CGFloat(raw.filter { $0 < minimum }.count) * minimum
        let largeRaw = raw.filter { $0 >= minimum }.reduce(CGFloat(0), +)
        let available = max(usableWidth - reserved, 0)
        let scale = largeRaw > available && largeRaw > 0 ? available / largeRaw : 1
        return raw.map { $0 < minimum ? minimum : $0 * scale }
    }

    private func percentageText(for value: Int64) -> String {
        guard totalBytes > 0 else { return "0%" }
        let pct = (Double(value) / Double(totalBytes)) * 100
        if pct < 1 { return "<1%" }
        return String(format: "%.0f%%", pct)
    }

    private var accessibilitySummary: String {
        if isScanning {
            return "Storage distribution updating while scanning."
        }
        guard !visibleSegments.isEmpty else { return "No allocated Codex storage detected." }
        let parts = visibleSegments.prefix(4).map { "\($0.title) \(bytes($0.bytes))" }
        return "Storage breakdown: " + parts.joined(separator: ", ")
    }
}
