#!/bin/bash
# build.sh OUT VERSION [IOS]: the compositor's half of Liquid Glass, for both kinds of chip
set -euo pipefail; cd "$(dirname "$0")"; out=$1; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
python3 - > "$work/Shader.c" <<'P'
source = open('Glass.metal', 'rb').read()
print('const char EncoreGlassShader[] = {' + ','.join(map(str, source + b'\0')) + '};')
P
for arch in arm64 arm64e; do
  flags=(); [ $arch = arm64e ] && flags=(-fno-ptrauth-objc-class-ro)
  xcrun -sdk iphoneos clang -target $arch-apple-ios15.0 -fobjc-arc ${flags[@]+"${flags[@]}"} -O2 -Wall -Werror -Wno-missing-field-initializers -fvisibility=hidden "-DENCORE_VERSION=\"$2\"" ${ENCORE_GLASS_TIMES:+-DENCORE_GLASS_TIMES} \
    -framework Foundation -framework Metal -dynamiclib -Wl,-dead_strip -install_name @rpath/EncoreGlass.dylib EncoreGlass.m Symbols.c "$work/Shader.c" -o "$work/$arch"
  strip -x "$work/$arch"
done
mkdir -p "$(dirname "$out")"; lipo -create "$work/arm64" "$work/arm64e" -output "$out"; ldid -S "$out"
