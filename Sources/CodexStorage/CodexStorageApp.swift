import SwiftUI
import AppKit
import StorageCore

@main
struct CodexStorageApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private let model = StorageModel()
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = AppBrand.symbolImage(size: 18)
        status.button?.toolTip = AppBrand.name
        status.button?.setAccessibilityLabel(AppBrand.name)
        status.button?.target = self
        status.button?.action = #selector(toggle)

        popover.delegate = self
        popover.behavior = .transient
        updatePanelHeightLimit()

        let controller = NSHostingController(rootView: StoragePanel(model: model) { [weak self] size in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let clampedHeight = min(ceil(size.height), self.model.maximumPanelHeight)
                let target = NSSize(width: StorageTheme.Panel.width, height: max(180, clampedHeight))
                let current = self.popover.contentSize
                guard abs(current.width - target.width) >= 0.5 || abs(current.height - target.height) >= 1 else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    self.popover.contentSize = target
                }
            }
        })
        popover.contentViewController = controller
        popover.contentSize = controller.sizeThatFits(
            in: NSSize(width: StorageTheme.Panel.width, height: .greatestFiniteMagnitude)
        )
    }

    @objc private func toggle() {
        guard let button = status.button else { return }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if popover.isShown {
            popover.performClose(nil)
        } else {
            updatePanelHeightLimit()
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            paintPopoverBackground()
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if popover.isShown { updatePanelHeightLimit() }
    }

    private func updatePanelHeightLimit() {
        guard let screen = status?.button?.window?.screen ?? NSScreen.main else { return }
        // Let the collapsed panel show in full; only expanded lists taller than the screen scroll.
        let limit = max(320, screen.visibleFrame.height - StorageTheme.Panel.screenMargin)
        if model.maximumPanelHeight != limit { model.maximumPanelHeight = limit }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.isCleaning ? .terminateCancel : .terminateNow
    }

    func popoverDidShow(_ notification: Notification) {
        guard globalClickMonitor == nil, localClickMonitor == nil else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.popover.performClose(nil)
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            guard let self, self.popover.isShown else { return event }
            // The status item handles its own toggle; confirmation windows belong to the panel.
            if event.window !== self.status.button?.window, !self.belongsToPanel(event.window) {
                self.popover.performClose(nil)
            }
            return event
        }
    }

    /// Fills the whole popover frame, arrow included, with the current appearance's opaque window
    /// background. The default popover material is composited by the window server, so window
    /// screenshots captured it as a dim translucent backdrop.
    private func paintPopoverBackground() {
        guard let frameView = popover.contentViewController?.view.window?.contentView?.superview,
              !frameView.subviews.contains(where: { $0 is PopoverBackgroundView }) else { return }
        let background = PopoverBackgroundView(frame: frameView.bounds)
        background.autoresizingMask = [.width, .height]
        frameView.addSubview(background, positioned: .below, relativeTo: nil)
    }

    private func belongsToPanel(_ candidate: NSWindow?) -> Bool {
        guard let panel = popover.contentViewController?.view.window else { return false }
        var window = candidate
        while let current = window {
            if current === panel { return true }
            window = current.parent ?? current.sheetParent
        }
        return false
    }

    func popoverDidClose(_ notification: Notification) {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        globalClickMonitor = nil
        localClickMonitor = nil
    }

    func applicationDidResignActive(_ notification: Notification) {
        popover.performClose(nil)
    }
}

@MainActor
final class StorageModel: ObservableObject {
    @Published var result: ScanResult?
    @Published var busy = false
    @Published var isScanning = false
    @Published var cleanupPath: String?
    @Published var cleanupIssue: String?
    @Published var hasCleanupChanges = false
    @Published var maximumPanelHeight: CGFloat = .greatestFiniteMagnitude

    private var cancellation = Cancellation()
    private let preferences = UserDefaults.standard
    let engine: StorageEngine

    var layout: StorageCore.Layout { engine.layout }
    var isCleaning: Bool { cleanupPath != nil }

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        let layout = StorageCore.Layout(
            home: home,
            codexHome: StorageCore.Layout.optionalPath(env["CODEX_HOME"], home: home),
            worktreeRoot: StorageCore.Layout.optionalPath(env["CODEX_STORAGE_WORKTREE_ROOT"], home: home),
            projectsRoot: StorageCore.Layout.optionalPath(env["CODEX_STORAGE_PROJECTS_ROOT"], home: home)
        )
        engine = StorageEngine(layout: layout, backend: LocalBackend(layout: layout))
    }

    func scanIfNeeded() {
        guard !preferences.bool(forKey: "hasStartedScan") else { return }
        scan()
    }

    func scan() {
        guard !busy else { return }
        preferences.set(true, forKey: "hasStartedScan")
        busy = true
        isScanning = true
        hasCleanupChanges = false
        cleanupIssue = nil
        cancellation = Cancellation()
        let token = cancellation
        result = nil
        Task { [self] in
            let final = await scanWithUpdates(token)
            result = final
            busy = false
            isScanning = false
        }
    }

    private func scanWithUpdates(_ token: Cancellation) async -> ScanResult {
        let worker = engine
        let (events, continuation) = AsyncStream<ScanResult>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let task = Task.detached {
            let final = worker.scan(cancellation: token) { event in continuation.yield(event) }
            continuation.finish()
            return final
        }
        for await event in events {
            result = event
            if event.scanning { try? await Task.sleep(for: .milliseconds(40)) }
        }
        return await task.value
    }

    func cancel() { cancellation.cancel() }

    func remove(row: DiskRow) {
        guard !busy, let plan = result?.cleanupPlan(for: row), plan.kind == .remove else { return }
        executeCleanup(plan, rowPath: row.path)
    }

    private func executeCleanup(_ plan: CleanupPlan, rowPath: String) {
        guard !busy, plan.actionable else { return }
        busy = true
        isScanning = false
        cleanupPath = rowPath
        cleanupIssue = nil
        let worker = engine
        Task { [self] in
            let values = await Task.detached { worker.execute(plan) }.value
            if var updated = result {
                updated.applyCleanup(plan, outcomes: values)
                result = updated
            }
            hasCleanupChanges = true
            cleanupPath = nil
            busy = false
            let failures = values.filter { $0.status != "Success" }
            if !failures.isEmpty {
                cleanupIssue = failures.map { $0.target + "\n" + $0.detail }.joined(separator: "\n\n")
            }
        }
    }

}

/// Opaque backdrop drawn with the effective appearance so Light and Dark both resolve correctly.
final class PopoverBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

struct StoragePanel: View {
    @ObservedObject var model: StorageModel
    let resize: (CGSize) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var headerHeight: CGFloat = StorageTheme.Panel.headerHeight
    @ViewState private var footerHeight: CGFloat = StorageTheme.Panel.footerHeight
    @ViewState private var contentHeight: CGFloat = 220

    var body: some View {
        VStack(spacing: 0) {
            header
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headerHeight = $0 }

            ScrollView {
                VStack(alignment: .leading, spacing: StorageTheme.Panel.sectionSpacing) {
                    if let result = model.result {
                        scannedContent(result)
                    } else if model.isScanning {
                        preparingState
                    } else {
                        emptyState
                    }
                }
                .padding(.horizontal, StorageTheme.Panel.horizontalPadding)
                .padding(.vertical, StorageTheme.Panel.verticalPadding)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .frame(height: min(contentHeight, max(120, model.maximumPanelHeight - headerHeight - footerHeight)))
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(model.isCleaning)

            footer
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footerHeight = $0 }
        }
        .frame(width: StorageTheme.Panel.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: resize)
        .environment(\.locale, Locale(identifier: "en_US"))
        .onAppear(perform: model.scanIfNeeded)
        .disabled(model.isCleaning)
        .allowsHitTesting(!model.isCleaning)
        .alert(
            "Cleanup Incomplete",
            isPresented: Binding(
                get: { model.cleanupIssue != nil },
                set: { if !$0 { model.cleanupIssue = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.cleanupIssue = nil }
        } message: {
            Text(model.cleanupIssue ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: StorageTheme.Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.accentColor.gradient)
                    Image(nsImage: AppBrand.symbolImage(size: 18))
                        .renderingMode(.template)
                        .foregroundStyle(Color.white)
                }
                .frame(width: 32, height: 32)
                .shadow(color: Color.accentColor.opacity(0.25), radius: 3, y: 1)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(AppBrand.name)
                        .font(StorageTheme.Typography.panelTitle)
                        .foregroundStyle(.primary)
                    Text("Audit storage and move items to Trash.")
                        .font(StorageTheme.Typography.panelSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: StorageTheme.Spacing.sm)

                GlassToolbarCluster(spacing: StorageTheme.Spacing.xs) {
                    if model.isScanning {
                        GlassIconButton(
                            title: "Cancel storage scan",
                            symbol: "xmark",
                            tint: .secondary,
                            action: model.cancel
                        )
                    } else {
                        GlassIconButton(
                            title: "Scan storage",
                            symbol: "arrow.clockwise",
                            shortcut: "r",
                            action: model.scan
                        )
                    }
                    GlassIconButton(
                        title: "Quit " + AppBrand.name,
                        symbol: "power",
                        shortcut: "q"
                    ) {
                        NSApp.terminate(nil)
                    }
                }
            }
            .padding(.horizontal, StorageTheme.Panel.horizontalPadding)
            .padding(.vertical, 12)

            Rectangle()
                .fill(StorageTheme.Surface.divider(colorScheme))
                .frame(height: 0.75)
        }
    }

    @ViewBuilder
    private func scannedContent(_ result: ScanResult) -> some View {
        StorageOverviewCard(
            result: result,
            layout: model.layout,
            hasCleanupChanges: model.hasCleanupChanges,
            helpText: storageHelp(result),
            onRescan: model.scan
        )

        let manageableRows = result.rows.filter { $0.role == .directory }
        let readOnlyRows = result.rows.filter { $0.role != .directory }

        if !manageableRows.isEmpty {
            categorySection(title: "Workspaces & Sessions", rows: manageableRows, result: result)
        }

        if !readOnlyRows.isEmpty {
            categorySection(title: "Read-Only Storage", rows: readOnlyRows, result: result)
        }
    }

    private func categorySection(title: String, rows: [DiskRow], result: ScanResult) -> some View {
        VStack(alignment: .leading, spacing: StorageTheme.Spacing.xs) {
            Text(title.uppercased())
                .font(StorageTheme.Typography.sectionHeader)
                .tracking(0.55)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: StorageTheme.Row.spacing) {
                ForEach(rows) { row in
                    DiskRowView(
                        row: row,
                        layout: model.layout,
                        result: result,
                        busy: model.busy,
                        cleanupPath: model.cleanupPath,
                        isTopLevel: true
                    ) { target in
                        model.remove(row: target)
                    }
                }
            }
            .padding(.vertical, StorageTheme.Spacing.xxs)
            .padding(.horizontal, StorageTheme.Spacing.xxs)
            .groupedCard()
        }
    }

    private var preparingState: some View {
        VStack(spacing: StorageTheme.Spacing.md) {
            ProgressView()
                .controlSize(.regular)
            VStack(spacing: 4) {
                Text("Preparing Storage Scan…")
                    .font(.headline)
                Text("Measuring Codex workspaces, session records, and caches.")
                    .font(StorageTheme.Typography.panelSubtitle)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .groupedCard()
    }

    private var emptyState: some View {
        VStack(spacing: StorageTheme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.11))
                Image(nsImage: AppBrand.symbolImage(size: 26))
                    .renderingMode(.template)
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 56, height: 56)
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text("Inspect Codex Storage")
                    .font(.headline)
                Text("Review chat workspaces, local projects, worktrees, session records, and caches.\nScanning never deletes data. Cleanup always asks for confirmation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: model.scan) {
                Label("Scan Storage", systemImage: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, StorageTheme.Spacing.xl)
        .padding(.vertical, 36)
        .groupedCard()
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(StorageTheme.Surface.divider(colorScheme))
                .frame(height: 0.75)

            HStack(spacing: StorageTheme.Spacing.sm) {
                Circle()
                    .fill(footerDotColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)

                Text(footerStatusText)
                    .font(StorageTheme.Typography.footer)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: StorageTheme.Spacing.sm)

                Text(model.isScanning ? "Scanning…" : "⌘R Scan · ⌘Q Quit")
                    .font(StorageTheme.Typography.footer)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, StorageTheme.Panel.horizontalPadding)
            .frame(height: StorageTheme.Panel.footerHeight)
        }
    }

    private var footerDotColor: Color {
        if model.isCleaning { return .orange }
        if model.isScanning { return .accentColor }
        if let result = model.result {
            return result.cancelled ? .yellow : .green
        }
        return .secondary.opacity(0.6)
    }

    private var footerStatusText: String {
        if model.isCleaning { return "Cleanup in progress…" }
        if model.isScanning { return "Scanning local Codex directories…" }
        if let result = model.result {
            if result.cancelled { return "Scan cancelled" }
            return "Scanned " + englishTimestamp(result.date)
        }
        return "Ready to scan"
    }

    private func storageHelp(_ result: ScanResult) -> String {
        var notes = [
            "Logical size: " + bytes(result.totalLogical) + ". Totals are deduplicated; parent and child rows locate usage and must not be added again. Missing or inaccessible does not mean zero.",
            "Remove moves the selected folder or rollout file to Trash. Remove All follows the scope shown on its button. Caches and read-only roots are display-only and have no cleanup action."
        ]
        if model.hasCleanupChanges {
            notes.append("Measurements are from the last scan, excluding items moved to Trash. Use Scan to refresh measurements.")
        }
        if result.scanning {
            notes.append("Scan is still running. Totals cover only measured entries; actions remain unavailable until completion.")
        }
        if result.cancelled {
            notes.append("Scan cancelled. Scan again to enable cleanup.")
        }
        if let issue = result.inventory.issue {
            notes.append("Session tag scope: " + issue + ". Directory Remove remains available after scanning.")
        }
        if let snapshot = result.snapshot {
            notes.append(
                "Codex snapshot (all categories, logical): \(bytes(snapshot.total)) · \(englishTimestamp(snapshot.measuredAt)). Scope: "
                    + model.layout.display(snapshot.codexHome)
                    + (snapshot.workspace.map { ", " + model.layout.display($0) } ?? "")
            )
        }
        return notes.joined(separator: "\n\n")
    }
}

private struct DiskRowView: View {
    let row: DiskRow
    let layout: StorageCore.Layout
    let result: ScanResult
    let busy: Bool
    let cleanupPath: String?
    let isTopLevel: Bool
    let remove: (DiskRow) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var isHovered = false
    @ViewState private var isFinderHovered = false

    private var isMuted: Bool {
        !row.measurement.exists || (row.measurement.allocated == 0 && !row.measurement.scanning && row.detail.isEmpty)
    }

    private var rowHeight: CGFloat {
        isTopLevel ? StorageTheme.Row.topLevelHeight : StorageTheme.Row.nestedHeight
    }

    var body: some View {
        let scoped = result.cleanupPlan(for: row)
        if row.role == .sizeOnly || row.detail.isEmpty {
            label(scoped)
                .padding(.leading, 18)
                .padding(.horizontal, StorageTheme.Spacing.xs)
                .frame(height: rowHeight)
                .background(
                    RoundedRectangle(cornerRadius: StorageTheme.Radius.row, style: .continuous)
                        .fill(isHovered ? StorageTheme.Surface.rowHover(colorScheme) : Color.clear)
                )
                .onHover { isHovered = $0 }
        } else {
            DisclosureGroup {
                ForEach(row.measurement.issues, id: \.self) { issue in
                    Text(issue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 18)
                        .padding(.vertical, 2)
                }
                ForEach(row.detail) { child in
                    DiskRowView(
                        row: child,
                        layout: layout,
                        result: result,
                        busy: busy,
                        cleanupPath: cleanupPath,
                        isTopLevel: false,
                        remove: remove
                    )
                }
            } label: {
                label(scoped)
            }
            .disclosureGroupStyle(StorageDisclosureStyle(title: row.title, isTopLevel: isTopLevel))
        }
    }

    private func label(_ scoped: CleanupPlan?) -> some View {
        let tooltip = scoped?.scopeDescription(for: row, in: layout, includePaths: false)
        let showArchived = row.archivedCount > 0 && row.detail.isEmpty && row.measurement.isDirectory
            && scoped?.kind == .remove && !result.rows.contains(where: { $0.id == row.id })

        return HStack(spacing: StorageTheme.Spacing.sm) {
            identity(showArchived: showArchived, tooltip: tooltip)
            trailingColumns(scoped, tooltip: tooltip)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: rowHeight)
    }

    private func identity(showArchived: Bool, tooltip: String?) -> some View {
        let titleHelp = [row.title, row.canOpenInFinder ? nil : row.path, tooltip, retentionHelp]
            .compactMap { $0 }.joined(separator: "\n\n")

        return HStack(spacing: StorageTheme.Spacing.sm) {
            if isTopLevel {
                CategoryIconBadge(
                    visual: CategoryVisual.resolve(for: row, layout: layout),
                    isMuted: isMuted
                )
            }

            Text(row.title)
                .font(isTopLevel ? StorageTheme.Typography.topRowTitle : StorageTheme.Typography.nestedRowTitle)
                .foregroundStyle(isMuted ? Color.secondary.opacity(0.75) : Color.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
                .help(titleHelp)

            if row.canOpenInFinder {
                Button(action: openInFinder) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(isFinderHovered ? Color.primary : Color.secondary.opacity(0.72))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isFinderHovered = $0 }
                .fixedSize()
                .layoutPriority(2)
                .help(row.path)
                .accessibilityLabel((row.measurement.isDirectory ? "Open " : "Reveal ") + row.title + " in Finder")
                .contextMenu {
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(row.path, forType: .string)
                    }
                }
            }

            if showArchived {
                StatusBadge(text: "Archived", tone: .neutral)
                    .layoutPriority(2)
                    .help("At least one archived Codex session has its working directory or rollout record in this folder. " + retentionHelp)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func trailingColumns(_ scoped: CleanupPlan?, tooltip: String?) -> some View {
        HStack(spacing: StorageTheme.Spacing.sm) {
            if row.measurement.scanning {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 16, height: 16)
                    .help("Scanning " + row.title)
                    .accessibilityLabel("Scanning " + row.title)
            } else {
                Text(row.measurement.capacityLabel)
                    .font(isTopLevel ? StorageTheme.Typography.metric : StorageTheme.Typography.nestedMetric)
                    .foregroundStyle(isMuted ? .tertiary : .secondary)
                    .monospacedDigit()
                    .fixedSize()
                    .help(row.measurement.capacityHelp)
            }

            if let scoped, let tooltip {
                let action = scoped.actionTitle
                RemoveConfirmationButton(
                    title: action,
                    sizeLabel: bytes(scoped.estimatedBytes),
                    scope: scoped.scopeDescription(for: row, in: layout),
                    tooltip: tooltip,
                    isRemoving: cleanupPath == row.path
                ) {
                    remove(row)
                }
                .disabled(busy)
                .accessibilityLabel(
                    cleanupPath == row.path
                        ? action + " in progress for " + row.title
                        : action + " " + row.title
                )
            } else if let pending = result.pendingActionTitle(for: row) {
                ActionPillButton(
                    title: pending,
                    tone: .destructive,
                    isRunning: false,
                    tooltip: "Available after the scan finishes."
                ) {}
                .disabled(true)
                .accessibilityLabel(pending + " " + row.title + ", available after the scan finishes")
            } else if row.role == .sizeOnly || (row.role == .cache && isTopLevel) {
                StatusBadge(text: "Size only", tone: .subtle)
                    .frame(width: StorageTheme.Row.actionColumnWidth, alignment: .trailing)
                    .help(retentionHelp)
            } else {
                Color.clear
                    .frame(width: StorageTheme.Row.actionColumnWidth, height: 1)
            }
        }
    }

    private func openInFinder() {
        let path = URL(fileURLWithPath: row.path)
        if Files.noSymlinks(path),
           let type = try? FileManager.default.attributesOfItem(atPath: row.path)[.type] as? FileAttributeType {
            if row.measurement.isDirectory, type == .typeDirectory, NSWorkspace.shared.open(path) {
                return
            }
            if row.measurement.isRegularFile, type == .typeRegular {
                NSWorkspace.shared.activateFileViewerSelecting([path])
                return
            }
        }
        let alert = NSAlert()
        alert.messageText = "Item Not Available"
        alert.informativeText = "The scanned item could not be opened in Finder. Check access or scan again."
        alert.addButton(withTitle: "Done")
        alert.runModal()
    }

    private var retentionHelp: String {
        if row.role == .sizeOnly { return "Size only. This entire root has no cleanup operation." }
        if result.cancelled { return "Scan cancelled. Scan again to enable actions." }
        if row.role == .directory {
            return "Archived associations: \(row.archivedCount). Unarchived associations: \(row.activeCount)."
                + (result.inventory.complete ? "" : " Session metadata is incomplete or unavailable.")
        }
        if row.path == layout.codexHome.path { return "Size only. Measures the supported cache items shown in this group; no cleanup operation." }
        return "Size only. Supported cache measurement; no cleanup operation."
    }
}
