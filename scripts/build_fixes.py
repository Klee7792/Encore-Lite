#!/usr/bin/env python3
"""Build EncoreFixes.dylib: the small iOS 15 library that holds one app's fix, as its own file.

  build_fixes.py [--out PATH]      default: build/ios15/19G71/fixes/EncoreFixes.dylib

shims/mobile/TabBarSizes.m is part of shims/mobile and goes into EncoreApps16.dylib when the whole library is built
(build_mobile.py --ios15). This builds just that file, so that a test package can carry the fix without rebuilding the
compatibility library. tweak/ios15/parts.py packs it and lists it in fixes.txt for the app it is for.
"""
import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ('shims/mobile/TabBarSizes.m',)
INSTALL_NAME = '/usr/lib/EncoreFixes.dylib'
DEFAULT = ROOT / 'build/ios15/19G71/fixes/EncoreFixes.dylib'


def build(out):
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['clang', '-target', 'arm64-apple-ios15.0', '-isysroot', sdk, '-mcpu=apple-a9', '-fobjc-arc',
                    '-O2', '-Wall', '-Werror', '-dynamiclib', '-install_name', INSTALL_NAME,
                    '-framework', 'UIKit', '-framework', 'Foundation',
                    *(str(ROOT / source) for source in SOURCES), '-o', str(out)], check=True)
    sys.path.insert(0, str(ROOT / 'scripts'))
    from apple_platform import target_platform
    target_platform(out, device=True, minimum=0x0f0000)
    subprocess.run(['strip', '-x', str(out)], check=True)
    subprocess.run(['ldid', '-S', str(out)], check=True)
    print('%s (%d bytes)' % (out, out.stat().st_size))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--out', type=Path, default=DEFAULT)
    build(parser.parse_args().out)


if __name__ == '__main__':
    main()
