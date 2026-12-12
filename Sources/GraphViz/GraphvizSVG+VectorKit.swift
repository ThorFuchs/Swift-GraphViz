// SPDX-License-Identifier: Apache-2.0
import Foundation
import VectorKit

extension GraphvizSVG {
    /// Draws the graph as a one-page vector PDF of ``size``, with searchable text.
    ///
    /// The PDF comes from Swift-VectorKit, without WebKit, on the calling thread.
    /// - Parameter renderer: The VectorKit renderer and its fonts; the system fonts by default.
    /// - Returns: The PDF data and its size in points.
    /// - Throws: `VectorKitError` if the SVG can't be drawn.
    public func pdf(renderer: VectorRenderer = VectorRenderer()) throws -> VectorPDF {
        try renderer.pdf(from: vectorKitSVG)
    }

    /// Draws the graph as a PNG with a transparent background.
    ///
    /// - Parameters:
    ///   - scale: Pixels per point; 2 gives a Retina-resolution image.
    ///   - renderer: The VectorKit renderer and its fonts; the system fonts by default.
    /// - Returns: The PNG data, its pixel size, and its size in points.
    /// - Throws: `VectorKitError` for an invalid scale, an image over
    ///   `VectorRenderer.maximumPixelCount`, or an SVG that can't be drawn.
    public func png(scale: Double = 2, renderer: VectorRenderer = VectorRenderer()) throws -> VectorImage {
        try renderer.png(from: vectorKitSVG, scale: scale)
    }

    /// The SVG with a unitless root size. Graphviz gives the size in `pt` with a
    /// viewBox in points; VectorKit treats one user unit as one point, and would
    /// otherwise convert `pt` at 96 dpi and enlarge the drawing by 4/3.
    var vectorKitSVG: String {
        guard let root = svg.range(of: "<svg"), let end = svg[root.upperBound...].firstIndex(of: ">") else { return svg }
        let tag = String(svg[root.lowerBound...end])
        let unitless = tag.replacingOccurrences(
            of: #"(\s(?:width|height)="[0-9.]+)pt""#, with: "$1\"", options: .regularExpression)
        return svg.replacingCharacters(in: root.lowerBound...end, with: unitless)
    }
}
