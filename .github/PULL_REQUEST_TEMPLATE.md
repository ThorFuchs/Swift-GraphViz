## Problem and change

<!-- What problem does this solve, and how? Link the issue if there is one. -->

## Validation

<!-- Commands you ran and their results. Note any check you couldn't run, such as simulator tests. -->

## Checklist

- [ ] Tests added or updated for behavioral changes (Swift and, for the bridge, Rust)
- [ ] `swift test` and `cargo test --manifest-path Rust/Cargo.toml --release` pass
- [ ] Public API is documented and `Scripts/build-docc.sh` passes
- [ ] Dependency changes: `Scripts/license-inventory.py --write` run and reviewed
- [ ] `CHANGELOG.md` updated for user-visible changes, with breaking changes called out
