# Example catalogue

The official examples of Swift-GraphViz: 68 DOT graphs, three for each of the
eight layout engines and seven DOT features, plus 23 variations. They are original, offline and
render without warnings with the graphviz-pure version this package bundles.
The gallery app of
[Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine)
(`Apps/DiagramGallery`) copies this folder, so it is the single source of truth for the
gallery's Graphviz examples.

## Types

| Type | Layout | What it shows |
| --- | --- | --- |
| `dot` | dot | Directed graphs drawn in layers |
| `clusters` | dot | Clusters and nested subgraphs |
| `node-shapes` | dot | Built-in shapes and fill styles |
| `edge-styles` | dot | Line styles, arrowheads and directions |
| `html-labels` | dot | Tables and rich text with HTML-like labels |
| `record-shapes` | dot | `record` and `Mrecord` fields and ports |
| `ranks` | dot | `rank=same`, `newrank` and ordering |
| `ports-splines` | dot | Compass and cell ports, spline modes |
| `neato` | neato | Spring model, edge lengths, pinned positions |
| `fdp` | fdp | Force-directed clusters and edges to clusters |
| `sfdp` | sfdp | Large graphs, multiscale layout |
| `twopi` | twopi | Radial rings around a root |
| `circo` | circo | Circular layout of cycles |
| `osage` | osage | Packed, nested clusters |
| `patchwork` | patchwork | Treemaps |

## Tiers and variations

Every type starts with exactly one example per tier, in this order:

- **simple**: the smallest graph that shows what the type is for, with
  Graphviz's default styling. A good starting point to copy.
- **advanced**: a realistic, medium-sized graph that uses the type's important
  features.
- **showcase**: a polished graph with a custom color scheme, typography and
  layout tuning, drawn from the shared palette of the Swift diagram family.

After the tiers a type can list any number of **variations**: further forms of
the type that the upstream gallery is known for, such as a
state machine under `dot` or a colour wheel under `neato`. A variation has
no `tier` key, its file is named `<type-id>/variation-<slug>.dot`, and its title names the form first.
The upstream gallery only served as a list of forms; graphs and data are
our own.

Graphviz draws on a transparent background with dark default text, so the
examples are not marked dark-safe.

## Manifest

`catalog.json` lists the types from most common to most exotic, and for each
its examples:

```json
{
  "file": "neato/advanced-island-ferries.dot",
  "tier": "advanced",
  "title": "Island ferries",
  "summary": "Ferry crossings where each edge's len follows the sailing time.",
  "features": ["len", "splines=true", "edge labels", "styled hub"],
  "darkSafe": false,
  "layout": "neato"
}
```

- `file` is relative to this folder: `<type-id>/<tier>-<slug>.dot`, or
  `<type-id>/variation-<slug>.dot` for an entry without a `tier`.
- `features` names 2 to 6 DOT features the example demonstrates.
- `darkSafe` is true only when the graph reads well on a dark background.
- `layout` is the `GraphvizLayout` to pass as `GraphvizOptions(layout:)`. A
  `layout` attribute in the graph, where present, names the same engine.

Types have an `id`, `title`, an SF Symbols 6 `symbol` and a one-sentence
`summary`.

```swift
let drawing = try GraphvizEngine().svg(source, options: GraphvizOptions(layout: .neato))
```

## Adding an example

1. Write the graph as `<type-id>/variation-<slug>.dot`. Use only Helvetica or the
   default font, plain ASCII text (the engine has no widths for other characters
   and warns), no links, images or files (the engine rejects them), and
   invented, original content.
2. Add it to `catalog.json` after the tiers; each type keeps exactly one
   example per tier.
3. Run the tests. `CatalogTests` (Swift) checks the manifest and renders every
   example as SVG and PDF; `catalog_examples_render_without_warnings` (Rust, in
   `Rust/src/tests.rs`) renders every example on Linux and fails on any
   Graphviz warning:

   ```sh
   cargo test --manifest-path Rust/Cargo.toml --release catalog
   swift test --filter CatalogTests
   ```
