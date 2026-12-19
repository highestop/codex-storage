# StorageDisclosureStyle

Custom `DisclosureGroupStyle` providing animated chevrons, row hover feedback, and a vertical hierarchy guide line.

## API

- `StorageDisclosureStyle(title: String, isTopLevel: Bool)`

## Usage Rules

- Pass `isTopLevel: true` for root storage categories (`34pt` row height) and `false` for nested children (`28pt` row height).
- Always respect `accessibilityReduceMotion` for chevron rotation and disclosure transitions.
