# Changelog

## 0.3.0 — 2026-12-23

- `GraphvizEngine.layout(_:options:)` returns the geometry of a graph instead
  of a drawing: node boxes, record fields, clusters, every edge with its
  route, arrow tips and label positions, in points with the origin at the
  upper left. All eight engines share the input rules and limits of `svg`, but
  a layout may be 100,000 points wide and high instead of 16,384. It
  comes with the bridge `bridge-v0.2.0`; with an older one,
  `GraphvizEngine.supportsLayout` is `false` and `layout` throws.
- The example catalogue grows from 45 to 68 graphs. After its three tiers a
  type can list variations, entries without a `tier` key; 23 of them cover
  further forms of the Graphviz gallery, all original.

## 0.2.0 — 2026-12-21

- The package depends on
  [Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit) 0.2 or
  later and links its `DiagramKit` product, the shared base of the engine
  portfolio. Swift-Diagram-Engine registers Graphviz on top of it. Rendering
  and the public API are unchanged; the bridge stays `bridge-v0.1.0`.
- CI measures release rendering time, and the README publishes the numbers.
- The README and repository files complete the engine package contract.
- Releases are tagged from `VERSION` by `.github/workflows/release.yml`.

## 0.1.0 — 2026-12-14

- Requires macOS 15 and iOS 18 or later, the platform floor shared by every
  package in the engine portfolio.
- `GraphvizEngine` lays out DOT graphs with graphviz-pure 1.2.0, a Rust port of
  Graphviz 16.1.0, with all eight layout engines, and returns a standalone,
  deterministic SVG with its size and Graphviz's warnings.
- Links, images, files and style sheets are rejected before layout, font names
  are checked, Graphviz's server switch keeps files closed, and the SVG is
  checked to contain only drawing elements.
- Limits on source length, nodes, edges, layout iterations and drawing size.
- Errors carry 1-based lines and UTF-16 columns.
- `GraphvizSVG.pdf(renderer:)` and `png(scale:renderer:)` draw the graph as
  vector PDF and PNG with Swift-VectorKit 0.1.0, at the drawing's size in points.
- The Rust bridge ships as an XCFramework prelinked to export only its C API,
  with the license inventory and the graphviz-pure source archives inside.
- An example catalogue in `Examples/Catalog`: 45 original DOT graphs, a simple,
  an advanced and a showcase example for each of the eight layout engines and
  seven DOT features, with a `catalog.json` manifest that Swift-Diagram-Gallery
  copies. Swift and Rust tests render every example without warnings.
- An edge Graphviz can't route and leaves out of the SVG is no longer missing
  silently: `GraphvizSVG.warnings` names it ("the edge c -> a:x could not be
  drawn and is missing from the SVG"). The bridge compares the graph's edges
  with the edges in the SVG; invisible edges aren't reported.
- `Documentation/KNOWN-UPSTREAM-ISSUES.md` lists known behaviour of the bundled
  graphviz-pure 1.2.0 with reproductions: dropped flat edges to record ports,
  a lost edge in the Graphviz record example, compass-named record ports,
  non-ASCII text measurement and circo's ring layout.
