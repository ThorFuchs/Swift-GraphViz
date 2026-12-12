#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds the release asset: the XCFramework for every supported Apple target,
# with the license inventory inside, zipped with fixed timestamps.
# Prints the SwiftPM checksum for Scripts/set-bridge-release.py.
# Usage: Scripts/make-release-asset.sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
PYTHONDONTWRITEBYTECODE=1 python3 Scripts/license-inventory.py --check
sh Scripts/build-xcframework.sh

framework=Artifacts/CGraphVizBridge.xcframework
mkdir -p "$framework/Licenses"
cp LICENSE THIRD-PARTY.md "$framework/Licenses/"
cp -R Licenses/. "$framework/Licenses/"
# Fixed timestamps and sorted entries make the archive depend only on its content.
find "$framework" -exec touch -h -t 202601010000 {} +
asset=Artifacts/CGraphVizBridge.xcframework.zip
rm -f "$asset"
(cd Artifacts && find CGraphVizBridge.xcframework | LC_ALL=C sort | zip -q -X -D -@ CGraphVizBridge.xcframework.zip)
checksum=$(swift package compute-checksum "$asset")
echo "$checksum" > Artifacts/CGraphVizBridge.xcframework.zip.sha256
printf 'Asset: %s (%s bytes)\nChecksum: %s\n' "$asset" "$(wc -c < "$asset" | tr -d ' ')" "$checksum"
