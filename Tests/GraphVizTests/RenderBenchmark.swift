// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphViz
import Testing

/// Prints rendering times for the README. Runs only when
/// `SWIFT_GRAPHVIZ_BENCHMARK` is set:
/// `SWIFT_GRAPHVIZ_BENCHMARK=1 swift test -c release --filter RenderBenchmark`.
@Suite(.serialized) struct RenderBenchmark {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_GRAPHVIZ_BENCHMARK"] != nil))
    func measureRendering() throws {
        let clock = ContinuousClock()
        func milliseconds(_ duration: Duration) -> String {
            String(format: "%.1f ms", Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15)
        }
        var lines: [String] = []
        let engine = GraphvizEngine()

        var start = clock.now
        _ = try engine.svg(Samples.flow)
        lines.append("first SVG (bridge, dot layout, flow graph): \(milliseconds(start.duration(to: clock.now)))")

        for layout in GraphvizLayout.allCases {
            start = clock.now
            _ = try engine.svg(Samples.undirected, options: GraphvizOptions(layout: layout))
            lines.append("SVG, \(layout.rawValue), small graph: \(milliseconds(start.duration(to: clock.now)))")
        }

        let examples = try Catalog.load().types.flatMap(\.examples)
        let sources = try examples.map { try Catalog.source(of: $0) }
        start = clock.now
        for (example, source) in zip(examples, sources) {
            _ = try engine.svg(source, options: GraphvizOptions(layout: example.layout))
        }
        lines.append("SVG of \(examples.count) catalogue graphs: \(milliseconds(start.duration(to: clock.now))) in total")

        let drawing = try engine.svg(Samples.flow)
        start = clock.now
        _ = try drawing.pdf()
        lines.append("PDF of the flow graph (VectorKit): \(milliseconds(start.duration(to: clock.now)))")
        start = clock.now
        _ = try drawing.png(scale: 2)
        lines.append("PNG at 2x of the flow graph (VectorKit): \(milliseconds(start.duration(to: clock.now)))")

        print("SWIFT_GRAPHVIZ_BENCHMARK\n" + lines.joined(separator: "\n"))
    }
}
