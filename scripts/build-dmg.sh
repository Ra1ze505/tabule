#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
env_dir="$PWD/.build/dmg-venv"
if [[ ! -x "$env_dir/bin/python3" ]]; then
    /usr/bin/python3 -m venv "$env_dir"
fi
"$env_dir/bin/python3" -m pip install --disable-pip-version-check --require-hashes \
    --only-binary=:all: -r scripts/dmg/requirements.txt
"$env_dir/bin/python3" scripts/dmg/build.py "${1:-dist}"
