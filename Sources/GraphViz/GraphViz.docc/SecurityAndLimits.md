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

## Limits

``GraphvizEngine/maximumSourceLength`` is 1,000,000 UTF-8 bytes. A graph has at
most ``GraphvizOptions/maximumNodes`` nodes and ``GraphvizOptions/maximumEdges``
edges, and the attributes that set how much work a layout does are bounded:
`maxiter` 100,000, `nslimit` and `nslimit1` 1,000, `mclimit` 100, `searchsize`
100,000, and `dpi` and `resolution` 1,000. A drawing is at most
``GraphvizOptions/maximumDimension`` points wide and high. A graph that
exceeds a limit is rejected with ``GraphvizError/parse(_:)``.

A layout has no deadline: within these limits, time still grows with the size
of the graph, so render large graphs off the main thread.
