# Swift-GraphViz

Graphviz for Swift on macOS and iOS: DOT graphs laid out by
[graphviz-pure](https://github.com/graphviz-pure/graphviz-pure), a Rust port of
Graphviz 16.1.0 linked into the app, and drawn as SVG.

- **All eight layout engines**: dot, neato, fdp, sfdp, twopi, circo, osage, patchwork.
- **No process, no network, no WebKit**: callable from any thread, typically in a millisecond.
- **Deterministic**: the same graph gives the same SVG on every platform.
- **Data, not code**: links, images, files and style sheets are rejected; the SVG
  refers only to itself.

```swift
import GraphViz

let drawing = try GraphvizEngine().svg("digraph { rankdir=LR; parse -> layout -> render }")
drawing.svg              // a standalone SVG
drawing.size             // in points
try drawing.pdf().data   // vector PDF with searchable text
try drawing.png().data   // PNG at 2x
```

PDF and PNG come from [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit),
also without WebKit; the two Rust bridges share an app because each exports
only its C API.

[`Examples/Catalog`](Examples/Catalog) holds 45 example graphs, a simple, an
advanced and a showcase graph for every layout engine and for clusters, shapes,
edge styles, HTML-like and record labels, ranks and ports.

## Installation

Add the package to `Package.swift`:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-GraphViz.git", from: "0.1.0"),
```

and the product `GraphViz` to your target. SwiftPM downloads the prebuilt
bridge from the GitHub release; no Rust toolchain is needed.

## Requirements

- Swift 6.4 tools and Xcode 27.2 or newer.
- macOS 15 or iOS 18. visionOS isn't supported yet: Rust has no prebuilt
  standard library for it.

## How it works

The Rust bridge (`Rust/`) parses the DOT with graphviz-pure's parser, checks
every attribute, lays the graph out and checks the SVG before returning it.
It is prelinked into an XCFramework that exports only its C API, so it can
share an app with other Rust libraries such as the Swift-VectorKit and
Swift-Typst bridges. See [RELEASING.md](RELEASING.md) for the bridge release.

When Graphviz can't route an edge and leaves it out, `GraphvizSVG.warnings`
names the missing edge. Known limitations of the bundled engine, such as text
measurement of non-ASCII characters, are listed with reproductions in
[Documentation/KNOWN-UPSTREAM-ISSUES.md](Documentation/KNOWN-UPSTREAM-ISSUES.md).

## License

Swift-GraphViz is licensed under [Apache-2.0](LICENSE). graphviz-pure, like
Graphviz, is licensed under the Eclipse Public License 2.0; its unmodified
source ships with the bridge in `Licenses/Source/graphviz-pure`. See
[NOTICE](NOTICE), [THIRD-PARTY.md](THIRD-PARTY.md) and [Licenses](Licenses).
