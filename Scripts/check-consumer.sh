#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds an empty package that uses Swift-GraphViz like an app, with empty caches, and tests it on macOS
# and, with IOS_SIMULATOR set to a simulator's UDID, on iOS. Nothing is published or changed.
#
#   Scripts/check-consumer.sh published [version]   the package and bridge from GitHub, by default the newest version
#   Scripts/check-consumer.sh rollback [bridge-vX.Y.Z checksum]
#                                                   the current commit, set back to an earlier bridge release
#   Scripts/check-consumer.sh source                the current commit with the bridge in Artifacts/
set -eu
mode=${1:-published}
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
url=https://github.com/ThorFuchs/Swift-GraphViz.git
work=$(mktemp -d "${TMPDIR:-/tmp}/graphviz-consumer.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
copy="$work/Swift-GraphViz"

case "$mode" in
  published)
    version=${2:-$(git ls-remote --tags --refs "$url" | sed -n 's#.*refs/tags/\([0-9]*\.[0-9]*\.[0-9]*\)$#\1#p' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)}
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$version" "$url" "$copy"
    dependency=".package(url: \"$url\", exact: \"$version\")" ;;
  rollback)
    git clone --quiet "$root" "$copy"
    cp "$copy/Package.swift" "$work/before"
    "$copy/Scripts/set-bridge-release.py" "${2:-bridge-v0.1.0}" "${3:-a825289276e444c549a8c95b9a8c70fb081ebb63db2579a17a4e6cdd3aa5346e}"
    if cmp -s "$copy/Package.swift" "$work/before"; then echo "The package already uses this bridge." >&2; exit 1; fi
    git -C "$copy" -c user.name=check -c user.email=check@localhost commit --quiet --all --message "Roll back the bridge"
    dependency=".package(url: \"file://$copy\", revision: \"$(git -C "$copy" rev-parse HEAD)\")" ;;
  source)
    [ -d "$root/Artifacts/CGraphVizBridge.xcframework" ] || { echo "Run Scripts/build-xcframework.sh first." >&2; exit 1; }
    git clone --quiet "$root" "$copy"
    cp -R "$root/Artifacts" "$copy/Artifacts"
    dependency=".package(path: \"$copy\")" ;;
  *) sed -n '3,/^set/s/^# \{0,1\}//p' "$0" >&2; exit 1 ;;
esac

if [ "$mode" = source ] || grep -q '^let releaseHasLayout = true$' "$copy/Package.swift"; then layout=1; else layout=''; fi
echo "Mode: $mode, commit $(git -C "$copy" rev-parse HEAD)"
if [ "$mode" = source ]; then
  (cd "$root/Artifacts/CGraphVizBridge.xcframework" && find . -name '*.a' -exec shasum -a 256 {} +)
else
  sed -n 's/^let \(bridge[RC][a-z]* = .*\)$/\1/p; s/^let \(releaseHasLayout = .*\)$/\1/p' "$copy/Package.swift"
fi

# Not inside the here-document: the sh of macOS removes the quotes there.
if [ -n "$layout" ]; then settings='.define("EXPECTS_LAYOUT")'; else settings=''; fi
consumer="$work/consumer"
mkdir -p "$consumer/Tests/ConsumerTests"
cp "$root/Scripts/Consumer/ConsumerTests.swift" "$consumer/Tests/ConsumerTests/"
cat > "$consumer/Package.swift" <<EOF
// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "GraphVizConsumer",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [$dependency],
    targets: [
        .testTarget(name: "ConsumerTests", dependencies: [.product(name: "GraphViz", package: "Swift-GraphViz")],
                    swiftSettings: [$settings]),
    ]
)
EOF
cd "$consumer"
swift test --scratch-path "$work/build" --cache-path "$work/cache" --manifest-cache none

# A bridge without the symbol must not be asked for it: every app would fail to link.
find "$work/build" -name '*.o' -exec nm -u {} + > "$work/symbols" 2> /dev/null || true
grep -q gvz_render "$work/symbols" || { echo "No reference to the bridge found; the check is broken." >&2; exit 1; }
if grep -q gvz_layout "$work/symbols"; then found=1; else found=''; fi
[ "$found" = "$layout" ] || { echo "gvz_layout referenced: '${found:-0}', expected: '${layout:-0}'" >&2; exit 1; }
echo "gvz_layout is referenced: ${found:-0}"

framework=$(find "$work/build" "$copy/Artifacts" -type d -name CGraphVizBridge.xcframework 2> /dev/null | head -n 1)
echo "Slices: $(find "$framework" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort | tr '\n' ' ')"

if [ -n "${IOS_SIMULATOR:-}" ]; then
  scheme=$(xcodebuild -list -json 2> /dev/null | python3 -c '
import json, sys
print(next(s for s in json.load(sys.stdin)["workspace"]["schemes"] if s.startswith("GraphVizConsumer")))')
  xcodebuild test -quiet -scheme "$scheme" -destination "platform=iOS Simulator,id=$IOS_SIMULATOR" \
    -derivedDataPath "$work/derived" -packageCachePath "$work/xcode-cache" \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
  echo "Passed on the iOS simulator."
fi
echo "Passed: $mode"
