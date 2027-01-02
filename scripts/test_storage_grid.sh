#!/bin/bash
# Run on the build Mac without installing an app or opening a photo library.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -f "$work/storage-grid-tests"; rmdir "$work"' EXIT
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -DENCORE_MOBILE \
    shims/extensions/CoalescedUpdates.swift shims/extensions/StorageGrid.swift \
    tests/mobile/StorageGridTests.swift tests/mobile/StorageGridRendering.swift \
    -o "$work/storage-grid-tests"
"$work/storage-grid-tests"
