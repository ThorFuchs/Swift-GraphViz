// SPDX-License-Identifier: Apache-2.0
// What an app sees of the package. Scripts/check-consumer.sh copies this file into an empty package.
import CoreGraphics
import GraphViz
import Testing

private let source = """
    digraph {
      node [shape=box, fixedsize=true, width=2, height=0.5, label=""];
      subgraph cluster_service { label="Service"; check; draw }
      input; save; idle; record [shape=record, fixedsize=false, label="<in> in|<out> out"];
      input -> check [id="read", label="read"];
      check -> draw [id="valid"]; check -> draw [id="again"];
      draw -> draw [id="loop"];
      draw -> record:in [id="port"]; record:out -> save [id="write"];
    }
    """
/// dot has no route for a flat edge to a record field next to it.
private let omitted = #"digraph { node [shape=record]; a [label="<x> x|y"]; {rank=same; a; c} c -> a:x }"#

@Test func drawingsKeepWorking() throws {
    let drawing = try GraphvizEngine().svg(source)
    #expect(drawing.svg.hasPrefix("<svg") && drawing.svg.contains("Service") && drawing.warnings.isEmpty)
    #expect(try drawing.pdf().data.starts(with: Array("%PDF".utf8)))
    #expect(try drawing.png(scale: 2).data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    #expect(try GraphvizEngine().svg(omitted).warnings.contains { $0.contains("c -> a:x could not be drawn") })
}

#if EXPECTS_LAYOUT
@Test func layoutReturnsTheWholeGraph() throws {
    #expect(GraphvizEngine.supportsLayout)
    let result = try GraphvizEngine().layout(source)
    #expect(result.nodes.map(\.name) == ["check", "draw", "input", "save", "idle", "record"])
    #expect(result.nodes.filter { $0.name != "record" }.allSatisfy { $0.frame.size == CGSize(width: 144, height: 36) })
    #expect(result.nodes.last?.fields.map(\.port) == ["in", "out"])
    #expect(result.groups.map(\.name) == ["cluster_service"] && result.groups[0].nodes == ["check", "draw"])
    #expect(result.groups[0].frame != nil && result.groups[0].label?.source == "Service")
    #expect(result.edges.map(\.id) == ["read", "valid", "again", "loop", "port", "write"])
    #expect(result.edges.allSatisfy { !$0.sections.isEmpty } && result.warnings.isEmpty)
    #expect(result.edges[0].label?.source == "read")
    #expect(result.edges[1].sections != result.edges[2].sections, "parallel edges have their own routes")
    #expect(result.edges[4].head.port == "in" && result.edges[5].tail.port == "out")
    let incomplete = try GraphvizEngine().layout(omitted)
    #expect(incomplete.edges.count == 1 && incomplete.warnings.contains { $0.contains("c -> a:x has no route") })
}
#else
@Test func layoutSaysThatTheBridgeHasNone() {
    #expect(!GraphvizEngine.supportsLayout)
    #expect(throws: GraphvizError.engine("The linked bridge has no layout geometry")) { _ = try GraphvizEngine().layout(source) }
}
#endif
