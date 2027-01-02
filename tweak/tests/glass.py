#!/usr/bin/env python3
"""Liquid Glass: the numbers of shims/mobile/GlassRecipe.h beside Apple's (tests/mobile/glass.json, read from UIKit 27), and the compositor's shader compiles."""
import json
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROGRAM = """
#import "GlassRecipe.h"
#import <Metal/Metal.h>
int main(int argc, char **argv) { @autoreleasepool {
    NSArray *in = [NSJSONSerialization JSONObjectWithData:[NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile] options:0 error:nil];
    NSMutableArray *out = [NSMutableArray array];
    for (NSArray *s in in[0]) { const double c[3] = {[s[2][0] doubleValue], [s[2][1] doubleValue], [s[2][2] doubleValue]}; float r[12]; encoreTintMatrix(c, [s[0] boolValue], [s[1] boolValue], r);
        NSMutableArray *row = [NSMutableArray array]; for (int i = 0; i < 12; i++) [row addObject:@(r[i])]; [out addObject:row]; }
    for (NSArray *s in in[1]) [out addObject:encoreGlassInputs([s[1] boolValue], [s[0] boolValue], [s[2] doubleValue])];
    NSError *error; id<MTLDevice> gpu = MTLCreateSystemDefaultDevice(); MTLCompileOptions *o = [MTLCompileOptions new]; o.languageVersion = MTLLanguageVersion2_4;
    if (gpu && ![gpu newLibraryWithSource:[NSString stringWithContentsOfFile:@(argv[1]) encoding:NSUTF8StringEncoding error:nil] options:o error:&error]) { fprintf(stderr, "%s", error.description.UTF8String); return 1; }
    [NSFileHandle.fileHandleWithStandardOutput writeData:[NSJSONSerialization dataWithJSONObject:out options:0 error:nil]];
} }
"""


def main():
    known = json.loads((ROOT / 'tests/mobile/glass.json').read_text())
    with tempfile.TemporaryDirectory() as work:
        source = Path(work) / 'glass.m'
        source.write_text(PROGRAM)
        subprocess.run(['clang', '-fobjc-arc', '-w', '-I', ROOT / 'shims/mobile', '-framework', 'Foundation', '-framework', 'Metal', source, '-o', work + '/glass'], check=True)
        ours = json.loads(subprocess.run([work + '/glass', ROOT / 'tweak/glass/Glass.metal'], input=json.dumps([known['tints'], known['glass']]).encode(), capture_output=True, check=True).stdout)
    errors = []
    for (dark, clear, tint, apple), mine in zip(known['tints'], ours):
        for below in (.1, .4, .7, 1):           # as colors, over glass of these brightnesses
            shown = lambda m: [min(1.2, max(0, (m[4 * i] + m[4 * i + 1] + m[4 * i + 2]) * below + m[4 * i + 3])) for i in range(3)]
            errors.append(max(abs(a - b) for a, b in zip(shown(apple), shown(mine))) * 255)
    mean, worst = sum(errors) / len(errors), max(errors)
    assert mean < 2.5 and worst < 20, ('tints', mean, worst)
    wrong = []
    for (dark, clear, half, apple), mine in zip(known['glass'], ours[len(known['tints']):]):
        for name in ('InnerRefractionAmount', 'InnerRefractionHeight', 'BlurRadius', 'FaceColorMatrixWhite', 'FaceColorMatrixBlack', 'FaceColorMatrixSaturation', 'FaceColorMatrixMaxLumaSDR',
                     *(() if clear else ('OuterRefractionAmount', 'OuterRefractionHeight', 'BlurOpacity0', 'BlurOpacity1', 'BleedAmount', 'BleedOpacity', 'ShadowOpacity', 'RingShadowOpacity'))):
            if name == 'FaceColorMatrixMaxLumaSDR' and dark and half > 32: continue       # a Mac has .45 for the largest, iOS 27.3 has .35
            a, b = apple['input' + name], mine.get('input' + name, 1)
            if abs(a - b) > .0015 * max(1, abs(a)): wrong.append((dark, clear, half, name, a, b))
    for line in wrong: print('   ', *line)
    print('Glass: %d tints within %.1f of 255 levels (mean %.2f), %d pieces of glass, %d numbers differ' % (len(known['tints']), worst, mean, len(known['glass']), len(wrong)))
    return 1 if wrong else 0


def controls():
    """shims/controls27: nothing in it may take iOS 16 for granted (the library for iOS 15 is compiled as if for 16), or be newer than iOS 15 without a question."""
    folder = ROOT / 'shims/controls27'
    for path in sorted(folder.glob('*.m')):
        assert '@available(iOS 16' not in path.read_text(), path.name + ': use G16Since(16)'
    sdk = subprocess.run(['xcrun', '-sdk', 'iphoneos', '--show-sdk-path'], capture_output=True, text=True)
    if sdk.returncode: return print('Controls: no SDK of iOS, not compiled')
    wrong = []
    for path in sorted(folder.glob('*.m')):
        # A question the compiler knows, in place of ours.
        text = path.read_text().replace('G16Since(16)', '@available(iOS 16, *)')
        out = subprocess.run(['xcrun', '-sdk', 'iphoneos', 'clang', '-target', 'arm64-apple-ios15.0', '-fobjc-arc', '-fsyntax-only', '-Wno-everything', '-Wunguarded-availability',
                              '-Wunguarded-availability-new', '-I', folder, '-x', 'objective-c', '-'], input=text, capture_output=True, text=True, cwd=folder).stderr
        wrong += [path.name + ': ' + l.split(': ', 1)[1] for l in out.splitlines() if ' error: ' in l or ' warning: ' in l]
    for line in wrong: print('   ', line)
    print('Controls: %d files, %d newer than iOS 15 without a question' % (len(list(folder.glob('*.m'))), len(wrong)))
    return len(wrong)


if __name__ == '__main__':
    raise SystemExit(main() or (1 if controls() else 0))
