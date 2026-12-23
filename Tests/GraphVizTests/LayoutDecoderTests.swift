// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import GraphViz

/// The decoder alone, without the bridge, so that it also runs with an older binary.
@Suite struct LayoutDecoderTests {
    private func decode(_ layout: String, expected: String = "", engine: String = "dot", options: GraphvizOptions = .init()) throws -> GraphvizLayoutResult {
        let json = #"{"format":1,"engine":"\#(engine)","routes":true,"clusters":true,"expected":[\#(expected)],"layout":{"directed":true,\#(layout)}}"#
        return try LayoutDecoder.decode(Data(json.utf8), options: options, warnings: ["w"])
    }

    private let node = #"{"_gvid":0,"name":"x","pos":"8,13","width":"0.5","height":"0.25"}"#

    @Test func convertsUnitsOnceAndFlipsAroundTheBounds() throws {
        let result = try decode(#""bb":"-10,3,90,53","objects":[\#(node)],"edges":[{"tail":0,"head":0,"id":"e","pos":"s,-10,53 e,90,3 0,43 10,43 20,33 30,23;0,3 1,4 2,5 3,6","label":"L","lp":"40,28"}]"#,
                                expected: #"{"tail":"x","head":"x","tailPort":"a:n","invisible":false,"routed":true,"edge":0}"#)
        #expect(result.size == CGSize(width: 100, height: 50))
        #expect(result.nodes[0].frame == CGRect(x: 0, y: 31, width: 36, height: 18))
        let edge = result.edges[0]
        #expect(edge.id == "e" && edge.tail == .init(target: .node("x"), port: "a:n", clippedBy: nil))
        #expect(edge.sections.count == 2)
        #expect(edge.sections[0].startTip == .zero && edge.sections[0].endTip == CGPoint(x: 100, y: 50))
        #expect(edge.sections[0].start == CGPoint(x: 10, y: 10))
        #expect(edge.sections[0].curves == [.init(control1: CGPoint(x: 20, y: 10), control2: CGPoint(x: 30, y: 20), end: CGPoint(x: 40, y: 30))])
        #expect(edge.sections[1].startTip == nil && edge.sections[1].curves[0].end == CGPoint(x: 13, y: 47))
        #expect(edge.label == .init(source: "L", center: CGPoint(x: 50, y: 25), size: nil))
        #expect(result.warnings == ["w"])
    }

    @Test func rejectsWhatItCantTrust() throws {
        _ = try decode(#""bb":"0,0,20,20","objects":[\#(node)]"#)
        let loop = #"{"tail":"x","head":"x","invisible":false,"routed":true,"edge":0}"#
        func edge(_ position: String) -> String { #""bb":"0,0,20,20","objects":[\#(node)],"edges":[{"tail":0,"head":0,"pos":"\#(position)"}]"# }
        _ = try decode(edge("0,0 1,1 2,2 3,3"), expected: loop)
        let bad: [(String, String)] = [
            (#""bb":"0,0,nan,10""#, ""), (#""bb":"0,,0,0,1""#, ""), (#""bb":"1,1,0,0""#, ""), (#""bb":"-600000,0,600000,20""#, ""), (#""bb":"0,0,inf,1""#, ""),
            (#""bb":"0,0,20,20","objects":[\#(node),\#(node)]"#, ""),
            (#""bb":"0,0,20,20","objects":[\#(node),{"_gvid":1,"name":"x","pos":"1,1","width":"1","height":"1"}]"#, ""),
            (#""bb":"0,0,20,20","objects":[{"_gvid":0,"name":"x","pos":"1,nan","width":"1","height":"1"}]"#, ""),
            (#""bb":"0,0,20,20","objects":[{"_gvid":0,"name":"x","pos":"1,1","width":"-1","height":"1"}]"#, ""),
            (#""bb":"0,0,20,20","objects":[{"_gvid":0,"name":"x","pos":"1,1","height":"1"}]"#, ""),
            (#""bb":"0,0,20,20","objects":[{"_gvid":0,"name":"s","nodes":[9]}]"#, ""),
            (#""bb":"0,0,20,20","objects":[{"_gvid":0,"name":"s","subgraphs":[0]}]"#, ""),
            (edge("0,0 1,1 2,2"), loop), (edge(""), loop), (edge("0,0 1,1 2,2 3,1e9"), loop), (edge("0,0 e,1,1 1,1 2,2 3,3"), loop),
            (edge("0,0 1,1 2,2 3,3"), loop + "," + loop),
            (edge("0,0 1,1 2,2 3,3"), loop.replacingOccurrences(of: #""head":"x""#, with: #""head":"y""#)),
            (edge("0,0 1,1 2,2 3,3"), loop.replacingOccurrences(of: #""edge":0"#, with: #""edge":1"#)),
            (edge("0,0 1,1 2,2 3,3"), ""),
        ]
        for (layout, expected) in bad {
            #expect(throws: GraphvizError.self, "\(layout) \(expected)") { _ = try decode(layout, expected: expected) }
        }
        #expect(throws: GraphvizError.self) { _ = try decode(#""bb":"0,0,20,20""#, engine: "other") }
        #expect(throws: GraphvizError.self) { _ = try LayoutDecoder.decode(Data("{".utf8), options: .init(), warnings: []) }
        #expect(throws: GraphvizError.self) {
            _ = try LayoutDecoder.decode(Data(#"{"format":2,"engine":"dot","routes":true,"clusters":true,"expected":[],"layout":{"directed":true,"bb":"0,0,1,1"}}"#.utf8), options: .init(), warnings: [])
        }
    }

    @Test func recordLabelsNameTheirPorts() {
        #expect(LayoutDecoder.recordPorts("a") == [nil])
        #expect(LayoutDecoder.recordPorts("<x> x|y") == ["x", nil])
        #expect(LayoutDecoder.recordPorts("<f0> l|{<f1> a\\|b|<f 2 > c}|\\<no\\>") == ["f0", "f1", "f 2", nil])
        #expect(LayoutDecoder.recordPorts("{ b |{c|<here> d|e}| f}") == [nil, nil, "here", nil, nil])
        #expect(LayoutDecoder.recordPorts("") == [nil])
    }
}
