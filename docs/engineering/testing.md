# Local verification

Run the commands in README. Swift tests use isolated files and a private Trash adapter; packaging checks use isolated Applications directories. They never delete personal data. Retain scan, identity/symlink, cache-boundary, Trash, cancellation, snapshot-update and installation-rollback regressions.

For this maintenance change: given an inventory request, when it succeeds or fails, the owned CLI must exit and be reaped. CODEX_005 exercises LocalBackend with a controlled stdio peer and verifies its process no longer exists. Given the same architecture/resources, the signed bundle must shrink while retained behavior checks pass. Observe idle CPU/children over a bounded interval; do not infer zero memory or OS overhead.

## User-run native checks

- Given the installed app and current accessibility settings, toggling honors Reduce Motion; status and header controls expose named help/accessibility labels. Toggle the status icon repeatedly; outside clicks and Command-Tab dismiss the panel. Child confirmation stays usable. Check focus, light/dark surfaces, system corners/arrow/animation and display-edge positioning.
- Check first-use Scan, cancellation and manual refresh; reopening must not scan again.
- Check that All Storage displays the total as a heading and categories appear directly below it. Expand one category and verify its rows indent beneath it while the other categories remain visible.
- Expand and collapse a short category to check that the popover grows and shrinks. Expand a long category and scroll to its last row. Confirm the popover fits on the status item's display and reopens at the size of its retained content.
- Compare a long archived rollout with its neighboring rows. The name can truncate, while the Finder icon, size and cleanup button remain visible in their columns. Hover over the Finder icon for the full path. Check opening a folder, revealing a rollout file and copying its path. Hover over the Archived tag on a workspace to see why it appears.
- With disposable data, expand Active Session Records through the year, month and day rows. Hover over Remove and Remove All to verify the affected level or children. Check that confirmations show paths. Cancel and confirm a Trash move. Check that the selected row loads, panel input and quit are blocked, successful moves update immediately and a rejected move retains its row with an error. Confirm that Codex Caches and System Cache appear under Read-Only Storage as expandable size-only rows with no Clean action. Check Trash/Put Back only with disposable data.

Native checks remain user-run. A build/backend test is not a native interaction pass. Record manual verification results in the pull request rather than maintaining a verification log in the repository.
