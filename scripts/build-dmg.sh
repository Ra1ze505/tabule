#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -c 'import sys; sys.version_info >= (3, 11) or sys.exit("Building the DMG requires Python 3.11 or later")'
env_dir="$PWD/.build/dmg-venv-$(python3 -c 'import sys; print(sys.implementation.cache_tag)')"
if [[ ! -x "$env_dir/bin/python3" ]]; then
    python3 -m venv "$env_dir"
fi
"$env_dir/bin/python3" -m pip install --disable-pip-version-check --require-hashes \
    --only-binary=:all: -r scripts/dmg/requirements.txt
"$env_dir/bin/python3" scripts/dmg/build.py "${1:-dist}"
