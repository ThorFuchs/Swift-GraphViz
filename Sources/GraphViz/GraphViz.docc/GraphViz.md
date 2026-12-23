# ``GraphViz``

Lay out Graphviz DOT graphs and draw them as SVG, without a process, a network or WebKit.

## Overview

``GraphvizEngine`` runs graphviz-pure, a Rust port of Graphviz 16.1.0 linked
into the app, with all eight layout engines. It turns DOT source into a
standalone SVG with its size, on any thread, in about a millisecond for
typical diagrams. The output is deterministic and the same on every platform.

```swift
import GraphViz

let drawing = try GraphvizEngine().svg("""
digraph { rankdir=LR; parse -> layout -> render }
""")
drawing.svg     // SVG without links, images or external references
drawing.size    // in points
try drawing.pdf().data          // vector PDF, through Swift-VectorKit
try drawing.png(scale: 2).data  // PNG
```

``GraphvizSVG/pdf(renderer:)`` and ``GraphvizSVG/png(scale:renderer:)`` draw
the SVG with [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit),
also without WebKit and on any thread.

### Draw the graph yourself

``GraphvizEngine/layout(_:options:)`` returns only geometry, for apps with
their own renderer:

```swift
let result = try GraphvizEngine().layout("digraph { a -> b }")
result.nodes[0].frame                 // in points, y down
result.edges[0].sections[0].curves    // cubic Bézier curves
```

It needs a bridge that reports geometry; check
``GraphvizEngine/supportsLayout``. The released `bridge-v0.1.0` doesn't.

## Topics

### Rendering

- ``GraphvizEngine``
- ``GraphvizOptions``
- ``GraphvizLayout``
- ``GraphvizSVG``

### Geometry

- ``GraphvizLayoutResult``

### Errors

- ``GraphvizError``
- ``GraphvizDiagnostic``

### Guides

- <doc:SecurityAndLimits>
