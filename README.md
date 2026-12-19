# Codex Storage

Native macOS 14+ menu bar utility for measuring Codex storage and moving folders or rollout records to Trash. Requires Swift 6 to build. App-owned copy is English; user paths and names retain their original text.

Open the status icon to see the All Storage total and inspect the categories below it. Hover over **Remove** or **Remove All** to review its scope, then click and confirm. Only the first panel opening before any scan has started scans automatically. Later scans are manual, including after cancellation, relaunch and cleanup.

- Remove moves one folder and everything inside it, or one rollout file, to native Trash. Remove All on a category moves its scanned subfolders and, for Archived Session Records, its scanned rollout files. The category folder stays. Remove All on a date row moves that folder and everything inside it. Session indexes, branches and worktree registrations remain unchanged. Trash/Put Back is the recovery path. Archived tags are informational.
- Codex Caches and recognized System Cache entries appear under Read-Only Storage as expandable size-only rows with Finder shortcuts and no cleaning action.
- Confirmation is required. Cleanup loads at the selected action and blocks other panel operations. Successful Remove drops its rows immediately; failure keeps them and reports the error. No post-cleanup scan runs.
- The status icon toggles one native panel styled for macOS 27 Liquid Glass (with native fallbacks on macOS 14–25). Outside clicks/deactivation close it; reopening retains in-process state. An overview card displays the total allocated storage and a proportional category breakdown bar above grouped category cards. Scan, Cancel and Quit sit in a circular Liquid Glass header cluster with tooltips, accessibility labels and existing shortcuts. Content-layer buttons use standard bordered styles. The panel paints the opaque window background of the current Light or Dark appearance, so window screenshots keep that background; popover and disclosure motion honor Reduce Motion.
- Idle operation is event-driven: no periodic scans, polling, watchers, network refreshes or resident metadata helper. The CLI is scoped to an inventory request and closed on every exit. The native app/event loop still uses memory.

## Every lookup path

`~` is the current home. `<CodexHome>` defaults to `~/.codex`; `<WorktreeRoot>` defaults to `<CodexHome>/worktrees`. Overrides are listed below.

| Path | Measurement / display | Action |
| --- | --- | --- |
| `~/Documents/Codex/` | Two detail levels show dates and chats. Sizes include `work/`, `outputs/` and other siblings. | Remove All moves the root’s date folders or the selected date folder. Remove moves one chat workspace. |
| `<ProjectsRoot>/` *(optional; disabled by default unless `CODEX_STORAGE_PROJECTS_ROOT` is set)* | Leaf project rows include all contents, including source, Git data, dependencies and build output. | Remove All moves the root’s project folders. Remove moves one project. |
| `<WorktreeRoot>/` | Immediate bucket rows include all nested checkouts. | Remove All moves the root’s buckets. Remove moves one bucket. |
| `<CodexHome>/sessions/` | Year, month and day rows expand down to rollout files and folders. Sizes use file metadata. | Remove All moves the root’s subfolders or the selected year, month or day folder. Remove moves one rollout. |
| `<CodexHome>/archived_sessions/` | Immediate rollout files and folders. Sizes use file metadata. | Remove All moves the root’s subfolders and `rollout-*.jsonl` / `rollout-*.jsonl.zst` files. Remove moves one rollout. |
| `<CodexHome>/models_cache.json` | Exact regular model-catalog cache file. | No deletion/cleaning action. |
| `<CodexHome>/cache/codex_app_directory/` | Refetchable app directory cache with regular `<40-lowercase-hex>.json` entries. | No deletion/cleaning action. |
| `<CodexHome>/cache/codex_apps_tools/` | Refetchable tool definitions, same bounded format. | No deletion/cleaning action. |
| `<CodexHome>/cache/codex_apps_server_info/` | Refetchable server information, same bounded format. | No deletion/cleaning action. |
| `~/Library/Caches/Codex/<candidate>/` | Only the recognized generated caches listed below. The whole parent is not scanned. | No deletion/cleaning action. |
| `~/Library/Application Support/Codex/` | One aggregate size only, no internal rows. | No deletion/cleaning action. |
| `~/Library/Caches/com.openai.codex/` | One aggregate size only, no internal rows. | No deletion/cleaning action. |


Finder icons follow item names. Hover to read the full path, click to open a folder or reveal a file, or right-click and choose Copy Path. Local Projects stops at project rows, while all nested data still contributes to size. Scans publish row measurements progressively with native pending spinners. Cancellation and partial results cannot authorize cleanup.

Measurements deduplicate file identities and exclude directory metadata, symlinks and other filesystems. Missing/partial is distinct from zero. One batched metadata traversal uses at most four project workers and a depth bound reported as partial. Parent/child values must not be added together; APFS sharing/snapshots can make allocation differ from free space. After Remove, totals exclude known removed rows; other values remain from the last scan until manual refresh.

See [cache boundaries](docs/design/cache-boundaries.md) for supported formats and pinned upstream evidence. Databases/WAL/SHM, credentials, shell snapshots, plugin/skill data and unknown caches are not independent cleanup targets. No transcript bodies or SQL rows are read.

An optional matching version-5 aggregate at `~/Library/Application Support/Codex/storage-cache/<sha256-of-CodexHome>.json` supplies labelled historical totals in hover help, never deletion authorization. Invalid/oversized/symlinked snapshots are ignored.

## CLI and environment

Tags use the first compatible CLI: `CODEX_STORAGE_CLI`, the bundled ChatGPT CLI, `/Applications/Codex.app/Contents/Resources/codex`, `/opt/homebrew/bin/codex`, then `/usr/local/bin/codex`. Only paginated `thread/list` metadata is loaded, without per-thread expansion or deletion APIs. Missing metadata does not block directory removal. Starting the CLI may perform its normal state/log maintenance.

Launch overrides: `CODEX_HOME` selects Codex data; `CODEX_STORAGE_WORKTREE_ROOT` selects worktrees; `CODEX_STORAGE_PROJECTS_ROOT` optionally enables and selects a Local Projects root (unset/empty by default so unrelated personal repositories are never scanned or offered for cleanup); `CODEX_STORAGE_CLI` supplies an absolute executable. Finder may not inherit shell variables.

## Build and verify locally

```sh
bash scripts/build-and-install.sh
swift run --build-system native -c release StorageAcceptance
python3 scripts/verify-distribution.py
```

Release builds optimize for size and strip unneeded symbols before signing. `app-version.json` supplies the name/version/build; `CodexStorageSourceID` fingerprints production inputs. Tests/caches are not bundled. Build/test artifacts stay in ignored `.noindex` directories.

The installer registers only `/Applications/Codex Storage.app`, refuses another app, a symlink or running destination, and rolls back on failure. Quit normally before replacement. Installation migrates `Codex Storage Cleaner.app` to `Codex Storage.app` with the same bundle identifier. Installation does not launch, scan or clean data. No Preview or remote CI is used; native interaction acceptance is user-run. See [verification](docs/engineering/testing.md).

Signing is local **ad hoc**, without Apple notarization. GitHub binary publication is deferred: no release tags, Releases or uploaded assets. Existing local DMG/checksum tools remain available via `python3 scripts/distribution.py --help` for a later explicit release request. Original icons, Retina assets and licenses remain in [Assets/Brand](Assets/Brand/README.md).

[Architecture](docs/design/storage.md) · [Design System](Sources/CodexStorage/DesignSystem/README.md) · [Verification](docs/engineering/testing.md)

## Feedback and contributions

- Report bugs or suggest features in [Issues](https://github.com/highestop/codex-storage/issues). Use only sample data in screenshots and path examples.
- The source is published for reference. Pull requests from outside the project aren't accepted.

## License

Codex Storage is released under the [MIT License](LICENSE). Icon assets include [Lucide Icons](Assets/Brand/LICENSE.txt) under the ISC License.
