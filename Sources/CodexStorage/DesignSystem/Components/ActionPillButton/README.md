# ActionPillButton

System-styled compact action button for row-level cleanup operations (`Remove`, `Remove All`).

## API

- `ActionPillButton(title: String, tone: ActionPillButton.Tone, isRunning: Bool, tooltip: String, action: () -> Void)`

## Usage Rules

- Uses the standard `.buttonStyle(.bordered)` push button on every macOS version. Row actions belong to the content layer, and Apple reserves Liquid Glass for the floating navigation and control layer.
- Use `.destructive` for Trash removal actions (red tint) and `.neutral` for non-destructive inline actions.
- Keep `StorageTheme.Row.actionColumnWidth` uniform across rows so trailing columns align vertically.
- Replace the label with an inline `ProgressView().controlSize(.mini)` while `isRunning` is `true`.
- Dim the label when disabled. During a scan, rows show their upcoming action disabled so the action column never sits blank.
