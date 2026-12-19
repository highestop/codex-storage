# RemoveConfirmationButton

Anchored confirmation popover wrapper around `ActionPillButton` for moving items to Trash.

## API

- `RemoveConfirmationButton(title: String, sizeLabel: String?, scope: String, tooltip: String, isRemoving: Bool, action: () -> Void)`

## Usage Rules

- Use for all `.remove` cleanup plans so every destructive action requires explicit confirmation.
- Keep scope text selectable and include the measured size when available.
- Dismiss automatically when the button becomes disabled or disappears.
