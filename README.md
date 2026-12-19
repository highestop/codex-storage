<p align="center">
  <img src="Assets/Brand/CodexStorage-1024.png" width="96" alt="Codex Storage app icon">
</p>

<h1 align="center">Codex Storage</h1>

<p align="center">
  <strong>See where Codex disk space goes. Move what you don’t need to Trash.</strong><br>
  A native macOS menu bar utility for auditing Codex workspaces, worktrees, session records, and caches.
</p>

<p align="center">
  <a href="#get-started"><strong>Get started</strong></a> ·
  <a href="#what-it-inspects">What it inspects</a> ·
  <a href="#safety-guarantees">Safety</a><br>
  macOS 14 or later · Native SwiftUI &amp; AppKit · English UI · Zero third-party dependencies
</p>

> [!NOTE]
> **No signed download yet.** Binary releases are on hold until builds are signed with an Apple Developer ID and notarized. Until then, [build and install it locally](#get-started).

<p align="center">
  <a href="docs/images/storage-overview.png"><img src="docs/images/storage-overview.png" width="540" alt="Codex Storage overview panel showing total allocated storage, category breakdown bar, manageable workspaces and sessions, and read-only caches using synthetic data"></a>
</p>

## How it works

- **See the full breakdown at a glance**: Open the menu bar icon to inspect the **All Storage** total, a proportional category bar, and grouped cards for workspaces, sessions, and read-only caches. Hover any item for its full path, click the folder icon to reveal it in Finder, or right-click to copy its path.
- **Clean safely with native Trash**: Hover **Remove** or **Remove All** to preview its exact scope, then click and confirm. Every cleanup moves files or folders to macOS Trash — never permanent deletion — so Finder’s **Put Back** remains the recovery path. Category root folders stay intact.
- **Zero background overhead**: Idle operation is purely event-driven. Only the first panel opening scans automatically; later scans are manual (`⌘R`). There are no background timers, file watchers, network refreshes, or resident helpers.
- **Native macOS design**: Built with SwiftUI and AppKit for macOS Liquid Glass (with native fallbacks on macOS 14–25), supporting Light and Dark appearances and Reduce Motion.

### Shortcuts and quick actions

| Control | Action |
| --- | --- |
| `⌘R` | Re-scan local Codex storage |
| `⌘Q` | Quit Codex Storage (blocked while cleanup is running) |
| Folder icon (click / right-click) | Open folder or reveal file in Finder · **Copy Path** |
| Hover **Remove** / **Remove All** | Preview exact Trash scope before confirming |

## What it inspects

<p align="center">
  <a href="docs/images/storage-expanded.png"><img src="docs/images/storage-expanded.png" width="540" alt="Codex Storage panel with Chat Workspaces and Archived Session Records expanded to show dated folders, Archived badges, rollout files, and per-item Remove actions using synthetic data"></a>
</p>

`~` is the current home directory. `<CodexHome>` defaults to `~/.codex`; `<WorktreeRoot>` defaults to `<CodexHome>/worktrees`.

### Manageable storage (Trash cleanup with confirmation)

| Path | What’s measured | Cleanup action |
| --- | --- | --- |
| `~/Documents/Codex/` | Dates and chat workspaces (including `work/`, `outputs/`, and siblings) | **Remove All** moves scanned date folders or one date folder; **Remove** moves one chat workspace. |
| `<WorktreeRoot>/` | Immediate worktree buckets and nested checkouts | **Remove All** moves scanned buckets; **Remove** moves one bucket. |
| `<CodexHome>/sessions/` | Year / month / day folders down to rollout files | **Remove All** moves scanned subfolders or one date folder; **Remove** moves one rollout. |
| `<CodexHome>/archived_sessions/` | Immediate subfolders and `rollout-*.jsonl` / `.jsonl.zst` files | **Remove All** moves scanned subfolders and rollout files; **Remove** moves one rollout. |
| `<ProjectsRoot>/` *(opt-in)* | Leaf project folders when `CODEX_STORAGE_PROJECTS_ROOT` is set *(disabled by default)* | **Remove All** moves scanned project folders; **Remove** moves one project. |

### Read-only storage (size only, Finder shortcuts, no cleanup action)

| Path | Notes |
| --- | --- |
| `<CodexHome>/models_cache.json` | Model-catalog cache file |
| `<CodexHome>/cache/codex_app_directory/`, `codex_apps_tools/`, `codex_apps_server_info/` | Refetchable `<40-hex>.json` cache entries |
| `~/Library/Caches/Codex/<candidate>/` | Recognized generated caches only (parent is not scanned) |
| `~/Library/Application Support/Codex/` | Aggregate size only; never modified |
| `~/Library/Caches/com.openai.codex/` | Aggregate size only; never modified |

See [cache boundaries](docs/design/cache-boundaries.md) for supported cache formats and pinned upstream evidence.

## Safety guarantees

- **Reversible by design**: Cleanup moves items to native macOS Trash and never modifies Codex SQLite databases, WAL/SHM files, credentials, shell snapshots, plugins, Git branches, or worktree registrations.
- **Pre-action revalidation**: Every target is re-checked for symlinks, allowed scope, and file identity (device + inode) right before moving to Trash. Cancelled or partial scans cannot authorize cleanup.
- **No content inspection**: Codex Storage never reads conversation transcripts or SQLite rows. Informational `Archived` badges use only paginated `thread/list` metadata from the local Codex CLI, scoped to a single scan and closed on exit.
- **Accurate deduplicated sizes**: Measurements deduplicate hard-linked file identities and exclude directory metadata, symlinks, and other filesystems. Parent and child rows must not be summed; APFS clones and snapshots can make allocated size differ from free space.
- **Optional historical hint**: A matching version-5 aggregate at `~/Library/Application Support/Codex/storage-cache/<sha256-of-CodexHome>.json` may supply labelled totals in hover help only (never deletion authorization); invalid, oversized, or symlinked files are ignored.

## Get started

Requires macOS 14 or later and Swift 6 (Xcode Command Line Tools).

```sh
git clone https://github.com/highestop/codex-storage.git
cd codex-storage
bash scripts/build-and-install.sh
```

Verify locally with the acceptance and distribution suites:

```sh
swift run --build-system native -c release StorageAcceptance
python3 scripts/verify-distribution.py
```

`scripts/build-and-install.sh` optimizes and strips symbols, signs locally **ad hoc** (without Apple notarization), and installs `/Applications/Codex Storage.app` with rollback protection (refusing symlinks, foreign apps, or a running copy; quit the app before updating). Installation does not launch, scan, or clean data.

## Configuration and CLI overrides

| Environment variable | Purpose |
| --- | --- |
| `CODEX_HOME` | Override the Codex data directory (default `~/.codex`) |
| `CODEX_STORAGE_WORKTREE_ROOT` | Override the worktree root (default `<CodexHome>/worktrees`) |
| `CODEX_STORAGE_PROJECTS_ROOT` | Opt in to scanning and managing a Local Projects root (unset/empty by default so unrelated personal repositories are never touched) |
| `CODEX_STORAGE_CLI` | Supply an explicit absolute path to the `codex` executable (otherwise auto-detected from ChatGPT.app, Codex.app, Homebrew, or `/usr/local/bin`) |

> [!TIP]
> Apps launched from Finder may not inherit shell environment variables. To launch with overrides, start from a terminal (for example, `CODEX_STORAGE_PROJECTS_ROOT=~/Projects open '/Applications/Codex Storage.app'`).

## Documentation

- [Architecture](docs/design/storage.md)
- [Cache boundaries](docs/design/cache-boundaries.md)
- [Design system](Sources/CodexStorage/DesignSystem/README.md)
- [Verification guide](docs/engineering/testing.md)
- [Brand assets and notices](Assets/Brand/README.md)

## Feedback and contributions

- Report bugs or suggest features in [Issues](https://github.com/highestop/codex-storage/issues). Use only sample data in screenshots and path examples.
- The source is published for reference. Pull requests from outside the project aren't accepted.

## License

Codex Storage is released under the [MIT License](LICENSE). Icon assets include [Lucide Icons](Assets/Brand/LICENSE.txt) under the ISC License.
