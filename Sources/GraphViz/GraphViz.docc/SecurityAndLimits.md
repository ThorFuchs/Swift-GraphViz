# Security and limits

Understand what a graph can do and the bounds on its work.

## Input

DOT describes data; it can't run code. Graphviz can, however, refer to files
and links, so before layout the engine rejects, wherever they appear:

- links and their targets: `URL`, `href`, `target` and their `edge`, `head`,
  `tail` and `label` variants, and `HREF`, `URL` and `TARGET` in HTML-like labels;
- files: `image`, `imagepath`, `shapefile`, `fontpath`, and `IMG` in HTML-like labels;
- `stylesheet`, which would add a style sheet reference to the SVG.

Font names (`fontname`, and `FACE` in HTML-like labels) may contain only
letters, digits, spaces and `,.-_`, because Graphviz writes them into the SVG
unescaped. Graphviz's own switch for servers is also on, so no image or shape
file is ever opened, whatever a graph contains.

## Output

The SVG is checked before it's returned: it contains only drawing elements,
no event attributes, no `href` and no reference other than to its own elements.
The XML declaration, the doctype (which names an external DTD) and Graphviz's
comments before the root element are removed, so the SVG can be embedded in
HTML or passed to usvg as it is.

The drawn edges are compared with the graph's edges. Graphviz leaves an edge
out when it can't route it — for example dot's flat edge to a record field
between two adjacent nodes of the same rank — and its own message doesn't say
that the drawing is incomplete, so ``GraphvizSVG/warnings`` then names every
missing edge: `Warning: the edge c -> a:x could not be drawn and is missing
from the SVG`. Invisible edges, patchwork (which draws no edges), graphs with
`layers` or a `viewport`, and fdp's edges to clusters aren't checked.

## Geometry

``GraphvizEngine/layout(_:options:)`` applies the same input rules and limits.
Every number is checked to be finite and within bounds, every reference to
exist, and every edge of the source to be present, in the right direction and
number; otherwise it throws ``GraphvizError/engine(_:)``. A visible edge
without a route stays in the result and is named in
``GraphvizLayoutResult/warnings``. Names, labels and `id` attributes come from
the source unchanged: escape them before writing them into markup.

## Limits

``GraphvizEngine/maximumSourceLength`` is 1,000,000 UTF-8 bytes. A graph has at
most ``GraphvizOptions/maximumNodes`` nodes and ``GraphvizOptions/maximumEdges``
edges, and the attributes that set how much work a layout does are bounded:
`maxiter` 100,000, `nslimit` and `nslimit1` 1,000, `mclimit` 100, `searchsize`
100,000, and `dpi` and `resolution` 1,000. A drawing is at most
``GraphvizOptions/maximumDimension`` points wide and high, a layout
``GraphvizOptions/maximumLayoutDimension``. A graph that exceeds a limit is
rejected with ``GraphvizError/parse(_:)``.

A layout has no deadline: within these limits, time still grows with the size
of the graph, so render large graphs off the main thread.
