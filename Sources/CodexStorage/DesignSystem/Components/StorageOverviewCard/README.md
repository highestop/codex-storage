# StorageOverviewCard

Hero summary card at the top of the panel presenting the total allocated footprint, scan state, and category breakdown.

## API

- `StorageOverviewCard(result: ScanResult, layout: StorageCore.Layout, hasCleanupChanges: Bool, helpText: String, onRescan: () -> Void)`

## Usage Rules

- Display once at the top of the scanned state.
- Surface measurement methodology, logical totals, and snapshot history through the info glyph tooltip rather than cluttering the card body.
- Show a `Rescan` CTA when `result.cancelled` is `true` so recovery is one click away.
