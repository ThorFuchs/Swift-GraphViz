#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds Artifacts/CGraphVizBridge.xcframework from prelinked archives.
# Usage: Scripts/build-xcframework.sh [rust-target ...]   (default: every supported target)
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
# visionOS is a tier 3 Rust target without a prebuilt standard library, so it isn't built.
targets=${*:-"aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios"}
for target in $targets; do
  sh "$root/Scripts/build-artifact.sh" "$target"
done

artifacts="$root/.build/artifacts"
universal="$root/.build/universal"
rm -rf "$universal"
set --
# One library per platform variant; architectures of the same variant are merged with lipo.
for group in "macos:aarch64-apple-darwin x86_64-apple-darwin" "ios:aarch64-apple-ios" \
             "ios-simulator:aarch64-apple-ios-sim x86_64-apple-ios"; do
  name=${group%%:*}
  libraries=""
  for target in ${group#*:}; do
    case " $targets " in *" $target "*) libraries="$libraries $artifacts/$target/libgraphviz_bridge.a" ;; esac
  done
  [ -n "$libraries" ] || continue
  mkdir -p "$universal/$name"
  # shellcheck disable=SC2086
  xcrun lipo -create $libraries -output "$universal/$name/libgraphviz_bridge.a"
  set -- "$@" -library "$universal/$name/libgraphviz_bridge.a" -headers "$root/Rust/include"
done

output="$root/Artifacts/CGraphVizBridge.xcframework"
rm -rf "$output"
mkdir -p "$root/Artifacts"
xcodebuild -create-xcframework "$@" -output "$output" > /dev/null
echo "Created $output"
find "$output" -name '*.a' -exec ls -l {} + | awk '{ print $5, $NF }'
