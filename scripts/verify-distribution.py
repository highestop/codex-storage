#!/usr/bin/env python3
"""Execute canonical distribution cases without launching an app or touching real Applications."""
import json
import plistlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True
import distribution

ROOT = distribution.ROOT
FIXTURE = json.loads((ROOT / 'Tests/Fixtures/acceptance.json').read_text())
CASES = {key: value for key, value in FIXTURE.items() if key.startswith('DISTRIBUTION_')}
APP = distribution.DEFAULT_APP
PACKAGE = None
WORK = None


def expected(case_id):
    return CASES[case_id]['expected']


def packaged():
    global PACKAGE
    if PACKAGE is None:
        PACKAGE = distribution.package_app(APP, WORK / 'package')
    return PACKAGE


def DISTRIBUTION_001():
    info = distribution.validate_app(APP)
    metadata = distribution.version_metadata()
    assert info['CFBundleIdentifier'] == expected('DISTRIBUTION_001')['bundleID']
    assert info['CFBundleShortVersionString'] == metadata['version']
    assert info['CFBundleVersion'] == metadata['build']
    assert info['CFBundleLocalizations'] == [expected('DISTRIBUTION_001')['locale']]
    assert info['CodexStorageSourceID'] == distribution.source_id()


def DISTRIBUTION_002():
    target = distribution.install_app(APP, WORK / 'install/Applications', register=False)
    assert target.name == expected('DISTRIBUTION_002')['appName']
    assert distribution.validate_app(target) == distribution.bundle_info(APP)
    source = APP / 'Contents/MacOS/CodexStorage'
    installed = target / 'Contents/MacOS/CodexStorage'
    assert distribution.digest(installed) == distribution.digest(source)


def DISTRIBUTION_003():
    applications = WORK / 'protected/Applications'
    target = applications / distribution.APP_NAME
    info_path = target / 'Contents/Info.plist'
    info_path.parent.mkdir(parents=True)
    original = plistlib.dumps({'CFBundleIdentifier': 'invalid.fixture.other-app'})
    info_path.write_bytes(original)
    blocked = False
    try:
        distribution.install_app(APP, applications, register=False)
    except ValueError:
        blocked = True
    assert blocked == expected('DISTRIBUTION_003')['blocked']
    assert info_path.read_bytes() == original
    shutil.rmtree(target)
    target = distribution.install_app(APP, applications, register=False)
    before = (target / 'Contents/Info.plist').read_bytes()
    with patch.object(distribution, 'is_running', return_value=True):
        blocked = False
        try:
            distribution.install_app(APP, applications, register=False)
        except RuntimeError:
            blocked = True
    assert blocked == expected('DISTRIBUTION_003')['blocked']
    assert (target / 'Contents/Info.plist').read_bytes() == before
    marker = target / 'Contents/Resources/rollback-fixture.txt'
    marker.write_text('preserve the previous destination on registration failure\n')
    previous_files = {str(path.relative_to(target)): distribution.digest(path)
                      for path in target.rglob('*') if path.is_file()}
    original_run = subprocess.run

    def failed_registration(command, *args, **kwargs):
        if command[0] == distribution.LSREGISTER:
            if command[1] == '-f' and kwargs.get('check'):
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0)
        return original_run(command, *args, **kwargs)

    with patch.object(distribution.subprocess, 'run', side_effect=failed_registration):
        blocked = False
        try:
            distribution.install_app(APP, applications)
        except subprocess.CalledProcessError:
            blocked = True
    assert blocked == expected('DISTRIBUTION_003')['blocked']
    restored_files = {str(path.relative_to(target)): distribution.digest(path)
                      for path in target.rglob('*') if path.is_file()}
    assert restored_files == previous_files
    assert list(applications.iterdir()) == [target]


def DISTRIBUTION_004():
    dmg, sums = packaged()
    assert sums.name == expected('DISTRIBUTION_004')['checksums']
    distribution.verify_checksums(dmg.parent)
    mount = WORK / 'mounted-image'
    mount.mkdir()
    attached = False
    try:
        subprocess.run(['/usr/bin/hdiutil', 'attach', '-quiet', '-readonly', '-nobrowse', '-noautoopen',
                        '-mountpoint', str(mount), str(dmg)], check=True)
        attached = True
        assert (mount / 'Applications').is_symlink()
        assert str((mount / 'Applications').readlink()) == expected('DISTRIBUTION_004')['applicationsLink']
        bundled = mount / distribution.APP_NAME
        assert distribution.validate_app(bundled) == distribution.bundle_info(APP)
        assert distribution.digest(bundled / 'Contents/MacOS/CodexStorage') == distribution.digest(APP / 'Contents/MacOS/CodexStorage')
        assert distribution.digest(bundled / 'Contents/Resources/AppIcon.icns') == distribution.digest(APP / 'Contents/Resources/AppIcon.icns')
    finally:
        if attached:
            subprocess.run(['/usr/bin/hdiutil', 'detach', '-quiet', str(mount)], check=True)


def DISTRIBUTION_005():
    dmg, sums = packaged()
    tamper = WORK / 'tampered'
    tamper.mkdir()
    copy = tamper / dmg.name
    shutil.copy2(dmg, copy)
    shutil.copy2(sums, tamper / sums.name)
    with copy.open('ab') as changed:
        changed.write(b'isolated checksum mismatch fixture\n')
    result = subprocess.run(['/usr/bin/shasum', '-a', '256', '-c', sums.name], cwd=tamper,
                            capture_output=True, text=True)
    assert (result.returncode != 0) == expected('DISTRIBUTION_005')['tamperDetected']
    distribution.verify_checksums(dmg.parent)


def DISTRIBUTION_006():
    fixture = expected('DISTRIBUTION_006')
    assert distribution.ARTIFACTS.name == fixture['artifactsDirectory']
    assert APP.is_relative_to(distribution.ARTIFACTS)
    assert WORK.is_relative_to(distribution.ARTIFACTS)
    applications = WORK / 'single/Applications'
    first = distribution.install_app(APP, applications, register=False)
    second = distribution.install_app(APP, applications, register=False)
    assert first == second
    assert list(applications.iterdir()) == [second]
    assert len(list(applications.glob('*.app'))) == fixture['destinationBundles']
    assert distribution.validate_app(second) == distribution.bundle_info(APP)
    results = subprocess.check_output(['/usr/bin/mdfind', '-onlyin', str(distribution.ARTIFACTS),
                                      "kMDItemCFBundleIdentifier == '" + distribution.BUNDLE_ID + "'"], text=True)
    assert results.splitlines() == fixture['spotlightResults'], results


def DISTRIBUTION_007():
    info = distribution.validate_app(APP)
    metadata = distribution.version_metadata()
    assert info['CFBundleDisplayName'] == info['CFBundleName'] == metadata['name']
    assert info['CFBundleIconFile'] == 'AppIcon.icns'
    resources = APP / 'Contents/Resources'
    assets = ROOT / 'Assets/Brand'
    copies = {
        'AppIcon.icns': 'CodexStorage.icns',
        'MenuBarTemplate.png': 'MenuBar/CodexStorageStatus.imageset/status.png',
        'MenuBarTemplate@2x.png': 'MenuBar/CodexStorageStatus.imageset/status@2x.png',
        'BrandSymbol.png': 'BrandSymbol.png',
        'Icon-LICENSE.txt': 'LICENSE.txt',
    }
    for bundled, source in copies.items():
        assert (resources / bundled).read_bytes() == (assets / source).read_bytes()


def legacy_bundle(applications):
    target = applications / expected('DISTRIBUTION_008')['legacyName']
    target.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['/usr/bin/ditto', str(APP), str(target)], check=True)
    info_path = target / 'Contents/Info.plist'
    info = distribution.bundle_info(target)
    info['CFBundleName'] = info['CFBundleDisplayName'] = target.stem
    info_path.write_bytes(plistlib.dumps(info))
    subprocess.run(['/usr/bin/codesign', '--force', '--sign', '-', str(target)], check=True, capture_output=True)
    return target


def DISTRIBUTION_008():
    fixture = expected('DISTRIBUTION_008')
    applications = WORK / 'migration/Applications'
    legacy = legacy_bundle(applications)
    before = {str(path.relative_to(legacy)): distribution.digest(path)
              for path in legacy.rglob('*') if path.is_file()}
    with patch.object(distribution, 'is_running', return_value=True):
        blocked = False
        try:
            distribution.install_app(APP, applications, register=False)
        except RuntimeError:
            blocked = True
    assert blocked == fixture['runningBlocked']
    assert list(applications.iterdir()) == [legacy]
    assert before == {str(path.relative_to(legacy)): distribution.digest(path)
                      for path in legacy.rglob('*') if path.is_file()}
    original_run = subprocess.run
    calls = []

    def registration_failure(command, *args, **kwargs):
        if command[0] == distribution.LSREGISTER:
            calls.append(command[1:])
            if command[1] == '-f' and Path(command[2]).name == fixture['appName'] and kwargs.get('check'):
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0)
        return original_run(command, *args, **kwargs)

    with patch.object(distribution.subprocess, 'run', side_effect=registration_failure):
        blocked = False
        try:
            distribution.install_app(APP, applications)
        except subprocess.CalledProcessError:
            blocked = True
    assert blocked
    assert ['-u', str(legacy)] in calls and ['-f', str(legacy)] in calls
    assert list(applications.iterdir()) == [legacy]
    assert before == {str(path.relative_to(legacy)): distribution.digest(path)
                      for path in legacy.rglob('*') if path.is_file()}
    installed = distribution.install_app(APP, applications, register=False)
    assert installed.name == fixture['appName']
    assert distribution.validate_app(installed)['CFBundleIdentifier'] == fixture['bundleID']
    assert list(applications.iterdir()) == [installed]
    legacy_bundle(applications)
    assert distribution.install_app(APP, applications, register=False) == installed
    assert list(applications.iterdir()) == [installed]


def main():
    global WORK
    selector = sys.argv[1] if len(sys.argv) > 1 else None
    selected = [key for key in CASES if selector is None or key == selector]
    if not selected:
        raise SystemExit('Unknown distribution caseId')
    failures = 0
    distribution.ARTIFACTS.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='distribution-cases-', dir=distribution.ARTIFACTS) as directory:
        WORK = Path(directory)
        for case_id in selected:
            try:
                globals()[case_id]()
                print('[' + case_id + '] PASS', flush=True)
            except Exception as error:
                failures += 1
                print('[' + case_id + '] FAIL: ' + str(error), flush=True)
    print(str(len(selected)) + ' distribution cases, ' + str(failures) + ' failure(s)', flush=True)
    return 1 if failures else 0


if __name__ == '__main__':
    raise SystemExit(main())
