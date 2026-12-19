#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=release
name="$(python3 -c 'import json; print(json.load(open("app-version.json"))["name"])')"
app="work/artifacts.noindex/release/$name.app"
bundle="com.highestop.codex-storage"
swift build --build-system native -c "$configuration" --product CodexStorage
binary_dir="$(swift build --build-system native -c "$configuration" --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/CodexStorage" "$app/Contents/MacOS/CodexStorage"
xcrun strip -S -x "$app/Contents/MacOS/CodexStorage"
cp Assets/Brand/CodexStorage.icns "$app/Contents/Resources/AppIcon.icns"
cp Assets/Brand/MenuBar/CodexStorageStatus.imageset/status.png "$app/Contents/Resources/MenuBarTemplate.png"
cp Assets/Brand/MenuBar/CodexStorageStatus.imageset/status@2x.png "$app/Contents/Resources/MenuBarTemplate@2x.png"
cp Assets/Brand/BrandSymbol.png "$app/Contents/Resources/BrandSymbol.png"
cp Assets/Brand/LICENSE.txt "$app/Contents/Resources/Icon-LICENSE.txt"
source_id="$(python3 scripts/source-id.py)"
python3 - "$app" "$name" "$bundle" "$source_id" <<'PY'
import json,plistlib,sys
from pathlib import Path
app,name,bundle,source_id=sys.argv[1:]
version=json.loads(Path('app-version.json').read_text())
data=dict(CFBundleExecutable='CodexStorage',CFBundleIdentifier=bundle,CFBundleName=name,
          CFBundleDisplayName=name,CFBundleIconFile='AppIcon.icns',CFBundlePackageType='APPL',CFBundleShortVersionString=version['version'],
          CFBundleVersion=version['build'],CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en'],LSMinimumSystemVersion='14.0',LSUIElement=True,
          NSHighResolutionCapable=True,NSPrincipalClass='NSApplication',
          NSHumanReadableCopyright='Copyright © 2026 highestop',CodexStorageSourceID=source_id)
(Path(app)/'Contents/Info.plist').write_bytes(plistlib.dumps(data))
PY
codesign --force --sign - "$app"
printf '%s\n' "$app"
