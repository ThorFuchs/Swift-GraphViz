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
a package that calls the symbol would fail for every app.

To do the same by hand: create the release `bridge-vX.Y.Z` at `main`, run the
**Release bridge** workflow with `release: bridge-vX.Y.Z`, then run
`Scripts/set-bridge-release.py bridge-vX.Y.Z <checksum>` with the checksum from
the workflow summary, and verify `swift build` in a clean checkout.

## Roll back the bridge

Only a person starts a rollback. Every step before the merge can be undone.

1. Take the release and its checksum from the table below.
2. Try it without changing anything:

       Scripts/check-consumer.sh rollback bridge-vX.Y.Z <checksum>

   It switches a copy of the current commit, builds an empty package with empty
   caches and tests it. Without arguments it uses `bridge-v0.1.0`.
3. In a pull request, run `Scripts/set-bridge-release.py bridge-vX.Y.Z <checksum>`.
   It changes the release, the checksum and `releaseHasLayout` together.
4. Publish a patch version as described below. Never move or delete a
   published tag or asset: apps have pinned them.
5. Run `Scripts/check-consumer.sh published` and tell the users of `layout`:
   with `bridge-v0.1.0` it throws, while SVG, PDF and PNG keep working.
   Swift-Graph-Graphics needs `layout` for its trait `Graphviz`.

To go forward again, run the script with the newer release and publish another
patch version.

| Bridge | Checksum | `layout` | Package |
| --- | --- | --- | --- |
| `bridge-v0.1.0` | `a825289276e444c549a8c95b9a8c70fb081ebb63db2579a17a4e6cdd3aa5346e` | no | 0.1.0, 0.2.0 |
| `bridge-v0.2.0` | `32206ce71d7bb1e942303a3b7d9c35ca4579fe64ee9e8d0373c479bdaec3acbc` | yes | 0.3.0 |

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
4. Run the **Consumer** workflow. It uses the new version in an empty package on
   macOS and the iOS simulator. `Scripts/check-consumer.sh` does the same on a Mac.

On a Mac, `Scripts/publish-release.sh X.Y.Z` still does the same by hand: it
checks CI, the bridge asset's checksum against `Package.swift` and the
changelog entry, creates the annotated tag and the GitHub release, and builds
a new package that depends on exactly that version.
