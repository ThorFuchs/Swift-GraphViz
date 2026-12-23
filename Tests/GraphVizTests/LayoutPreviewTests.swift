// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import GraphViz

@Test func layoutPreviewRejectsBadBoundsAndReferences() throws {
    let valid = #"{"bb":"-2,3,20,30","objects":[{"_gvid":0,"name":"x"}]}"#
    let layout = try LayoutPreview.decode(Data(valid.utf8), options: .init())
    #expect(layout.objects?.first?.name == "x")
    for bad in [
        #"{"bb":"0,0,nan,10"}"#, #"{"bb":"0,,0,0,1"}"#, #"{"bb":"1,1,0,0"}"#,
        #"{"bb":"0,0,999999,20"}"#,
        #"{"bb":"0,0,20,20","edges":[{"_gvid":0,"tail":0,"head":1}]}"#
    ] {
        #expect(throws: (any Error).self) {
            _ = try LayoutPreview.decode(Data(bad.utf8), options: .init())
        }
    }
}

#if GRAPHVIZ_LAYOUT_PREVIEW
@Test func layoutPreviewFromRebuiltBridge() throws {
    let (graph, _) = try GraphvizEngine().layoutPreview("digraph { a -> b; a -> b; b -> b; c }")
    #expect(graph.objects?.count == 3)
    #expect(graph.edges?.count == 3)
    #expect(graph.edges?.allSatisfy { $0.pos?.isEmpty == false } == true)
}

#if os(macOS)
@Test func layoutPreviewDecodesTheCatalog() throws {
    struct Catalog: Decodable {
        struct Group: Decodable {
            struct Example: Decodable {
                let file: String
                let layout: GraphvizLayout
            }
            let examples: [Example]
        }
        let types: [Group]
    }
    let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Examples/Catalog")
    let data = try Data(contentsOf: folder.appendingPathComponent("catalog.json"))
    let examples = try JSONDecoder().decode(Catalog.self, from: data).types.flatMap(\.examples)
    #expect(examples.count >= 68)
    #expect(Set(examples.map(\.layout)) == Set(GraphvizLayout.allCases))
    let engine = GraphvizEngine()
    for example in examples {
        let source = try String(contentsOf: folder.appendingPathComponent(example.file), encoding: .utf8)
        do {
            let (layout, _) = try engine.layoutPreview(source, options: .init(layout: example.layout))
            #expect(layout.objects?.isEmpty == false, "Missing objects in \(example.file)")
        } catch {
            Issue.record("Layout failed for \(example.file): \(error)")
        }
    }
}
#endif
#endif
