#!/usr/bin/env python3
"""Exercise the native installer. Run --ubuntu only as root in a disposable container."""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

SOURCE = Path(__file__).resolve().parents[1] / 'src/install-platform.c'
PACKAGER = SOURCE.parents[3] / 'tools/app-package/app-package'
SLUG = 'x2c-update-install-fixture'
APP_ID = 'org.example.fixture'
MAC = sys.platform == 'darwin'


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def revision(label):
    return hashlib.sha256(label.encode()).hexdigest()


def artifact(version, label=None):
    metadata = dict(slug=SLUG, id=APP_ID, name='Install Fixture', version=version,
                    homepage='https://example.org/apps/fixture/', description='Release fixture', commit=revision(label or version),
                    linux={'section': 'utils', 'maintainer': 'Test <test@example.org>'})
    Path('app-release.json').write_text(json.dumps(metadata))
    Path('app.c').write_text(f'#include <stdio.h>\nint main(void) {{ puts("{label or version}"); }}\n')
    run('cc', 'app.c', '-o', 'fixture')
    if MAC:
        run(PACKAGER, 'mac-bundle', 'fixture', 'notices', 'Fixture.app')
        archive = Path.cwd() / f'{version}.zip'
        run(PACKAGER, 'mac-zip', 'Fixture.app', archive)
    else:
        archive = Path.cwd() / f'{version}.deb'
        run(PACKAGER, 'deb', 'fixture', 'notices', archive)
    return archive


def verify():
    Path('notices').mkdir()
    Path('notices/license.txt').write_text('fixture')
    old, new = artifact('1.0.0'), artifact('1.1.0')
    if MAC:
        # The user can rename a bundle or place it in a path with spaces.
        run('ditto', '-xk', old, 'Personal Apps')
        bundle = Path.cwd() / 'Personal Apps/Renamed.app'
        (bundle.parent / 'Fixture.app').rename(bundle)
        executable = bundle / 'Contents/MacOS' / SLUG
    else:
        executable = Path('/usr/bin') / SLUG
        if executable.exists():
            raise SystemExit('The fixture package is already present.')
        run('/usr/bin/dpkg', '-i', old)
    run('cc', '-shared', '-fPIC', '-Wall', '-Wextra', '-Werror', SOURCE, '-o', 'installer.so')
    install = ctypes.CDLL(str(Path.cwd() / 'installer.so')).app_update_install
    install.argtypes = [ctypes.c_char_p] * 11 + [ctypes.c_size_t]
    install.restype = ctypes.c_int

    def attempt(archive, *, expected, installed='1.0.0', target='1.1.0', before=None, after=None):
        error = ctypes.create_string_buffer(512)
        args = [archive, executable, APP_ID, SLUG, target, target, installed, installed,
                revision(before or installed), revision(after or target)]
        result = install(*map(os.fsencode, args), error, len(error))
        assert (result == 0) == expected, (result, error.value)

    attempt(new, target='3.0.0', expected=False)
    attempt(new, installed='0.1.0', expected=False)
    attempt(new, after='wrong artifact', expected=False)
    assert run(executable) == '1.0.0'
    if MAC:
        # The package layout admits regular files and directories only.
        with zipfile.ZipFile('symlink.zip', 'w') as archive:
            entry = zipfile.ZipInfo('Fixture.app/alias')
            entry.create_system = 3
            entry.external_attr = 0o120777 << 16
            archive.writestr(entry, 'Info.plist')
        attempt(Path.cwd() / 'symlink.zip', expected=False)
        Path('Fixture.app/Contents/Resources/licenses/license.txt').write_text('modified')
        run(PACKAGER, 'mac-zip', 'Fixture.app', 'tampered.zip')
        attempt(Path.cwd() / 'tampered.zip', expected=False)
        assert run(executable) == '1.0.0'
    attempt(new, expected=True)
    assert run(executable) == '1.1.0'
    attempt(new, expected=False)
    assert run(executable) == '1.1.0'
    refresh = artifact('1.1.0', 'refreshed')
    attempt(refresh, installed='1.1.0', after='refreshed', expected=True)
    attempt(new, installed='1.1.0', before='1.1.0', expected=False)
    assert run(executable) == 'refreshed'
    print('Verified native upgrade, same-version refresh, rejected candidates, and stale running application.')


if __name__ == '__main__':
    if not MAC and (sys.argv[1:] != ['--ubuntu'] or os.geteuid() != 0):
        sys.exit('Use a disposable Ubuntu container with --ubuntu and root privileges.')
    with tempfile.TemporaryDirectory() as temp:
        os.chdir(temp)
        verify()
