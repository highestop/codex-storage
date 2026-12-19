# Agent Instructions

- This repository is public, including its history, screenshots, pull requests, and CI logs. Never commit credentials, personal session or project names, real names, contact details, local usernames or absolute paths, machine details, private links, or build logs.
- Keep README.md and all app-owned interface copy in English. Preserve user-supplied session titles and paths without translation.

- Keep verification local. Do not add GitHub Actions or another remote CI pipeline unless the user explicitly requests it.
- Use the local verification commands in README and select checks appropriate to the change. Record manual verification results in the pull request rather than maintaining a verification log in the repository. When local installation is requested, run `bash scripts/build-and-install.sh` to rebuild and install/register the latest production app at `/Applications/Codex Storage.app`; the user performs interactive acceptance. Do not create Preview/demo app workflows. Do not force-kill or overwrite a detected running installed copy; finish the build/package and retry installation after it is normally quit.
- Merge pull requests only with explicit user authorization, using rebase merge and deleting the remote feature branch after merge.

- Use app-version.json as the single app name/version/build input. Binary releases are on hold until builds are signed with a Developer ID and notarized: do not create release tags, create GitHub Releases, or upload binary release assets unless explicitly requested. The prepared DMG/SHA tools may be used locally. Disclose actual signing/notarization status; never replace assets of an already-published version.

- Keep exactly one searchable production installation at `/Applications/Codex Storage.app`. Build and test bundles belong under `work/artifacts.noindex/`; installation staging folders must end in `.noindex`. Register only the installed destination. Do not export loose `.app` bundles to chat outputs or create Preview copies. Unregister only known project-owned duplicate paths, never reset the global application index.
