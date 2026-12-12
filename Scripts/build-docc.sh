#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build and validate the public documentation without external dependencies.
# Usage: Scripts/build-docc.sh [scratch-directory] [output-archive]
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
scratch=${1:-"$root/.build/docc-build"}
output=${2:-"$root/.build/GraphViz.doccarchive"}
mkdir -p "$scratch" "$(dirname -- "$output")"
scratch=$(CDPATH='' cd -- "$scratch" && pwd)
output="$(CDPATH='' cd -- "$(dirname -- "$output")" && pwd)/$(basename -- "$output")"
cd "$root"
swift package --scratch-path "$scratch" dump-symbol-graph --skip-synthesized-members
symbol=$(find "$scratch" -type f -name GraphViz.symbols.json -print -quit)
test -n "$symbol"
symbol_dir=$(dirname -- "$symbol")
# The module's own graph plus any extensions of other modules.
python3 Scripts/check-symbol-documentation.py "$symbol_dir" GraphViz
temp=$(mktemp -d "${TMPDIR:-/tmp}/swift-graphviz-docc.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT HUP INT TERM
cp "$symbol_dir"/GraphViz.symbols.json "$temp/"
find "$symbol_dir" -name 'GraphViz@*.symbols.json' -exec cp {} "$temp/" \;
xcrun docc convert Sources/GraphViz/GraphViz.docc --additional-symbol-graph-dir "$temp" \
  --fallback-display-name GraphViz --fallback-bundle-identifier io.github.thorfuchs.swift-graphviz \
  --fallback-bundle-version 1.0.0 --output-path "$output" --warnings-as-errors \
  --experimental-documentation-coverage --coverage-summary-level detailed
printf 'Documentation archive: %s\n' "$output"
