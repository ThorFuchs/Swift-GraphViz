# Known upstream issues

Swift-GraphViz draws graphs with [graphviz-pure](https://github.com/graphviz-pure/graphviz-pure)
1.2.0 (EPL-2.0), a Rust port of Graphviz 16.1.0. We don't patch the port. This
page lists behaviour of the bundled engine that users may run into, how it
compares with Graphviz, and what this package does about it.

Reference comparisons were made with Graphviz 2.43.0 (`dot -Tsvg`, the
Ubuntu 24.04 package), the C Graphviz at hand; where its result differs from
graphviz-pure, the difference may also come from the versions (2.43 vs 16.1)
or from 2.43 measuring text with Pango.

| # | Symptom | Where it comes from | Our handling |
|---|---------|---------------------|--------------|
| 1 | Flat edge to a record field between adjacent nodes is not drawn | Graphviz (same in 2.43) | Warning names the edge |
| 2 | Canonical record example loses an edge ("Pshortestpath failed") | graphviz-pure 1.2.0 (2.43 draws it) | Warning names the edge; upstream issue drafted |
| 3 | Record port named like a compass point | Not a bug: Graphviz semantics | Documented below |
| 4 | Non-ASCII text measured as one space per UTF-8 byte | Graphviz's built-in estimate, without a font backend | Documented; no hook to fix it in the bridge |
| 5 | circo ring of a 5-cycle with 4-cycles is irregular | Unconfirmed; matches Graphviz 2.43 exactly | Documented with repro |

## 1. A flat edge to a record field between adjacent nodes is dropped

- **Engine:** graphviz-pure 1.2.0, layout `dot`. Graphviz 2.43.0 behaves the same.
- **Symptom:** the edge is missing from the SVG. Graphviz only reports
  `Warning: flat edge between adjacent nodes one of which has a record shape -
  replace records with HTML-like labels`, `Edge c -> a` and `Error: lost c a edge`.
- **Reproduction:**

  ```dot
  digraph { node [shape=record]; a [label="<x> x|y"]; {rank=same; a; c} c -> a:x }
  ```

- **Why:** dot's router for flat edges between adjacent nodes can't handle
  record ports and gives up on the edge (`make_flat_adj_edges`); this is a
  long-standing Graphviz limitation, not a port bug, so no upstream issue is drafted.
- **Our handling:** since this release the bridge compares the graph's edges
  with the edge groups in the SVG, and `GraphvizSVG.warnings` gets
  `Warning: the edge c -> a:x could not be drawn and is missing from the SVG`
  for every edge left out (invisible edges, patchwork, `layers`, `viewport`
  and fdp's edges to clusters aren't checked). Work around it as the message
  says: use an HTML-like label with a `PORT`, drop the port, or put the nodes
  in different ranks.

## 2. The record example from the Graphviz documentation loses an edge

- **Engine:** graphviz-pure 1.2.0, layout `dot`.
- **Symptom:** `Error: in routesplines, Pshortestpath failed` and
  `Error: lost s1 s3 edge`; the edge `s1:f2 -> s3:here` is missing. Graphviz
  2.43.0 draws both edges of the original example without a message, and the
  example's picture in the Graphviz documentation shows the edge.
- **Reproduction** (reduced from the "structs" example of the Graphviz
  documentation):

  ```dot
  digraph { node [shape=record]; s1 [label="<f0> left|<f2> right"]; s3 [label="a |{ b |{c|<here> d|e}| f}"]; s1:f2 -> s3:here; }
  ```

- **Our handling:** the missing edge is now reported in `GraphvizSVG.warnings`
  (see 1). Upstream issue drafted; not verified against Graphviz 16.1.0 itself.

## 3. Record ports named like compass points

Not a bug. In Graphviz, a port reference `node:name` is looked up among the
node's record fields (or HTML-like `PORT`s) first, and only if no field has that
name is it read as a compass point (`n`, `ne`, `e`, `se`, `s`, `sw`, `w`, `nw`,
`c`, `_`). graphviz-pure does the same, and its edge end points match Graphviz
2.43.0 for all these cases:

```dot
digraph { node [shape=record]; a [label="<w> west|<n> north|<p> p|<s> south"]; x -> a:n; y -> a:p; z -> a:s }
```

- `a:n`, `a:s`, `a:w`: the fields named `n`, `s`, `w`, not the north/south/west side.
- `a:p`: `p` is not a compass point, so it is always the field `p`; with no
  such field both engines warn `node a, port p unrecognized` and attach to the
  center.
- `a:n:s`: field `n`, then its south side.
- On a shape without fields (`ellipse`, `box`), `a:n` is the north side.

Port names that collide with compass points are therefore unambiguous to the
engine but easy to misread; prefer longer field names such as `<name>`.

## 4. Non-ASCII text has no glyph widths

- **Engine:** graphviz-pure 1.2.0, every layout.
- **Symptom:** `Warning: Warning: no value for width of non-ASCII character 195.
  Falling back to width of space character` (the doubled prefix is Graphviz's).
  Each byte of a UTF-8 character is measured as one space, so accented Latin
  text comes out slightly wide and CJK text too narrow: in
  `digraph { a [label="Größe"]; b [label="日本語テキスト"] }` the ellipse of `b`
  is 123 pt wide, against 151 pt in Graphviz 2.43.0 with Pango. Labels still
  render as text; only the shapes around them are sized from the estimate.
- **Why:** graphviz-pure has no font backend; it uses the estimate Graphviz
  itself falls back to without one (`estimate_text_width_1pt` in
  `lib/common/textspan_lut.c`, ASCII-only width tables).
- **Our handling:** the bridge can't improve the estimate: graphviz-pure 1.2.0
  has no API to supply font metrics or a text measurement function, and the
  width is computed inside the crate. Rewriting labels or node sizes in the
  bridge would change the graph's meaning. The warning is passed on in
  `GraphvizSVG.warnings`. Give nodes with non-ASCII labels more room with
  `margin`, `width` or `fixedsize`. A feature request for a text measurement
  hook is drafted.

## 5. circo: irregular ring for a 5-cycle with a 4-cycle on every node (unconfirmed)

- **Engine:** graphviz-pure 1.2.0, layout `circo`.
- **Observation:** the 5-cycle `a…e` isn't drawn as a regular pentagon; its
  sides are 446, 364, 267, 72 and 476 pt long.
- **Reproduction:**

  ```dot
  graph { a--b--c--d--e--a; a--a1--a2--a3--a; b--b1--b2--b3--b; c--c1--c2--c3--c; d--d1--d2--d3--d; e--e1--e2--e3--e; }
  ```

- **Status:** not confirmed as a bug. Graphviz 2.43.0 (`dot -Kcirco`) produces
  the same 995 × 746 pt drawing with the same node positions, also with
  `root=a`, `root=a1` and `root=e`, and no two nodes overlap in either. The
  irregular ring follows from circo's block-cutpoint tree, in which the
  5-cycle is one block among the six. No upstream issue is drafted.
