#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Publishes a bridge release from the current main and points Package.swift at it.
# Run it on a Mac with Xcode, GitHub CLI (gh, logged in with write access) and python3.
#
#   Scripts/publish-bridge-release.sh bridge-v0.1.0
#
# Steps, each checked before the next:
#  1. main is checked out, clean and identical to origin/main, and CI passed on it.
#  2. Creates the GitHub release (and its tag) at that commit, unless it exists.
#  3. Runs the "Release bridge" workflow with the release name and waits for it.
#  4. Downloads the uploaded asset and checks its checksum against the workflow's.
#  5. Runs Scripts/set-bridge-release.py on a branch and verifies, in a clean copy
#     without Artifacts/, that SwiftPM downloads the asset and the package builds.
#  6. Pushes the branch and opens a pull request. Merge it to finish.
set -eu
release=${1:?"Usage: Scripts/publish-bridge-release.sh bridge-vX.Y.Z"}
case "$release" in
  bridge-v[0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "The release name must look like bridge-v0.1.0" >&2; exit 1 ;;
esac
repo=ThorFuchs/Swift-GraphViz
asset=CGraphVizBridge.xcframework.zip
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
step() { printf '\n==> %s\n' "$1"; }

step "1/6 Checking main and its CI"
gh auth status > /dev/null
[ "$(git branch --show-current)" = main ] || { echo "Check out main first." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "The working tree has changes." >&2; exit 1; }
git fetch --quiet origin main
commit=$(git rev-parse HEAD)
[ "$commit" = "$(git rev-parse origin/main)" ] || { echo "main differs from origin/main; pull or push first." >&2; exit 1; }
ci=$(gh run list --repo "$repo" --workflow ci.yml --commit "$commit" --limit 1 --json conclusion --jq '.[0].conclusion // "none"')
[ "$ci" = success ] || { echo "CI on $commit is '$ci', not success. Wait for it or fix it first." >&2; exit 1; }
echo "main is at $commit and CI passed."

step "2/6 Creating the release $release"
if gh release view "$release" --repo "$repo" > /dev/null 2>&1; then
  echo "The release exists; reusing it."
else
  gh release create "$release" --repo "$repo" --target "$commit" --title "Bridge ${release#bridge-}" \
    --notes "Prebuilt Rust bridge (CGraphVizBridge.xcframework) for Swift-GraphViz, built by the Release bridge workflow from $commit. Package.swift references this asset by URL and checksum."
fi

step "3/6 Building and uploading the asset"
started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
gh workflow run release-bridge.yml --repo "$repo" --ref main -f release="$release"
run=""
while [ -z "$run" ]; do
  sleep 5
  run=$(gh run list --repo "$repo" --workflow release-bridge.yml --event workflow_dispatch --limit 5 \
    --json databaseId,createdAt --jq "map(select(.createdAt >= \"$started\")) | .[0].databaseId // empty")
done
echo "Workflow run $run (about 15 minutes):"
gh run watch "$run" --repo "$repo" --exit-status --interval 30

step "4/6 Checking the uploaded asset"
work=$(mktemp -d "${TMPDIR:-/tmp}/graphviz-release.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
gh run download "$run" --repo "$repo" --name CGraphVizBridge --dir "$work/workflow"
expected=$(tr -d '[:space:]' < "$work/workflow/$asset.sha256")
gh release download "$release" --repo "$repo" --pattern "$asset" --dir "$work/release"
checksum=$(swift package compute-checksum "$work/release/$asset")
[ "$checksum" = "$expected" ] || { echo "The release asset's checksum $checksum differs from the workflow's $expected." >&2; exit 1; }
echo "Checksum: $checksum"

step "5/6 Pointing Package.swift at the release"
branch="release/$release"
git switch --quiet -c "$branch"
python3 Scripts/set-bridge-release.py "$release" "$checksum"
git commit --quiet -am "Use the bridge release $release" -m "Checksum $checksum, built by workflow run $run."
# The committed tree has no Artifacts/, so SwiftPM must download and verify the asset.
mkdir "$work/clean"
git archive HEAD | tar -x -C "$work/clean"
if ! (cd "$work/clean" && swift build --scratch-path "$work/build"); then
  git switch --quiet main
  git branch -D "$branch"
  echo "The package doesn't build against the release asset; nothing was pushed." >&2
  exit 1
fi
echo "A clean checkout resolves the asset and builds."

step "6/6 Opening the pull request"
git push --quiet -u origin "$branch"
gh pr create --repo "$repo" --base main --head "$branch" --title "Use the bridge release $release" \
  --body "Points Package.swift at the $release asset (checksum \`$checksum\`, workflow run $run). Verified: a clean checkout without Artifacts/ downloads the asset and builds."
git switch --quiet main
printf '\nDone. Merge the pull request above; then apps resolve the bridge from the release.\n'
