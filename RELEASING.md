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
2. Create the GitHub release `bridge-vX.Y.Z` (the tag can point at the commit
   that changes the bridge).
3. Run the **Release bridge** workflow with `release: bridge-vX.Y.Z`. It builds
   every Apple target, tests the asset and uploads it to the release.
4. Run `Scripts/set-bridge-release.py bridge-vX.Y.Z <checksum>` with the
   checksum from the workflow summary, commit, and verify `swift package resolve`
   in a clean checkout without `Artifacts/`.

## Package

1. Make sure CI passes on `main`, and the README requirements match the evidence.
2. Set the version and date in `CHANGELOG.md`.
3. Create an annotated version tag and a GitHub release with the changelog
   entry. The Swift Package Index rebuilds the documentation for the new tag.
