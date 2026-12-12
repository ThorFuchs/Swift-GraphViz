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
```

Pass the SVG to Swift-VectorKit for vector PDF and PNG.

## Topics

### Rendering

- ``GraphvizEngine``
- ``GraphvizOptions``
- ``GraphvizLayout``
- ``GraphvizSVG``

### Errors

- ``GraphvizError``
- ``GraphvizDiagnostic``

### Guides

- <doc:SecurityAndLimits>
