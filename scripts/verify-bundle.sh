#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="${1:-dist}"
: "${UPDATE_REPOSITORY:?Expected owner/repository}"
tmp="$(mktemp -d "$PWD/.build/verify.XXXXXX")"
ditto -x -k "$dir/Tabule.zip" "$tmp"
app="$tmp/Tabule.app"
plist="$app/Contents/Info.plist"
main="$app/Contents/MacOS/Tabule"
framework="$app/Contents/Frameworks/Sparkle.framework"
codesign --verify --deep --strict "$app"
if [[ -n "${TABULE_CERT_SHA256:-}" ]]; then ./scripts/verify-certificate.sh "$app"; fi
for binary in "$main" "$framework/Sparkle"; do
    lipo "$binary" -verify_arch arm64 x86_64
done
cmp "$main" "$dir/Tabule.app/Contents/MacOS/Tabule"
test -x "$framework/Versions/B/Autoupdate"
test -s "$app/Contents/Resources/Sparkle-LICENSE.txt"
test -s "$app/Contents/Resources/LICENSE.txt"
for file in Resources/*.lproj/*.strings; do
    cmp "$file" "$app/Contents/$file"
done
for field in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion SUPublicEDKey LSMinimumSystemVersion; do
    [[ "$(plutil -extract "$field" raw "$plist")" == "$(plutil -extract "$field" raw Resources/Info.plist)" ]]
done
for field in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
    [[ "$(plutil -extract "$field" raw "$plist")" == true ]]
done
[[ "$(plutil -extract SUFeedURL raw "$plist")" == "https://github.com/$UPDATE_REPOSITORY/releases/latest/download/appcast.xml" ]]
"$main" --check
