# StorageBar

Proportional segmented capacity bar with interactive per-segment tooltips and a compact color legend.

## API

- `StorageBar(segments: [StorageBar.Segment], totalBytes: Int64, isScanning: Bool)`

## Usage Rules

- Filter out zero-byte segments so only occupied categories consume horizontal space.
- Enforce a minimum visible sliver (`4pt`) for non-zero categories so small caches remain inspectable on hover. Borrow that width from larger segments so the bar never exceeds its track.
- Match each segment color with `CategoryVisual.resolve(for:layout:)` so the bar aligns with `CategoryIconBadge`.
