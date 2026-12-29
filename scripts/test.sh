#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
developer="$(xcode-select -p)/Library/Developer"
if [[ -f "$developer/usr/lib/lib_TestingInterop.dylib" ]]; then
    # Standalone Command Line Tools keep Swift Testing outside the SDK.
    swift test -Xswiftc "-F$developer/Frameworks" -Xlinker "-F$developer/Frameworks" \
        -Xlinker -rpath -Xlinker "$developer/Frameworks" \
        -Xlinker -rpath -Xlinker "$developer/usr/lib"
else
    swift test
fi

python3 scripts/test_release.py
