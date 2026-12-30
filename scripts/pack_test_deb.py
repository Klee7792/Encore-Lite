#!/usr/bin/env python3
"""Put a locally built encore-patch and control app into the released Encore Lite package.

A full package needs the compatibility libraries, which take Apple's shared caches and an iOS 27 SDK to build. For a
test package of the tweak, download the released .deb for the architecture and replace the two pieces that a change to
tweak/patcher or tweak/app touches. The layout stays that of tweak/build.py: control.tar.xz and data.tar.xz in an ar
archive, files owned by root:wheel.

  pack_test_deb.py --arch iphoneos-arm64e --patcher build/ci-deb/encore-patch-iphoneos-arm64e \
      --app build/app/EncoreLite.app --out-dir build/ci-deb [--fixes build/ci-deb/EncoreFixes.dylib] [--version 0.6.9]

With --fixes, the small iOS 15 fix library (scripts/build_fixes.py) goes into the package as usr/lib/encore-lite/15/EncoreFixes.dylib,
with shims/mobile/fixes.txt beside it in usr/share/encore-lite/15: the patcher adds it to the app that file names.
"""
import argparse
import hashlib
import io
import lzma
import sys
import tarfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TIME = 1797984000
RELEASED = '0.6.6'
ARCHS = ('iphoneos-arm', 'iphoneos-arm64', 'iphoneos-arm64e')
BASE = 'https://repo.px86.dev/debs/dev.px86.encore-lite_%s_%s.deb'


def read_ar(data):
    if not data.startswith(b'!<arch>\n'):
        raise ValueError('not an ar archive')
    entries, pos = [], 8
    while pos < len(data):
        header = data[pos:pos + 60]
        pos += 60
        name = header[:16].decode().strip().rstrip('/')
        size = int(header[48:58].decode().strip())
        body = data[pos:pos + size]
        pos += size + (size & 1)
        entries.append((name, body))
    return entries


def write_ar(entries):
    out = b'!<arch>\n'
    for name, body in entries:
        out += ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, TIME, 0, 0, '100644', len(body))).encode()
        out += body + b'\n' * (len(body) % 2)
    return out


def read_tar(data):
    entries = []
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:xz') as tar:
        for info in tar.getmembers():
            if info.isreg():
                entries.append([info.name, info.mode, False, tar.extractfile(info).read()])
            elif info.isdir():
                entries.append([info.name, info.mode, True, None])
            else:
                raise ValueError('unexpected %r in the package' % info.name)
    return entries


def write_tar(entries):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode='w', format=tarfile.GNU_FORMAT) as tar:
        for name, mode, isdir, body in entries:
            info = tarfile.TarInfo(name)
            info.mtime, info.uid, info.gid, info.uname, info.gname, info.mode = TIME, 0, 0, 'root', 'wheel', mode
            if isdir:
                info.type, info.size = tarfile.DIRTYPE, 0
                tar.addfile(info)
            else:
                info.type, info.size = tarfile.REGTYPE, len(body)
                tar.addfile(info, io.BytesIO(body))
    return lzma.compress(raw.getvalue(), preset=6)


def pack(args):
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    upstream = out_dir / ('upstream-%s_%s.deb' % (RELEASED, args.arch))
    if not upstream.is_file():
        url = BASE % (RELEASED, args.arch)
        print('downloading', url)
        with urllib.request.urlopen(url, timeout=600) as response:
            upstream.write_bytes(response.read())

    ar = dict(read_ar(upstream.read_bytes()))
    control = read_tar(ar['control.tar.xz'])
    data = read_tar(ar['data.tar.xz'])

    patcher_names = [name for name, _, _, _ in data if name == './usr/bin/encore-patch' or name.endswith('/usr/bin/encore-patch')]
    if len(patcher_names) != 1:
        raise SystemExit('cannot find usr/bin/encore-patch in the package: %r' % patcher_names)
    patcher_name = patcher_names[0]
    prefix = patcher_name[:-len('usr/bin/encore-patch')]
    app_dir = prefix + 'Applications/EncoreLite.app'
    app = Path(args.app)
    app_files = {app_dir + '/' + p.relative_to(app).as_posix(): p.read_bytes()
                 for p in sorted(app.rglob('*')) if p.is_file() and not p.name.startswith('._')}
    if not any(name == app_dir for name, _, _, _ in data):
        raise SystemExit('cannot find %s in the package' % app_dir)

    patcher = Path(args.patcher).read_bytes()
    seen = set()
    for entry in data:
        name, _, isdir, body = entry
        if name == patcher_name:
            entry[1], entry[3] = 0o755, patcher
        elif name in app_files:
            entry[1], entry[3] = (0o755 if name.endswith('/EncoreLite') else 0o644), app_files[name]
            seen.add(name)
    missing = set(app_files) - seen
    extra = {name for name, _, isdir, _ in data if name.startswith(app_dir + '/') and not isdir} - set(app_files)
    if missing or extra:
        raise SystemExit('control app in the package differs from the build: missing %s, extra %s'
                         % (sorted(missing), sorted(extra)))

    if args.fixes:
        fixes = Path(args.fixes).read_bytes()
        if fixes[:4] != b'\xcf\xfa\xed\xfe':
            raise SystemExit('%s is not a thin arm64 Mach-O file' % args.fixes)
        present = {name for name, _, _, _ in data}
        for name, mode, body in ((prefix + 'usr/lib/encore-lite/15/EncoreFixes.dylib', 0o755, fixes),
                                 (prefix + 'usr/share/encore-lite/15/fixes.txt', 0o644,
                                  (ROOT / 'shims/mobile/fixes.txt').read_bytes())):
            if name in present:
                raise SystemExit('the package already has %s' % name)
            data.append([name, mode, False, body])

    hashes = {name[2:]: hashlib.md5(body).hexdigest() for name, _, isdir, body in data if not isdir}
    found_md5 = False
    for entry in control:
        name, _, isdir, body = entry
        if isdir:
            continue
        if name == './control':
            text = body.decode()
            text = '\n'.join(('Version: ' + args.version) if line.startswith('Version: ') else line for line in text.splitlines()) + '\n'
            size = sum(len(body) for _, _, isdir, body in data if not isdir) // 1024
            text = '\n'.join(('Installed-Size: %d' % size) if line.startswith('Installed-Size: ') else line for line in text.splitlines()) + '\n'
            entry[3] = text.encode()
        elif name == './md5sums':
            found_md5 = True
            lines, listed = [], set()
            for line in body.decode().splitlines():
                digest, path = line.split(None, 1)
                path = path.strip()
                listed.add(path)
                lines.append('%s  %s' % (hashes.get(path, digest), path))
            for path in sorted(set(hashes) - listed):
                lines.append('%s  %s' % (hashes[path], path))
            entry[3] = ('\n'.join(lines) + '\n').encode()
    if not found_md5:
        raise SystemExit('control.tar.xz has no md5sums')

    out = out_dir / ('dev.px86.encore-lite_%s_%s.deb' % (args.version, args.arch))
    out.write_bytes(write_ar([('debian-binary', ar['debian-binary']),
                              ('control.tar.xz', write_tar(control)),
                              ('data.tar.xz', write_tar(data))]))
    print('%s: patcher %d bytes, app %d files, %.1f MB' % (out, len(patcher), len(app_files), out.stat().st_size / 1e6))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--arch', choices=ARCHS, required=True)
    parser.add_argument('--patcher', required=True, type=Path)
    parser.add_argument('--app', required=True, type=Path, help='the built EncoreLite.app folder')
    parser.add_argument('--fixes', type=Path, help='EncoreFixes.dylib from scripts/build_fixes.py')
    parser.add_argument('--out-dir', required=True, type=Path)
    parser.add_argument('--version', default='0.6.9')
    pack(parser.parse_args())


if __name__ == '__main__':
    main()
