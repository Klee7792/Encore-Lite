#!/usr/bin/env python3
"""The switches of the control app outlast a restart: iOS empties /private/var/tmp each time, and App Store compatibility was on again (0.6.14).

postinst takes what is off over to the new folder, and no part of the package looks only at the older place.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

TWEAK = Path(__file__).resolve().parents[1]


def moved(system):
    """Runs the part of postinst that makes the folder, with a made-up phone."""
    script = (TWEAK / 'package/postinst').read_text()
    part = re.search(r'^settings=.*?^chown [^\n]*\n', script, re.M | re.S)[0].replace('chown -R 501:501', 'echo chown')
    for off in ((), ('encore-installer.off',), ('encore-choices/.manual',), ('encore-installer.off', 'encore-choices/.manual')):
        with tempfile.TemporaryDirectory() as d:
            root, older = Path(d, 'jb'), Path(d + system, 'private/var/tmp')
            (older / 'encore-choices').mkdir(parents=True)
            for name in off: (older / name).write_text('')
            run = part.replace('@ROOT@', str(root)).replace('@SYSTEM@', d + system)
            for _ in range(2):                          # the next update must not turn anything on again
                out = subprocess.run(['sh', '-eu', '-c', run], capture_output=True, text=True)
                assert not out.returncode and out.stdout.startswith('chown '), out
                there = {p.name for p in (root / 'usr/share/encore-lite/settings').iterdir()}
                assert there == {{'encore-installer.off': 'store.off', 'encore-choices/.manual': 'patches.manual'}[n] for n in off}, (off, there)
                assert [p for p in older.rglob('*') if p.is_file()] == []


def names():
    """The names in Settings.h are those of postinst, and the older ones are only there."""
    header = (TWEAK / 'Settings.h').read_text()
    for name in ('store.off', 'patches.manual'): assert '@"%s"' % name in header
    for p in [p for kind in ('*.m', '*.mm', '*.h') for p in TWEAK.rglob(kind)]:
        code = '\n'.join(line.split('//')[0] if line.lstrip().startswith('//') else line for line in p.read_text().split('\n'))
        assert p.name == 'Settings.h' or 'encore-installer.off' not in code, '%s looks at the older place by itself' % p


def read(folder):
    """ELStoreIsOff() with the file in the new place, which it finds from where the program is."""
    program = Path(folder, 'usr/lib/reads')
    program.parent.mkdir(parents=True)
    code = Path(folder, 'reads.m')
    code.write_text('#import "Settings.h"\nint main(void) { return ELStoreIsOff(); }\n')
    subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-Wno-unused-function', '-I', TWEAK, '-framework', 'Foundation', code, '-o', program], check=True)
    settings = Path(folder, 'usr/share/encore-lite/settings')
    settings.mkdir(parents=True)
    assert subprocess.run([program]).returncode == 0
    (settings / 'store.off').write_text('')
    assert subprocess.run([program]).returncode == 1


def main():
    moved(''); moved('/rootfs'); names()
    with tempfile.TemporaryDirectory() as folder: read(os.path.realpath(folder))
    print('The switches outlast a restart')


if __name__ == '__main__':
    sys.exit(main())
