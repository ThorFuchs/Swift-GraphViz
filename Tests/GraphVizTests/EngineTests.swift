// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphViz
import Testing

/// Graphs as DOT.
enum Samples {
    static let flow = """
    digraph G {
      rankdir=LR; node [shape=box, style="rounded,filled", fillcolor="#e8f0fe"];
      start -> parse -> render -> done; parse -> error [label="invalid", color=red];
      subgraph cluster_core { label="Core"; parse; render; }
    }
    """
    static let html = #"digraph { node [shape=plaintext]; t [label=<<TABLE BORDER="0" CELLBORDER="1"><TR><TD><B>Order</B></TD></TR><TR><TD PORT="id">id</TD></TR></TABLE>>]; c -> t:id; }"#
    static let record = #"digraph { node [shape=record]; s [label="<f0> left|<f1> mid|<f2> right"]; t [label="{a|{b|c}}"]; s:f1 -> t; }"#
    static let undirected = "graph { a -- b -- c -- d -- a; a -- c; b -- e -- f -- b; subgraph cluster_x { g; h } g -- a; }"
}

@Suite struct EngineOutput {
    let engine = GraphvizEngine()

    @Test func versionNamesThePort() {
        #expect(GraphvizEngine.graphvizVersion.contains("16.1.0") && GraphvizEngine.graphvizVersion.contains("graphviz-pure"))
    }

    @Test(arguments: [Samples.flow, Samples.html, Samples.record])
    func rendersStandaloneDeterministicSVG(_ source: String) throws {
        let first = try engine.svg(source)
        let again = try engine.svg(source)
        #expect(first == again)
        #expect(first.svg.hasPrefix("<svg width=\""))
        #expect(first.svg.contains(#"xmlns="http://www.w3.org/2000/svg""#))
        #expect(XMLParser(data: Data(first.svg.utf8)).parse(), "well-formed SVG")
        #expect(first.size.width > 10 && first.size.height > 10)
        #expect(!first.svg.contains("<image") && !first.svg.contains("href"))
        #expect(!first.svg.contains(#"fill="white""#), "the background is transparent")
    }

    @Test(arguments: GraphvizLayout.allCases)
    func everyLayoutRenders(_ layout: GraphvizLayout) throws {
        let drawing = try engine.svg(Samples.undirected, options: GraphvizOptions(layout: layout))
        #expect(drawing.svg.contains("<svg"))
        #expect(try engine.svg(Samples.undirected, options: GraphvizOptions(layout: layout)) == drawing)
    }

    @Test func syntaxErrorsHaveUTF16Positions() throws {
        do {
            _ = try engine.svg("digraph {\n  \"äöü\" -> ;\n}")
            Issue.record("accepted")
        } catch GraphvizError.parse(let diagnostic) {
            #expect(diagnostic.line == 2)
            #expect(diagnostic.message.contains("syntax error"))
        }
    }

    @Test func rejectedAttributesAreLocated() throws {
        let source = "digraph {\n  \"äöü\" [URL=\"https://example.com\"];\n}"
        do {
            _ = try engine.svg(source)
            Issue.record("accepted")
        } catch GraphvizError.parse(let diagnostic) {
            #expect(diagnostic.message.contains("URL"))
            #expect(diagnostic.line == 2 && diagnostic.column == 10, "\(diagnostic)")
            let offset = try #require(diagnostic.utf16Offset)
            #expect(source[String.Index(utf16Offset: offset, in: source)...].hasPrefix("URL="))
        }
    }

    @Test(arguments: [
        #"digraph { a [href="javascript:alert(1)"] }"#,
        #"digraph { a [image="/etc/hosts"] }"#,
        #"digraph { a [shape=custom, shapefile="/etc/hosts"] }"#,
        #"digraph { stylesheet="https://example.com/x.css"; a }"#,
        #"digraph { a [label=<<TABLE><TR><TD><IMG SRC="/etc/hosts"/></TD></TR></TABLE>>] }"#,
        #"digraph { a [fontname="x\" onload=\"y"] }"#,
        #"graph { layout=neato; maxiter="1e12"; a -- b }"#,
        #"digraph { size="1000000,1000000!"; a -> b }"#,
    ])
    func unsafeOrUnboundedGraphsAreRejected(_ source: String) {
        #expect(throws: GraphvizError.self) { try engine.svg(source) }
    }

    @Test func limitsApply() throws {
        let tight = GraphvizOptions(maximumNodes: 3, maximumEdges: 2)
        #expect(throws: GraphvizError.self) { try engine.svg("digraph { a; b; c; d }", options: tight) }
        #expect(throws: GraphvizError.self) { try engine.svg("digraph { {a b c} -> {a b c} }", options: tight) }
        #expect(throws: GraphvizError.invalidOptions("maximumNodes and maximumEdges must be positive")) {
            try engine.svg("digraph { a }", options: GraphvizOptions(maximumNodes: 0))
        }
        #expect(throws: GraphvizError.tooLong) {
            try engine.svg("digraph { a [label=\"" + String(repeating: "x", count: GraphvizEngine.maximumSourceLength) + "\"] }")
        }
    }

    @Test func warningsAreReported() throws {
        let drawing = try engine.svg(#"digraph { a [color="not-a-color"] }"#)
        #expect(drawing.warnings.contains { $0.contains("not-a-color") }, "\(drawing.warnings)")
    }

    @Test func edgesLeftOutOfTheDrawingAreReported() throws {
        // dot can't route a flat edge to a record port between adjacent nodes and leaves it out.
        let dropped = try engine.svg(#"digraph { node [shape=record]; a [label="<x> x|y"]; {rank=same; a; c} c -> a:x }"#)
        #expect(
            dropped.warnings.contains("Warning: the edge c -> a:x could not be drawn and is missing from the SVG"),
            "\(dropped.warnings)"
        )
        let drawn = try engine.svg(#"digraph { node [shape=record]; a [label="<x> x|y"]; c -> a:x; d -> e [style=invis] }"#)
        #expect(!drawn.warnings.contains { $0.contains("could not be drawn") }, "\(drawn.warnings)")
        #expect(drawn.svg.contains(#"class="edge""#))
    }

    @Test func unicodeSurvives() throws {
        let svg = try engine.svg(#"digraph { label="Größe & Maß"; "äöü" -> "日本語" [label="→ λ"] }"#).svg
        for text in ["Größe &amp; Maß", "äöü", "日本語", "→ λ"] { #expect(svg.contains(text), "\(text)") }
    }

    @Test func diagnosticsConvertByteColumns() {
        let diagnostic = GraphvizDiagnostic(message: "m", line: 2, byteColumn: 8, in: "x\n\"äö😀\" y")
        // Bytes 1-7 are `"`, ä (2), ö (2), 😀 (4) → byte 8 is inside 😀, which starts at UTF-16 column 4.
        #expect(diagnostic.line == 2 && diagnostic.column == 4 && diagnostic.utf16Offset == 5)
        #expect(GraphvizDiagnostic(message: "m", line: 9, byteColumn: 1, in: "x").line == nil)
        #expect(GraphvizDiagnostic(message: "m", line: 1, byteColumn: 3, in: "abc").description == "Line 1, column 3: m")
    }

    @Test func engineIsSafeAcrossThreads() async throws {
        let expected = try engine.svg(Samples.flow)
        try await withThrowingTaskGroup(of: GraphvizSVG.self) { group in
            for _ in 0..<8 { group.addTask { try GraphvizEngine().svg(Samples.flow) } }
            for try await drawing in group { #expect(drawing == expected) }
        }
    }
}
