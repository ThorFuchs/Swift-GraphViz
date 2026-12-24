# Layout geometry for Swift consumers

`GraphvizEngine.layout(_:options:)` lets [Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/5) and other renderers draw a measured graph without parsing SVG. This package stays independent of them. The SVG and PDF API, its paint defaults and [GD05](https://github.com/ThorFuchs/Swift-GraphViz/issues/8) are unchanged.

## Status

| Work | State |
| --- | --- |
| [GV01 · Rust and C](https://github.com/ThorFuchs/Swift-GraphViz/issues/12) | Implemented. `gvz_layout` shares validation, engine precedence, serialization and warnings with `gvz_render`. |
| [GV02 · Swift](https://github.com/ThorFuchs/Swift-GraphViz/issues/13) | Implemented. `GraphvizLayoutResult` is public; the JSON is not. |
| [GV03 · Qualification](https://github.com/ThorFuchs/Swift-GraphViz/issues/14) | Qualified with a bridge built from source and with `bridge-v0.2.0`. |

The package uses `bridge-v0.2.0`, the first release with `gvz_layout`. It references the symbol only with a local bridge in `Artifacts/`, or while `releaseHasLayout` in `Package.swift` is true. Otherwise `GraphvizEngine.supportsLayout` is false and `layout` throws. [RELEASING.md](../RELEASING.md) covers rollout and rollback.

To build the bridge yourself:

```sh
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test --manifest-cache none
```

SwiftPM caches the manifest, so pass `--manifest-cache none` once after adding or removing `Artifacts/`.

## Contract

| Graphviz output | What the package does |
| --- | --- |
| Units and axes | Points, origin at the upper left of the bounding box, y down. Node sizes are converted from inches once. |
| Objects | Names, `id` attributes, parents and ports as written. Cluster endpoints (fdp) are told apart from nodes. |
| Routes | All sections with their control points and arrow tips, always from tail to head. |
| Edges | Compared with the parsed source by endpoints and number. fdp moves edges between clusters to the end; they return to source order. Extra, missing or redirected edges are errors. |
| Missing routes | The edge stays, without sections, and a warning names it. Invisible edges are marked. patchwork and `splines=none` set `routesEdges` to false instead. |
| Malformed data | Non-finite or oversized numbers, broken references, duplicate names and output over 16 MiB are errors. |

A drawing may be 16,384 points wide and high, a layout 100,000: geometry needs no canvas, but Graphviz writes only five significant digits, so larger coordinates would be off by several points. dot places random flowcharts with 1,000 nodes in 0.1 s and with 5,000 nodes in 0.5 s (Linux x86_64, release build, 2026-12-23); the second is 62,892 points high.

Not reported by Graphviz, and therefore not here: the size of edge labels, the boxes of cells in HTML-like labels, and expanded label escapes.

## Evidence

`LayoutTests` runs every engine on each of the 68 catalogue graphs with the graph's own `layout` attribute removed.

| Engine | Graphs | Visible edges with a route | Visible edges without | Invisible edges |
| --- | --- | --- | --- | --- |
| dot, neato, fdp, sfdp, twopi, circo, osage | 68 of 68 each | 1,448 each | 0 | 29 |
| patchwork | 68 of 68 | 0 | 1,448, by design | 29 |

Two known defects of dot with record ports remain: a flat edge to a field of a neighbour in the same rank, and an edge to a field nested in a flipped record. Both keep their edge and get a warning; see [known upstream issues](KNOWN-UPSTREAM-ISSUES.md).

200 mixed layout and SVG calls on concurrent tasks return identical results. 2,880 layouts and as many SVGs of twelve catalogue graphs in one process on Linux grew the resident memory from 32.9 to 33.0 MB after the first round.

[Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/main/Documentation/Profiles.md) is the first consumer: groups, ports, edge labels, cluster endpoints and constraints with all routing engines.

## In an empty package

[`Scripts/check-consumer.sh`](../Scripts/check-consumer.sh) builds an empty package with empty caches and runs [the same tests](../Scripts/Consumer/ConsumerTests.swift) on macOS and the iOS simulator. The **Consumer** workflow runs it in three modes:

| Mode | Package | Bridge | `layout` |
| --- | --- | --- | --- |
| `published` | newest release from GitHub | the asset it names | returns nodes, groups, ports, labels, loops and parallel edges; a missing route has a warning |
| `source` | current commit | built from source | same |
| `rollback` | current commit | `bridge-v0.1.0` | throws; `gvz_layout` isn't referenced; SVG, PDF and PNG work |

The log of each run names the commit, the bridge, its checksum and its slices. The notices of the bridge are in [THIRD-PARTY.md](../THIRD-PARTY.md).
