# GlassIconButton

Circular toolbar action button with native Liquid Glass on macOS 26+ and a subtle circular surface on macOS 14–25.

## API

- `GlassIconButton(title: String, symbol: String, shortcut: KeyEquivalent? = nil, tint: Color? = nil, action: () -> Void)`
- `GlassToolbarCluster(spacing: CGFloat = StorageTheme.Spacing.xs, @ViewBuilder content: () -> Content)`

## Usage Rules

- Use for icon-only header controls (`Scan`, `Cancel`, `Quit`).
- Always supply a concise `title` for tooltip and VoiceOver accessibility.
- Wrap adjacent header buttons in `GlassToolbarCluster` so Liquid Glass merges proximity lighting cleanly on macOS 26+.
