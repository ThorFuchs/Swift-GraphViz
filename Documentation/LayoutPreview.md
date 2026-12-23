# Testing the geometry preview

This development branch adds a Rust json0 path and a Swift wire decoder. Build the matching local XCFramework first. The released bridge has no layout symbol.

```sh
cargo test --manifest-path Rust/Cargo.toml --locked --release
cargo clippy --manifest-path Rust/Cargo.toml --locked --release -- -D warnings
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test
swift test -Xswiftc -DGRAPHVIZ_LAYOUT_PREVIEW --filter layoutPreview
```

The opt-in test exercises the C round trip. Default builds test decoding and remain compatible with the existing binary. The internal preview checks the transfer size, graph bounds and object references. It retains wire coordinates. The C preview applies a transfer cap after generation and leaves dimension checks to Swift.

Before exposing a public API, complete [the plan](LayoutPlan.md). In particular, validate individual coordinate values and dimensions, normalize units, reconcile visible edges against the input, preserve diagnostic locations, test all catalog entries and qualify the binary rollout. Never draw unchecked wire values.
