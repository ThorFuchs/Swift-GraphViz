// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphViz
import Testing
import VectorKit

@Suite struct VectorOutput {
    @Test func pdfHasTheDrawingsSizeInPoints() throws {
        let drawing = try GraphvizEngine().svg(Samples.flow)
        #expect(drawing.svg.contains(#"width="\#(Int(drawing.size.width))pt""#))
        #expect(drawing.vectorKitSVG.hasPrefix(#"<svg width="\#(Int(drawing.size.width))" height="\#(Int(drawing.size.height))""#))
        let pdf = try drawing.pdf()
        #expect(pdf.data.starts(with: Array("%PDF".utf8)))
        #expect(abs(pdf.size.width - drawing.size.width) < 0.01 && abs(pdf.size.height - drawing.size.height) < 0.01)
        let text = String(decoding: pdf.data, as: UTF8.self)
        #expect(!text.contains("/URI"), "no links")
    }

    @Test func pngHasTheScaledSize() throws {
        let drawing = try GraphvizEngine().svg(Samples.record)
        let image = try drawing.png(scale: 2)
        #expect(image.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(image.pixelWidth == Int((drawing.size.width * 2).rounded(.up)) || image.pixelWidth == Int((drawing.size.width * 2).rounded()))
        #expect(abs(image.size.width - drawing.size.width) < 0.01)
    }

    @Test(arguments: GraphvizLayout.allCases)
    func everyLayoutConvertsToPDF(_ layout: GraphvizLayout) throws {
        let pdf = try GraphvizEngine().svg(Samples.undirected, options: GraphvizOptions(layout: layout)).pdf()
        #expect(pdf.data.count > 500)
    }
}
