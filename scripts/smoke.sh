#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin="$(swift build --show-bin-path)"
swiftc scripts/Fixture.swift -o .build/TabuleFixture
"$bin/Tabule" --check
"$bin/Tabule" --render
"$bin/Tabule" --test-previews
"$bin/Tabule" --smoke "$@"
