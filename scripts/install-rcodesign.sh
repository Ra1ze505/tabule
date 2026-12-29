#!/bin/bash
# Pin the signer used on the two macOS release runners before giving it a key.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -m)" in
    arm64)
        arch=aarch64
        sha=d1a532150adaf90048260d76359261aa716abafc45c53c5dc18845029184334a
        ;;
    x86_64)
        arch=x86_64
        sha=14ef11bedd51a8d95eafd767939ae96d5900e5a61511bef75bb21db6e7c74140
        ;;
    *) echo "Unsupported macOS runner architecture" >&2; exit 1 ;;
esac
version=0.29.0
name="apple-codesign-$version-$arch-apple-darwin"
mkdir -p .build/sign-tools
cd .build/sign-tools
curl -fsSL --retry 4 --retry-all-errors --max-time 120 \
    "https://github.com/indygreg/apple-platform-rs/releases/download/apple-codesign/$version/$name.tar.gz" \
    -o signer.tar.gz
echo "$sha  signer.tar.gz" | shasum -a 256 -c -
tar -xzf signer.tar.gz --strip-components=1 "$name/rcodesign"
./rcodesign --version
