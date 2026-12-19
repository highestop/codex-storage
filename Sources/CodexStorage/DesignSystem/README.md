# Codex Storage Design System

Visual tokens and reusable SwiftUI components tailored for macOS 27 Liquid Glass, with graceful native fallbacks on macOS 14 through macOS 25.

## Foundations

- [`Tokens/StorageTheme.swift`](Tokens/StorageTheme.swift): Panel geometry, spacing scale, typography hierarchy, adaptive translucent surfaces, motion tokens (honoring Reduce Motion), and category visual mappings (`CategoryVisual`).
- **Liquid Glass policy**: Reserve native Liquid Glass (`GlassEffectContainer`, `.glassEffect`) for the floating header toolbar cluster only. Buttons inside the content layer (row actions, Scan Storage, confirmation popovers) use the standard `.bordered` / `.borderedProminent` styles. Keep content rows on subtle grouped cards over the opaque window background so hierarchy stays calm and legible across Light and Dark appearances.

## Component Index

| Component | Path | Primary Use Case |
| --- | --- | --- |
| `GlassIconButton` / `GlassToolbarCluster` | [`Components/GlassIconButton/`](Components/GlassIconButton/README.md) | Circular header toolbar actions (`Scan`, `Cancel`, `Quit`) with keyboard shortcuts and Liquid Glass clustering. |
| `StorageOverviewCard` | [`Components/StorageOverviewCard/`](Components/StorageOverviewCard/README.md) | Hero total allocated storage readout, live scan status, logical total, and proportional breakdown bar. |
| `StorageBar` | [`Components/StorageBar/`](Components/StorageBar/README.md) | Multi-segment proportional capacity bar and color legend modeled after macOS System Settings › Storage. |
| `CategoryIconBadge` | [`Components/CategoryIconBadge/`](Components/CategoryIconBadge/README.md) | 22pt continuous rounded-square icon badge matching each top-level category to its `StorageBar` color. |
| `StorageDisclosureStyle` | [`Components/StorageDisclosureStyle/`](Components/StorageDisclosureStyle/README.md) | Nested disclosure rows with animated chevron rotation, row hover highlight, and vertical tree guide line. |
| `ActionPillButton` | [`Components/ActionPillButton/`](Components/ActionPillButton/README.md) | Fixed-column pill action buttons (`Remove`, `Remove All`) with destructive and neutral tones. |
| `RemoveConfirmationButton` | [`Components/RemoveConfirmationButton/`](Components/RemoveConfirmationButton/README.md) | Anchored confirmation popover for Trash removals, showing measured size, selectable scope, and destructive confirmation. |
| `StatusBadge` | [`Components/StatusBadge/`](Components/StatusBadge/README.md) | Compact capsule badges for `Archived`, `Size only`, and `Last scan` states. |
