# StatusBadge

Compact capsule badge for non-interactive status metadata (`Archived`, `Size only`, `Last scan`).

## API

- `StatusBadge(text: String, tone: StatusBadge.Tone = .neutral)`

## Usage Rules

- Use `.neutral` for informational row tags (`Archived`), `.subtle` for read-only annotations (`Size only`), and `.accent` for panel-level state hints (`Last scan`).
