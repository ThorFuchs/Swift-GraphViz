# Layout geometry for Swift consumers

This is a development plan. The released bridge currently provides SVG. The new path lets [Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/5) draw a measured graph without parsing SVG. The wrapper remains independent of that consumer. Preserve the existing SVG/PDF API, precise paint defaults and [GD05](https://github.com/ThorFuchs/Swift-GraphViz/issues/8).

## Implementation sequence

1. [GV01 · Rust and C](https://github.com/ThorFuchs/Swift-GraphViz/issues/12) — extend the opaque result with dedicated JSON accessors. Request **json0** from the pinned graphviz-pure crate. Share source validation, engine precedence, serialization, warnings and offline policy with SVG. Keep JSON internal. Use **json** with draw operations only for diagnosis. [Graphviz distinguishes input-only formats from layout output](https://graphviz.org/docs/outputs/json/).
2. [GV02 · Swift](https://github.com/ThorFuchs/Swift-GraphViz/issues/13) — provide `GraphvizEngine.layout(_:options:)` returning a new `GraphvizLayoutResult`. Keep `GraphvizLayout` as the engine enum. Decode before freeing the C result. Expose typed geometry and warnings, with explicit support boundaries.
3. [GV03 · Qualification](https://github.com/ThorFuchs/Swift-GraphViz/issues/14) — run the actual bundled engine on the whole catalog, then prepare the binary and wrapper rollout according to [RELEASING.md](../RELEASING.md). Use a source-built bridge for the joint session. Avoid linking a new symbol from a client of the old asset.

## Contract with the renderer

| Graphviz input or output | Swift responsibility |
| --- | --- |
| DOT node with measured width and height | Caller converts points to inches once. Use fixed empty boxes for simple labels. Reserve separate space for ports and edge text. |
| Graph bounding box and centers | Wrapper normalizes to top-left points. Translate x by minus left, subtract y from top. Convert node dimensions from inches with factor 72. |
| Objects and subgraphs | Resolve local indices only within one result. Preserve caller IDs, groups, parentage and ports. Distinguish cluster endpoints from nodes. |
| Routed splines | Preserve multiple sections, control points, start/end arrow tips and label anchors. Keep direction separate from traversal order. |
| Missing and invisible edges | Compare with expected identities and multiplicity. Distinguish invisible constraints, known layout-only modes and unexpected omissions. Surface actionable diagnostics. |

Production acceptance requires bounds on bytes, coordinates and counts, valid references, explicit failures on malformed geometry, diagnostics for unsupported constructs and parity with the existing input restrictions. Do not treat returned attributes as trusted markup. See [known upstream issues](KNOWN-UPSTREAM-ISSUES.md) for record ports and non-ASCII text.

## Joint verification

Start with [the consumer fixture](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/main/Examples/control-flow.dot) and the [handoff](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/main/Documentation/Codex.md). Include the 68 current catalog examples and all eight engines. A reference run with system Graphviz does not qualify the Rust port. Record inputs, warnings, omissions and target-specific results. Never promise pixel parity with another layout engine.
