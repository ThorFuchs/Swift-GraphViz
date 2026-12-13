#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Publishes a package version from the current main, after the bridge release.
# Run it on a Mac with Xcode, GitHub CLI (gh, logged in with write access) and python3.
#
#   Scripts/publish-release.sh 0.1.0
#
# Steps, each checked before the next:
#  1. main is checked out, clean and identical to origin/main, and CI passed on it.
#  2. Package.swift points at a published bridge release whose asset has the
#     checksum in Package.swift, and CHANGELOG.md has a dated entry for the version.
#  3. Creates and pushes the annotated tag and the GitHub release with the
#     changelog entry as notes.
#  4. Verifies that a new package depending on exactly this version resolves the
#     tag, downloads the bridge asset and builds.
set -eu
version=${1:?"Usage: Scripts/publish-release.sh X.Y.Z"}
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "The version must look like 0.1.0" >&2; exit 1 ;;
esac
repo=ThorFuchs/Swift-GraphViz
asset=CGraphVizBridge.xcframework.zip
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
step() { printf '\n==> %s\n' "$1"; }

step "1/4 Checking main and its CI"
gh auth status > /dev/null
[ "$(git branch --show-current)" = main ] || { echo "Check out main first." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "The working tree has changes." >&2; exit 1; }
git fetch --quiet --tags origin main
commit=$(git rev-parse HEAD)
[ "$commit" = "$(git rev-parse origin/main)" ] || { echo "main differs from origin/main; pull or push first." >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/$version" > /dev/null; then
  echo "The tag $version exists already." >&2; exit 1
fi
ci=$(gh run list --repo "$repo" --workflow ci.yml --commit "$commit" --limit 1 --json conclusion --jq '.[0].conclusion // "none"')
[ "$ci" = success ] || { echo "CI on $commit is '$ci', not success. Wait for it or fix it first." >&2; exit 1; }
echo "main is at $commit and CI passed."

step "2/4 Checking the bridge release and the changelog"
release=$(sed -n 's/^let bridgeRelease = "\(.*\)"$/\1/p' Package.swift)
checksum=$(sed -n 's/^let bridgeChecksum = "\(.*\)"$/\1/p' Package.swift)
case "$checksum" in
  ""|0000000000000000000000000000000000000000000000000000000000000000)
    echo "Package.swift has no bridge checksum; run Scripts/publish-bridge-release.sh and merge its pull request first." >&2; exit 1 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/graphviz-release.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
gh release download "$release" --repo "$repo" --pattern "$asset" --dir "$work/release"
actual=$(swift package compute-checksum "$work/release/$asset")
[ "$actual" = "$checksum" ] || { echo "The $release asset's checksum $actual differs from Package.swift's $checksum." >&2; exit 1; }
echo "Bridge $release matches Package.swift ($checksum)."
notes="$work/notes.md"
awk -v v="$version" '
  index($0, "## " v " ") == 1 { found = 1; next }
  found && /^## / { exit }
  found { print }
' CHANGELOG.md > "$notes"
if ! grep -q "^## $version — [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\$" CHANGELOG.md || [ ! -s "$notes" ]; then
  echo "CHANGELOG.md needs a dated entry '## $version — YYYY-MM-DD'." >&2; exit 1
fi
echo "Changelog entry for $version found."

step "3/4 Tagging and creating the release $version"
git tag -a "$version" -m "Swift-GraphViz $version" "$commit"
git push --quiet origin "refs/tags/$version"
gh release create "$version" --repo "$repo" --verify-tag --title "$version" --notes-file "$notes"
echo "Release $version created at $commit."

step "4/4 Building a new package that depends on $version"
mkdir -p "$work/consumer/Sources/Consumer"
cat > "$work/consumer/Package.swift" <<EOF
// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Consumer",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(url: "https://github.com/$repo.git", exact: "$version")],
    targets: [.executableTarget(name: "Consumer", dependencies: [.product(name: "GraphViz", package: "Swift-GraphViz")])]
)
EOF
cat > "$work/consumer/Sources/Consumer/main.swift" <<'EOF'
import GraphViz

let drawing = try GraphvizEngine().svg("digraph { a -> b }")
let pdf = try drawing.pdf().data
precondition(drawing.svg.hasPrefix("<svg") && pdf.starts(with: Array("%PDF".utf8)))
print("GraphViz renders SVG and PDF:", drawing.size)
EOF
(cd "$work/consumer" && swift run --scratch-path "$work/build" Consumer)
printf '\nDone. Swift-GraphViz %s is released.\n' "$version"
