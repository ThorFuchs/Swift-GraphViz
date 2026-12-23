# Releasing

Swift-GraphViz has two release artifacts: the Swift package (a version tag,
such as `0.1.0`) and the prebuilt Rust bridge (a release named `bridge-v…`,
whose asset `Package.swift` references by URL and checksum).

## Bridge

1. Update the Rust code or dependencies, then run
   `Scripts/license-inventory.py --write` and review `THIRD-PARTY.md`.
   For a graphviz-pure update, replace the archives in
   `Licenses/Source/graphviz-pure` with the new version's (`Scripts/license-inventory.py
   --write` copies them from Cargo's cache after `cargo fetch`).
2. Merge the change to `main` and wait for CI to pass there.
3. On a Mac with Xcode and the GitHub CLI, on an up-to-date `main`, run

       Scripts/publish-bridge-release.sh bridge-vX.Y.Z

   It creates the release at `main`, runs the **Release bridge** workflow,
   which builds every Apple target, tests the asset and uploads it, checks the
   uploaded asset's checksum, points `Package.swift` at it with
   `Scripts/set-bridge-release.py`, verifies that a clean checkout without
   `Artifacts/` downloads the asset and builds, and opens a pull request.
4. Merge that pull request.

`Scripts/set-bridge-release.py` also sets `releaseHasLayout`, which turns on
`GraphvizEngine.layout`. `bridge-v0.1.0` has no `gvz_layout`; linking it from
a package that calls the symbol would fail for every app. To roll back, run
the script with the previous release and checksum and publish a patch version:
`layout` then throws, and SVG, PDF and PNG keep working.

To do the same by hand: create the release `bridge-vX.Y.Z` at `main`, run the
**Release bridge** workflow with `release: bridge-vX.Y.Z`, then run
`Scripts/set-bridge-release.py bridge-vX.Y.Z <checksum>` with the checksum from
the workflow summary, and verify `swift build` in a clean checkout.

## Package

1. Make sure `Package.swift` points at the bridge release and the README
   requirements match the evidence.
2. In a pull request, set the version and date in `CHANGELOG.md`
   (`## X.Y.Z — YYYY-MM-DD`), `CITATION.cff` and the README's `from:` version.
3. Set `VERSION` to the new version in the same pull request and merge it
   once CI passes. On the push to `main`, `.github/workflows/release.yml`
   creates the version tag on the merge commit and a GitHub release whose
   notes are the changelog entry.
   The Swift Package Index rebuilds the documentation for the new tag.

On a Mac, `Scripts/publish-release.sh X.Y.Z` still does the same by hand: it
checks CI, the bridge asset's checksum against `Package.swift` and the
changelog entry, creates the annotated tag and the GitHub release, and builds
a new package that depends on exactly that version.
