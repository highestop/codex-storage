# CategoryIconBadge

22pt continuous rounded-square icon badge representing a top-level Codex storage category.

## API

- `CategoryIconBadge(visual: CategoryVisual, isMuted: Bool = false)`

## Usage Rules

- Use on top-level storage category rows only; omit on nested rows to preserve scannable tree hierarchy.
- Pass `isMuted: true` when a category is missing or holds `0 B` so active storage categories stand out immediately.
