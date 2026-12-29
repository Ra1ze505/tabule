#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Local builds are isolated from the public update channel by default.
out="${OUTPUT_DIR:-$PWD/dist}"
repo="${UPDATE_REPOSITORY:-}"
if [[ -n "$repo" && ! "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]; then
    echo "Expected UPDATE_REPOSITORY=owner/repo" >&2
    exit 1
fi

mkdir -p "$out" .build
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
bundle="$stage/Tabule.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"

binaries=()
for arch in arm64 x86_64; do
    target="$arch-apple-macosx14.0"
    swift build -c release --product Tabule --triple "$target" -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
    bin="$(swift build -c release --triple "$target" --show-bin-path)"
    binaries+=("$bin/Tabule")
done
lipo -create "${binaries[@]}" -output "$contents/MacOS/Tabule"
lipo "$contents/MacOS/Tabule" -verify_arch arm64 x86_64

artifact=(.build/artifacts/*/Sparkle)
framework="$contents/Frameworks/Sparkle.framework"
ditto "${artifact[0]}/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
install -m 644 "${artifact[0]}/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
install -m 644 LICENSE "$contents/Resources/LICENSE.txt"
install -m 644 Resources/Info.plist "$contents/Info.plist"
if [[ -n "$repo" ]]; then
    plutil -insert SUFeedURL -string "https://github.com/$repo/releases/latest/download/appcast.xml" "$contents/Info.plist"
fi
swift scripts/Icon.swift "$stage/Tabule.iconset"
iconutil --convert icns "$stage/Tabule.iconset" --output "$contents/Resources/Tabule.icns"
plutil -lint "$contents/Info.plist"

identity="${CODE_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
    signing=(--timestamp=none)
else
    signing=(--options runtime --timestamp)
fi
sign_component() {
    codesign --force --sign "$identity" "${signing[@]}" "$1"
}
# Sign from inside out so library validation and Sparkle's helpers use the same team.
version="$framework/Versions/B"
for helper in "$version"/XPCServices/*.xpc "$version"/Autoupdate "$version"/Updater.app "$framework" "$bundle"; do
    sign_component "$helper"
done
codesign --verify --deep --strict --verbose=2 "$bundle"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    [[ "$identity" != "-" ]] || { echo "Notarization requires CODE_SIGN_IDENTITY" >&2; exit 1; }
    ditto -c -k --keepParent "$bundle" "$stage/notary.zip"
    xcrun notarytool submit "$stage/notary.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$bundle"
    xcrun stapler validate "$bundle"
fi
ditto -c -k --keepParent "$bundle" "$stage/Tabule.zip"
if [[ -e "$out/Tabule.app" ]]; then mv "$out/Tabule.app" "$stage/previous"; fi
mv "$bundle" "$out/Tabule.app"
mv "$stage/Tabule.zip" "$out/Tabule.zip"
echo "$out/Tabule.app"
