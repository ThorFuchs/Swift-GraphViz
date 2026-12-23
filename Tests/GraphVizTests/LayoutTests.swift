// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import GraphViz
import Testing

@Test(.enabled(if: !GraphvizEngine.supportsLayout)) func layoutNeedsAMatchingBridge() {
    #expect(throws: GraphvizError.engine("The linked bridge has no layout geometry")) { _ = try GraphvizEngine().layout("digraph { a }") }
}

/// Runs with a bridge built from this source, and with a release once `releaseHasLayout` is set.
@Suite(.enabled(if: GraphvizEngine.supportsLayout)) struct LayoutTests {
    private func layout(_ source: String, _ engine: GraphvizLayout = .dot) throws -> GraphvizLayoutResult {
        try GraphvizEngine().layout(source, options: .init(layout: engine))
    }

    /// Graphviz prints its coordinates with a few digits only.
    private func encloses(_ outer: CGRect, _ inner: CGRect) -> Bool {
        let outer = outer.insetBy(dx: -0.1, dy: -0.1)
        return inner.minX >= outer.minX && inner.maxX <= outer.maxX && inner.minY >= outer.minY && inner.maxY <= outer.maxY
    }

    @Test func measuredBoxesKeepTheirSizeAndIdentity() throws {
        let result = try layout("""
            digraph { rankdir=LR; node [shape=box, fixedsize=true, width=2, height=0.5, label=""];
              entry; review; draw; save; idle;
              entry -> review [id="e1"]; review -> draw [id="e2"]; review -> draw [id="e3"];
              draw -> review [id="e4"]; draw -> draw [id="e5"]; draw -> save [id="e6"]; }
            """)
        #expect(result.isDirected && result.engine == .dot && result.routesEdges)
        #expect(result.nodes.map(\.name) == ["entry", "review", "draw", "save", "idle"])
        #expect(result.nodes.allSatisfy { $0.frame.size == CGSize(width: 144, height: 36) })
        #expect(result.edges.map(\.id) == ["e1", "e2", "e3", "e4", "e5", "e6"])
        #expect(result.edges[1].sections != result.edges[2].sections, "parallel edges have their own routes")
        #expect(result.edges[3].tail.target == .node("draw") && result.edges[3].head.target == .node("review"))
        #expect(result.edges.allSatisfy { $0.sections.count == 1 && $0.sections[0].endTip != nil && $0.sections[0].startTip == nil })
        // y points down: idle was placed above the row in Graphviz's coordinates.
        let entry = result.nodes[0].frame, idle = result.nodes[4].frame
        #expect(idle.minY == 0 && entry.minY > idle.maxY)
        #expect(result.nodes.allSatisfy { encloses(CGRect(origin: .zero, size: result.size), $0.frame) })
        let tip = try #require(result.edges[0].sections[0].endTip)
        #expect(abs(tip.x - result.nodes[1].frame.minX) < 1 && abs(tip.y - result.nodes[1].frame.midY) < 1)
    }

    @Test func matchesTheSVG() throws {
        // The SVG adds 4 points of padding on every side.
        let source = "digraph { a [label=\"Größe\"]; a -> b; subgraph cluster_x { label=X; b -> c } }"
        let svg = try GraphvizEngine().svg(source), result = try layout(source)
        #expect(abs(svg.size.width - result.size.width - 8) <= 1 && abs(svg.size.height - result.size.height - 8) <= 1)
        #expect(result.warnings == svg.warnings)
    }

    @Test func groupsLabelsAndPorts() throws {
        let result = try layout("""
            digraph { compound=true; label="Title"; a:n -> b:p1:s [dir=both, label="L", headlabel=h, taillabel=t, xlabel=x, lhead=cluster_i];
              b [shape=record, label="<p1> x|{<p2> y|z}"]; subgraph cluster_o { label=Out; subgraph cluster_i { label=In; b; c } d }
              subgraph plain { e } c -> q [style="dashed,invis"]; }
            """)
        #expect(result.label?.source == "Title")
        #expect(result.groups.map(\.name) == ["cluster_o", "cluster_i", "plain"])
        #expect(result.groups.map(\.parent) == [nil, 0, nil])
        #expect(result.groups[0].nodes == ["b", "c", "d"] && result.groups[2].frame == nil && result.groups[2].label == nil)
        let outer = try #require(result.groups[0].frame), inner = try #require(result.groups[1].frame)
        #expect(encloses(outer, inner))
        let title = try #require(result.groups[1].label)
        #expect(title.source == "In" && inner.contains(title.center))
        let record = try #require(result.nodes.first { $0.name == "b" })
        #expect(record.fields.map(\.port) == ["p1", "p2", nil])
        #expect(record.fields.allSatisfy { encloses(record.frame, $0.frame) })
        #expect(record.fields[1].frame.maxY <= record.fields[2].frame.minY + 0.1, "y lies above z")
        let edge = result.edges[0]
        #expect(edge.tail.port == "n" && edge.head.port == "p1:s" && edge.head.clippedBy == "cluster_i")
        #expect(edge.sections[0].startTip != nil && edge.sections[0].endTip != nil)
        #expect([edge.label, edge.externalLabel, edge.headLabel, edge.tailLabel].map { $0?.source } == ["L", "x", "h", "t"])
        #expect(result.edges[1].isInvisible)
    }

    @Test func clusterEndpointsStayClusters() throws {
        let result = try layout("graph { subgraph cluster_a { a; b } subgraph cluster_b { c } cluster_a -- cluster_b [id=1]; a -- c [id=2]; cluster_a -- a }", .fdp)
        #expect(!result.isDirected)
        #expect(result.edges.map(\.id) == ["1", "2", nil])
        #expect(result.edges[0].tail.target == .group("cluster_a") && result.edges[0].head.target == .group("cluster_b"))
        #expect(!result.nodes.contains { $0.name.hasPrefix("cluster") })
        #expect(result.edges[2].sections.isEmpty && result.warnings.contains { $0.contains("cluster_a -- a has no route") })
    }

    @Test func missingRoutesAreNamed() throws {
        for (source, edge) in [
            ("digraph { node [shape=record]; a [label=\"<x> x|y\"]; {rank=same; a; c} c -> a:x }", "c -> a:x"),
            ("digraph { node [shape=record]; s1 [label=\"<f0> left|<f2> right\"]; s3 [label=\"{ b |{c|<here> d|e}| f}\"]; s1:f2 -> s3:here; }", "s1:f2 -> s3:here"),
        ] {
            let result = try layout(source)
            #expect(result.edges.count == 1 && result.edges[0].sections.isEmpty)
            #expect(result.warnings.contains("Warning: the edge \(edge) has no route in the layout"))
        }
        for result in [try layout("digraph { a -> b }", .patchwork), try layout("digraph { splines=none; a -> b }")] {
            #expect(!result.routesEdges && result.edges[0].sections.isEmpty && result.warnings.isEmpty)
        }
    }

    @Test func attributesOverrideOptionsAndErrorsKeepPositions() throws {
        #expect(try layout("graph { layout=circo; a -- b -- c -- a }").engine == .circo)
        #expect(try layout("digraph {}").size == .zero)
        for source in ["digraph {\n  a -> ;\n}", "digraph {\n b [label=\"ü\", URL=\"y\"]\n}", "digraph a { x }\ndigraph b { y }"] {
            func failure(_ body: () throws -> Void) -> GraphvizError? { do { try body(); return nil } catch { return error as? GraphvizError } }
            let geometry = failure { _ = try layout(source) }, drawing = failure { _ = try GraphvizEngine().svg(source) }
            #expect(geometry != nil && geometry == drawing, "\(source)")
        }
        #expect(throws: GraphvizError.tooLong) { _ = try layout(String(repeating: " ", count: GraphvizEngine.maximumSourceLength + 1)) }
        #expect(throws: GraphvizError.self) { _ = try GraphvizEngine().layout("digraph { a; b }", options: .init(maximumNodes: 1)) }
        #expect(throws: GraphvizError.self) { _ = try layout("digraph { layout=neato; a [pos=\"1e400,2\"]; a -> b }") }
    }

    @Test func mixedConcurrentCallsAgree() async throws {
        let source = "digraph { subgraph cluster_a { a -> b } b -> c -> a; a -> a }"
        let geometry = try layout(source), drawing = try GraphvizEngine().svg(source)
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<200 {
                group.addTask {
                    index.isMultiple(of: 2) ? try GraphvizEngine().layout(source) == geometry : try GraphvizEngine().svg(source) == drawing
                }
            }
            for try await same in group { #expect(same) }
        }
    }

    /// A chain of 400 layers is higher than any drawing may be.
    @Test func layoutsMayBeLargerThanDrawings() throws {
        let source = "digraph { node [shape=box]; \((0..<400).map { "n\($0)" }.joined(separator: " -> ")) }"
        let result = try layout(source)
        #expect(result.size.height > GraphvizOptions.maximumDimension && result.nodes.count == 400 && result.edges.allSatisfy { !$0.sections.isEmpty })
        #expect(throws: GraphvizError.self) { _ = try GraphvizEngine().svg(source) }
        // 21,600 points fit a layout only, 144,000 neither.
        #expect(try layout("digraph { a [width=300] }").size.width >= 21_600)
        #expect(throws: GraphvizError.parse("The drawing is larger than 16384 points")) { _ = try GraphvizEngine().svg("digraph { a [width=300] }") }
        #expect(throws: GraphvizError.parse("The drawing is larger than 100000 points")) { _ = try layout("digraph { a [width=2000] }") }
    }

    /// Every engine on every catalogue graph, not only on the one it was written for.
    @Test func everyEngineKeepsTheCatalogTopology() throws {
        let examples = Catalog.examples
        #expect(examples.count >= 68)
        for engine in GraphvizLayout.allCases {
            var routed = 0, unrouted = 0, invisible = 0, failures: [String] = []
            for example in examples {
                // The graph's own `layout` attribute would win over the option.
                let source = try Catalog.source(of: example).replacingOccurrences(of: #"\blayout\s*=\s*"?\w+"?\s*[;,]?"#, with: "", options: .regularExpression)
                do {
                    let result = try layout(source, engine)
                    #expect(result.engine == engine && !result.nodes.isEmpty)
                    for edge in result.edges {
                        if edge.isInvisible { invisible += 1 } else if edge.sections.isEmpty { unrouted += 1 } else { routed += 1 }
                    }
                    let reported = result.warnings.filter { $0.contains("has no route in the layout") }.count
                    let missing = result.edges.filter { !$0.isInvisible && $0.sections.isEmpty }.count
                    #expect(result.routesEdges ? reported == missing : reported == 0, "\(example.file)")
                    if engine == example.layout { #expect(result.warnings.isEmpty, "\(example.file): \(result.warnings)") }
                } catch {
                    failures.append("\(example.file): \(error)")
                    #expect(engine != example.layout, "\(example.file) fails with its own engine: \(error)")
                }
            }
            print("catalogue \(engine.rawValue): \(examples.count - failures.count) of \(examples.count) graphs, \(routed) routed, \(unrouted) without a route, \(invisible) invisible, failures \(failures)")
        }
    }
}
