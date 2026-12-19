# Storage Check Cloud artwork

The app keeps the original blue/lavender cloud enclosure and places a drive/check symbol at its center. The menu bar and panel header use that same standalone drive/check geometry. The terminal prompt and sparkle are removed to distinguish the storage utility from Codex.

- `Source/input.svg` / `Source/original.svg`: app composition. The `storage-mark` group embeds the exact geometry from `Source/drive-check.svg`.
- `Source/drive-check-input.svg`: editable combined symbol. It adapts Lucide hard-drive and circle-check artwork; commit-pinned raw sources and notices are in `Source/Upstream/`. The glyph is not an exclusive brand mark. Keep `LICENSE.txt` with all distributed copies.
- `CodexStorage.icon/`: editable native Icon Composer document, with unmasked vector artwork and default/dark/mono settings.
- `CodexStorage.icns`, `AppIcon.appiconset/` and the 1024 px PNG: independently vector-rendered static resources with ten 1x/2x Retina slots, sRGB profiles and transparent margins. Static resources add a subtle shadow.
- `MenuBar/CodexStorageStatus.imageset/`: 18/36 px templates; `BrandSymbol.png`: 256 px matching header template. AppKit supplies light/dark colors.

The production bundle declares CFBundleIconFile and includes the ICNS, menu/header templates and Icon-LICENSE.txt. Source fingerprints include this directory. No Preview app is created.

Apple's icon guidance was checked on 2026-11-25. The flattened enclosure is a static fallback approximation. Icon Composer opening/preview and Xcode native icon compilation have not been run; production uses verified ICNS resources. The editable native document remains available for future Xcode integration.

References: [App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons), [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer), [Lucide](https://lucide.dev/).
