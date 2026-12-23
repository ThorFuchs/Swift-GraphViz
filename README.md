# Swift-GraphViz

[![Version](https://img.shields.io/github/v/tag/ThorFuchs/Swift-GraphViz?sort=semver&filter=%21bridge-%2A&label=version)](https://github.com/ThorFuchs/Swift-GraphViz/tags)
[![CI](https://github.com/ThorFuchs/Swift-GraphViz/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-GraphViz/actions/workflows/ci.yml)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%20%7C%20iOS%2018-lightgrey.svg)](#requirements)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

Graphviz for Swift on macOS and iOS: DOT graphs laid out by
[graphviz-pure](https://github.com/graphviz-pure/graphviz-pure), a Rust port of
Graphviz 16.1.0 linked into the app, and drawn as SVG.

- **Geometry for your own renderer**: `GraphvizEngine().layout(_:)` returns boxes, routes, arrow tips and label positions. It needs the next bridge release or [a local bridge](Documentation/LayoutPlan.md).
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

[`Examples/Catalog`](Examples/Catalog) holds 68 example graphs: a simple, an
advanced and a showcase graph for every layout engine and for clusters, shapes,
edge styles, HTML-like and record labels, ranks and ports, and 23 variations such
as state machines, class and entity diagrams, family trees and network maps.

## Installation

Add the package to `Package.swift`:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-GraphViz.git", from: "0.2.0"),
```

and the product `GraphViz` to your target. SwiftPM downloads the prebuilt
bridge from the GitHub release; no Rust toolchain is needed.

## Performance

Release build on the GitHub Actions `xcode-27` macOS runner (Xcode 27.2), measured
by `SWIFT_GRAPHVIZ_BENCHMARK=1 swift test -c release --filter RenderBenchmark`
(CI run of 2026-12-16 on `93415c3`; absolute times vary with hardware and load):

| Step | Time |
| --- | --- |
| First SVG (bridge, `dot`, flow graph) | 1.3 ms |
| SVG of a small graph per layout engine | 0.1–0.9 ms (`fdp` slowest) |
| SVG of 45 catalogue graphs | 96.6 ms in total |
| PDF of the flow graph (Swift-VectorKit) | 45.4 ms |
| PNG at 2x of the flow graph (Swift-VectorKit) | 6.2 ms |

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

## Security and limits

DOT can't run code, but Graphviz can refer to files and links: `URL`, `href`,
`image`, `shapefile`, `stylesheet` and their HTML-label variants are rejected
before layout, and font names are restricted. The SVG is checked to contain only
drawing elements. Sources are limited to 1,000,000 bytes, and nodes, edges and
layout work are bounded.

See the [security guide](Sources/GraphViz/GraphViz.docc/SecurityAndLimits.md)
for the details and their limits, and report vulnerabilities privately as
described in [SECURITY.md](SECURITY.md).

## Documentation

The DocC reference and guides are published on the [Swift Package
Index](https://swiftpackageindex.com/ThorFuchs/Swift-GraphViz). Run
`Scripts/build-docc.sh` to validate and build them locally.

## Related projects

Swift-GraphViz is one engine of the Swift diagram family.
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) puts it and the
other engines behind one API, and
[Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery)
shows them side by side.

| Package | What it is |
| --- | --- |
| [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) | One API for every engine below: a registry that finds the engine by fence or file extension, shared request, artwork and error types, and the adapters. Apps that show more than one kind of diagram depend on this. |
| [Swift-Mermaid](https://github.com/ThorFuchs/Swift-Mermaid) | Mermaid diagrams (flowcharts, sequence, class, state, Gantt and more), drawn by bundled Mermaid in offscreen WebKit. |
| [Swift-PlantUML](https://github.com/ThorFuchs/Swift-PlantUML) | PlantUML diagrams, drawn by PlantUML's JavaScript build in JavaScriptCore with Graphviz from Swift-GraphViz. |
| [Swift-Vega-Lite](https://github.com/ThorFuchs/Swift-Vega-Lite) | Vega-Lite charts from JSON, drawn in JavaScriptCore. |
| [Swift-ECharts](https://github.com/ThorFuchs/Swift-ECharts) | Apache ECharts charts from JSON, drawn in JavaScriptCore. |
| [Swift-AntV](https://github.com/ThorFuchs/Swift-AntV) | AntV G2 charts from JSON, drawn in JavaScriptCore. |
| [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit) | SVG to vector PDF and PNG without WebKit; the shared rendering core of the engines. |
| [Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery) | A macOS demo app with every engine's examples side by side and a playground. |

## Contributing and support

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, ask
questions and report bugs as described in [SUPPORT.md](SUPPORT.md), and report
vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Everyone
taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Swift-GraphViz is licensed under [Apache-2.0](LICENSE). graphviz-pure, like
Graphviz, is licensed under the Eclipse Public License 2.0; its unmodified
source ships with the bridge in `Licenses/Source/graphviz-pure`. See
[NOTICE](NOTICE), [THIRD-PARTY.md](THIRD-PARTY.md) and [Licenses](Licenses).
