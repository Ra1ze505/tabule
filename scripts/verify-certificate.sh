#!/bin/bash
# Keep the self-signed identity stable across builds on both architectures.
set -euo pipefail
app="${1:?Expected a path to Tabule.app}"
: "${TABULE_CERT_SHA256:?Missing certificate fingerprint}"
[[ "$TABULE_CERT_SHA256" =~ ^[[:xdigit:]]{64}$ ]] || { echo "Invalid SHA-256 fingerprint" >&2; exit 1; }
fingerprint="$(printf %s "$TABULE_CERT_SHA256" | tr '[:upper:]' '[:lower:]')"
tmp="$(mktemp -d)"
trap 'rm -f "$tmp"/leaf-*; rmdir "$tmp"' EXIT
for arch in arm64 x86_64; do
    prefix="$tmp/leaf-$arch-"
    codesign -d --arch "$arch" --extract-certificates="$prefix" "$app"
    cert="${prefix}0"
    if [[ ! -s "$cert" ]] || [[ "$(shasum -a 256 "$cert" | awk '{print $1}')" != "$fingerprint" ]]; then
        echo "Unexpected signing certificate for $arch" >&2
        exit 1
    fi
    # macOS renders the certificate reference in its requirement as a SHA-1 hash.
    hash="$(shasum -a 1 "$cert" | awk '{print $1}')"
    expected="identifier \"app.tabule.switcher\" and certificate root = H\"$hash\""
    requirement="$(codesign -d --arch "$arch" -r- "$app")"
    if [[ "$requirement" != "designated => $expected" ]]; then
        echo "Unexpected designated requirement for $arch: $requirement" >&2
        exit 1
    fi
done
