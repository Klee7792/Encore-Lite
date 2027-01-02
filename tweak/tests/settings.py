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


def refused(folder):
    """The control app where the sandbox does not let it write to the folder (Dopamine): every switch works at once all the same. And encore-patch makes it last."""
    app = (TWEAK / 'app/EncoreLite.m').read_text()
    function = re.search(r'^static NSString \*setSwitch\(.*?^}\n', app, re.M | re.S)[0]
    tmp = Path(folder, 'private/var/tmp')
    (tmp / 'encore-choices').mkdir(parents=True)
    header = (TWEAK / 'Settings.h').read_text().replace('"/private/var/tmp/', '"%s/' % tmp).replace('#import "PatchedApps.h"', '#import "%s"' % (TWEAK / 'PatchedApps.h'))
    Path(folder, 'Here.h').write_text(header)
    code = Path(folder, 'switch.m')
    code.write_text('#import "Here.h"\n#include <fcntl.h>\n#include <sys/stat.h>\nstatic NSString *const kChoices = @"%s/encore-choices"; static void askForList(void) {}\n%s'
                    'int main(int n, char **v) { if (n > 1) { NSString *e = setSwitch(EL_STORE_OFF, EL_STORE_OFF_OLDER, EL_STORE_ON_ASKED, atoi(v[1])); if (e) { puts(e.UTF8String); return 9; } }'
                    ' return ELStoreIsOff(); }\n' % (tmp, function))
    program = Path(folder, 'usr/lib/switch')
    program.parent.mkdir(parents=True)
    subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-Wno-unused-function', '-framework', 'Foundation', code, '-o', program], check=True)
    settings = Path(folder, 'usr/share/encore-lite/settings')
    settings.mkdir(parents=True)
    run = lambda *on: subprocess.run([program, *on], capture_output=True, text=True)
    for writable in (True, False):
        for before in ((), (settings / 'store.off',), (tmp / 'encore-installer.off',), (settings / 'store.off', tmp / 'encore-installer.off')):
            settings.chmod(0o755)
            for p in [*settings.iterdir(), *(p for p in tmp.iterdir() if p.is_file())]: p.unlink()
            for p in before: p.write_text('')
            if not writable: settings.chmod(0o555)
            assert run().returncode == bool(before)
            for on in (1, 0, 1, 1, 0, 0, 1):
                result = run(str(on))
                assert result.returncode == (not on) and run().returncode == (not on), (writable, before, on, result)
    settings.chmod(0o755)


def main():
    moved(''); moved('/rootfs'); names()
    with tempfile.TemporaryDirectory() as folder: read(os.path.realpath(folder))
    with tempfile.TemporaryDirectory() as folder: refused(os.path.realpath(folder))
    print('The switches outlast a restart')


if __name__ == '__main__':
    sys.exit(main())
