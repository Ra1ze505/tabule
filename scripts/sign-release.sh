#!/bin/bash
# Re-sign the staged app after compilation, with no build tools running while
# the signing files are on disk. Sparkle signs the resulting ZIP separately.
set -euo pipefail
cd "$(dirname "$0")/.."
dir="${1:-dist}"
: "${TABULE_SIGNING_P12_BASE64:?Missing Tabule signing certificate}"
: "${TABULE_SIGNING_PASSWORD:?Missing Tabule signing password}"
: "${TABULE_CERT_SHA256:?Missing pinned Tabule signing fingerprint}"

sign_release_app() (
    local work
    work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/tabule-sign.XXXXXXXX")"
    trap 'rm -f "$work/key.p12" "$work/password"; rmdir "$work"' EXIT
    (umask 077
        printf %s "$TABULE_SIGNING_P12_BASE64" | /usr/bin/base64 -D > "$work/key.p12"
        printf %s "$TABULE_SIGNING_PASSWORD" > "$work/password"
    )
    unset TABULE_SIGNING_P12_BASE64 TABULE_SIGNING_PASSWORD
    .build/sign-tools/rcodesign sign --p12-file "$work/key.p12" \
        --p12-password-file "$work/password" --timestamp-url none "$dir/Tabule.app"
)
sign_release_app
unset TABULE_SIGNING_P12_BASE64 TABULE_SIGNING_PASSWORD
codesign --verify --deep --strict "$dir/Tabule.app"
./scripts/verify-certificate.sh "$dir/Tabule.app"
ditto -c -k --keepParent "$dir/Tabule.app" "$dir/Tabule-signed.zip"
mv "$dir/Tabule-signed.zip" "$dir/Tabule.zip"
