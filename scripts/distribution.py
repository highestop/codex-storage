#!/usr/bin/env python3
"""Build-artifact validation, local app installation and DMG distribution."""
import argparse
import hashlib
import json
import plistlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DISPLAY_NAME = json.loads((ROOT / 'app-version.json').read_text())['name']
APP_NAME = DISPLAY_NAME + '.app'
LEGACY_APP_NAME = 'Codex Storage Cleaner.app'
BUNDLE_ID = 'com.highestop.codex-storage'
ARTIFACTS = ROOT / 'work/artifacts.noindex'
DEFAULT_APP = ARTIFACTS / 'release' / APP_NAME
LSREGISTER = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'


def version_metadata():
    value = json.loads((ROOT / 'app-version.json').read_text())
    if not re.fullmatch(r'[A-Za-z][A-Za-z0-9 ]{1,63}', value.get('name', '')):
        raise ValueError('app-version.json must contain a safe application display name')
    if not re.fullmatch(r'\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?', value.get('version', '')):
        raise ValueError('app-version.json must contain a semantic version')
    if not re.fullmatch(r'[1-9]\d*', value.get('build', '')):
        raise ValueError('app-version.json must contain a positive numeric build string')
    return value


def source_id():
    return subprocess.check_output(['python3', str(ROOT / 'scripts/source-id.py')], text=True).strip()


def bundle_info(app):
    return plistlib.loads((Path(app) / 'Contents/Info.plist').read_bytes())


def validate_app(app):
    app = Path(app).resolve()
    info = bundle_info(app)
    metadata = version_metadata()
    if info.get('CFBundleName') != metadata['name'] or info.get('CFBundleDisplayName') != metadata['name']:
        raise ValueError('App name does not match app-version.json; rebuild first')
    if info.get('CFBundleIdentifier') != BUNDLE_ID:
        raise ValueError('Refusing an unexpected application identity')
    if info.get('CFBundleShortVersionString') != metadata['version'] or info.get('CFBundleVersion') != metadata['build']:
        raise ValueError('App version/build does not match app-version.json; rebuild first')
    if info.get('CodexStorageSourceID') != source_id():
        raise ValueError('App source fingerprint is stale; rebuild first')
    if info.get('CFBundleDevelopmentRegion') != 'en' or info.get('CFBundleLocalizations') != ['en']:
        raise ValueError('Expected an English production app')
    subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(app)], check=True)
    return info


def is_running(app):
    executable = Path(app) / 'Contents/MacOS/CodexStorage'
    result = subprocess.run(['/bin/ps', '-axo', 'comm='], capture_output=True, text=True, check=True)
    return any(line.strip() == str(executable) for line in result.stdout.splitlines())


def install_app(app=DEFAULT_APP, applications_dir=Path('/Applications'), register=True):
    app = Path(app).resolve()
    validate_app(app)
    applications_dir = Path(applications_dir).expanduser().resolve()
    applications_dir.mkdir(parents=True, exist_ok=True)
    target = applications_dir / APP_NAME
    legacy = applications_dir / LEGACY_APP_NAME
    destinations = [target, legacy] if target != legacy else [target]
    existing = []
    for destination in destinations:
        if destination.is_symlink():
            raise ValueError('Refusing a symlink installation destination')
        if destination.exists():
            if bundle_info(destination).get('CFBundleIdentifier') != BUNDLE_ID:
                raise ValueError('An existing destination is not this app; nothing was replaced')
            if is_running(destination):
                raise RuntimeError('Quit the installed ' + DISPLAY_NAME + ' app before installing this update')
            existing.append(destination)
    stage_root = Path(tempfile.mkdtemp(prefix='.codex-storage-install-', suffix='.noindex', dir=applications_dir))
    staged = stage_root / APP_NAME
    backups = []
    installed = False
    unregistered = []
    success = False
    try:
        subprocess.run(['/usr/bin/ditto', str(app), str(staged)], check=True)
        validate_app(staged)
        try:
            for index, destination in enumerate(existing):
                if is_running(destination):
                    raise RuntimeError(DISPLAY_NAME + ' started during installation; quit it and retry')
                if register and destination != target:
                    subprocess.run([LSREGISTER, '-u', str(destination)], check=True)
                    unregistered.append(destination)
                backup = stage_root / ('previous-' + str(index) + '.app')
                destination.rename(backup)
                backups.append((destination, backup))
            staged.rename(target)
            installed = True
            validate_app(target)
            if register:
                subprocess.run([LSREGISTER, '-f', str(target)], check=True)
        except Exception:
            if installed and target.exists():
                if register:
                    try:
                        subprocess.run([LSREGISTER, '-u', str(target)], check=False)
                    except OSError:
                        pass
                shutil.rmtree(target)
            for destination, backup in reversed(backups):
                backup.rename(destination)
            if register:
                for destination in set(unregistered + [destination for destination, _ in backups]):
                    try:
                        subprocess.run([LSREGISTER, '-f', str(destination)], check=False)
                    except OSError:
                        pass
            raise
        success = True
        return target
    finally:
        # Preserve any backup that could not be restored; otherwise this folder is disposable.
        if success or not any(backup.exists() for _, backup in backups):
            shutil.rmtree(stage_root)


def digest(path):
    value = hashlib.sha256()
    with Path(path).open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            value.update(block)
    return value.hexdigest()


def architecture(app):
    binary = Path(app) / 'Contents/MacOS/CodexStorage'
    archs = set(subprocess.check_output(['/usr/bin/lipo', '-archs', str(binary)], text=True).split())
    if archs == {'arm64'}:
        return 'arm64'
    if archs == {'x86_64'}:
        return 'x86_64'
    if archs == {'arm64', 'x86_64'}:
        return 'universal'
    raise ValueError('Unrecognized production app architecture')


def package_app(app=DEFAULT_APP, output=None):
    app = Path(app).resolve()
    info = validate_app(app)
    version = info['CFBundleShortVersionString']
    output = Path(output or ROOT / 'work/packages' / ('v' + version)).resolve()
    output.mkdir(parents=True, exist_ok=True)
    if any(output.iterdir()):
        raise ValueError('Package destination must be empty; published release assets must never be overwritten')
    name = DISPLAY_NAME.replace(' ', '-') + '-' + version + '-macos-' + architecture(app) + '.dmg'
    ARTIFACTS.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='dmg-stage-', dir=ARTIFACTS) as temporary:
        temporary = Path(temporary)
        payload = temporary / 'payload'
        payload.mkdir()
        subprocess.run(['/usr/bin/ditto', str(app), str(payload / APP_NAME)], check=True)
        (payload / 'Applications').symlink_to('/Applications')
        dmg = temporary / name
        subprocess.run(['/usr/bin/hdiutil', 'create', '-quiet', '-format', 'UDZO', '-fs', 'HFS+',
                        '-volname', DISPLAY_NAME + ' ' + version, '-srcfolder', str(payload), '-o', str(dmg)], check=True)
        subprocess.run(['/usr/bin/hdiutil', 'verify', '-quiet', str(dmg)], check=True)
        shutil.move(str(dmg), str(output / name))
    checksums = output / 'SHA256SUMS.txt'
    checksums.write_text(digest(output / name) + '  ' + name + '\n', encoding='ascii')
    verify_checksums(output)
    return output / name, checksums


def verify_checksums(directory):
    subprocess.run(['/usr/bin/shasum', '-a', '256', '-c', 'SHA256SUMS.txt'], cwd=directory, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    install = sub.add_parser('install', help='Install/register the latest production app; do not launch it')
    install.add_argument('--app', type=Path, default=DEFAULT_APP)
    install.add_argument('--applications-dir', type=Path, default=Path('/Applications'))
    package = sub.add_parser('package', help='Create a read-only DMG and SHA-256 manifest')
    package.add_argument('--app', type=Path, default=DEFAULT_APP)
    package.add_argument('--output', type=Path)
    verify = sub.add_parser('verify', help='Verify SHA256SUMS.txt with the independent system shasum tool')
    verify.add_argument('directory', type=Path)
    args = parser.parse_args()
    if args.command == 'install':
        print('Installed and registered:', install_app(args.app, args.applications_dir))
    elif args.command == 'package':
        for artifact in package_app(args.app, args.output):
            print(artifact)
    else:
        verify_checksums(args.directory)


if __name__ == '__main__':
    main()
