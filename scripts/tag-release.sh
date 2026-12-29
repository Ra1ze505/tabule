#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || {
    echo "Switch to a clean main branch first" >&2
    exit 1
}
git fetch origin main --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || {
    echo "Local main must match origin/main" >&2
    exit 1
}
tag="v$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
export UPDATE_REPOSITORY="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
python3 scripts/release.py preflight --tag "$tag"
git tag -a "$tag" -m "Tabule $tag"
git push origin "refs/tags/$tag"
