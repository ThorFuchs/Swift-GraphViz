// SPDX-License-Identifier: Apache-2.0
import CGraphVizBridge
import CoreGraphics
import Foundation

/// A Graphviz layout engine.
public enum GraphvizLayout: String, Sendable, Codable, CaseIterable {
    /// Hierarchical layouts of directed graphs.
    case dot
    /// Spring model layouts that minimize a global energy.
    case neato
    /// Force-directed layouts with clusters.
    case fdp
    /// Multiscale force-directed layouts of large graphs.
    case sfdp
    /// Radial layouts around a root node.
    case twopi
    /// Circular layouts.
    case circo
    /// Nested-box layouts of clustered graphs.
    case osage
    /// Squarified treemaps of clustered graphs.
    case patchwork

    /// The engine's number in the bridge's C interface.
    var bridgeValue: UInt32 {
        UInt32(Self.allCases.firstIndex(of: self)! + 1)
    }
}

/// Options that control how ``GraphvizEngine`` lays out a graph.
public struct GraphvizOptions: Hashable, Sendable, Codable {
    /// The layout engine. A `layout` attribute in the graph takes precedence, as in Graphviz.
    public var layout: GraphvizLayout
    /// The largest number of nodes a graph may have.
    public var maximumNodes: Int
    /// The largest number of edges a graph may have.
    public var maximumEdges: Int

    /// The largest width or height of a drawing, in points.
    public static let maximumDimension: Double = 16_384
    /// The largest width or height of a layout, in points. Geometry needs no canvas, so a graph
    /// that is too large to draw as a whole can still be placed and shown in parts.
    ///
    /// Graphviz writes coordinates with five significant digits. Up to this size they are off by
    /// half a point at most, beyond it routes would visibly miss their nodes.
    public static let maximumLayoutDimension: Double = 100_000

    /// Creates options.
    /// - Parameters:
    ///   - layout: The layout engine, unless the graph sets `layout`.
    ///   - maximumNodes: The largest number of nodes a graph may have.
    ///   - maximumEdges: The largest number of edges a graph may have.
    public init(layout: GraphvizLayout = .dot, maximumNodes: Int = 5_000, maximumEdges: Int = 10_000) {
        self.layout = layout
        self.maximumNodes = maximumNodes
        self.maximumEdges = maximumEdges
    }
}

/// A graph drawn as SVG, with its size and Graphviz's warnings.
public struct GraphvizSVG: Equatable, Sendable {
    /// The SVG: a standalone `svg` element without links, images, scripts or
    /// external references, and with a transparent background unless the graph sets `bgcolor`.
    public let svg: String
    /// The drawing's size in points.
    public let size: CGSize
    /// Warnings Graphviz reported, such as unknown attributes or colors, one per element.
    ///
    /// When Graphviz can't route an edge and leaves it out of the SVG, a warning
    /// names it: `Warning: the edge c -> a:x could not be drawn and is missing from the SVG`.
    /// Invisible edges aren't reported. Check for warnings before you treat a drawing as complete.
    public let warnings: [String]
}

/// Lays out DOT graphs and draws them as SVG, from any thread, without WebKit.
///
/// The engine is graphviz-pure, a Rust port of Graphviz 16.1.0, linked into
/// the app: no process is started, nothing is downloaded, and no file is
/// opened. Output is deterministic: the same source and options give the same
/// SVG on every platform.
///
/// ```swift
/// let drawing = try GraphvizEngine().svg("digraph { a -> b }")
/// print(drawing.size, drawing.svg)
/// ```
///
/// See <doc:SecurityAndLimits> for what a graph may contain.
public struct GraphvizEngine: Sendable {
    /// The Graphviz version the bundled port reproduces, and the port's version.
    public static let graphvizVersion: String = String(cString: gvz_version())
    /// The largest accepted source, in UTF-8 bytes.
    public static let maximumSourceLength = 1_000_000

    /// Creates an engine. Engines share the linked Graphviz and are cheap to create.
    public init() {}

    /// Lays out a graph and draws it as SVG.
    /// - Parameters:
    ///   - source: The graph in the DOT language.
    ///   - options: The layout engine and limits.
    /// - Returns: The SVG, its size and Graphviz's warnings.
    /// - Throws: ``GraphvizError``.
    public func svg(_ source: String, options: GraphvizOptions = GraphvizOptions()) throws -> GraphvizSVG {
        try run(source, options: options, call: gvz_render) { result, warnings in
            var width = 0.0
            var height = 0.0
            gvz_result_size(result, &width, &height)
            return GraphvizSVG(
                svg: Self.text(gvz_result_svg(result), gvz_result_svg_length(result)),
                size: CGSize(width: width, height: height), warnings: warnings)
        }
    }

    /// Whether the linked bridge can return geometry. `false` only with `bridge-v0.1.0`, which just draws SVG.
    public static var supportsLayout: Bool {
        #if GRAPHVIZ_LAYOUT
        true
        #else
        false
        #endif
    }

    /// Lays out a graph and returns the geometry instead of a drawing.
    ///
    /// The same input rules, limits and engines as ``svg(_:options:)`` apply, except that a layout
    /// may be ``GraphvizOptions/maximumLayoutDimension`` points wide and high. To place boxes that
    /// you measured yourself, give each node `shape=box, fixedsize=true, label=""` and its size
    /// in inches (points divided by 72):
    ///
    /// ```swift
    /// let result = try GraphvizEngine().layout("""
    /// digraph { node [shape=box, fixedsize=true, label=""]
    ///   a [width=2, height=0.5]; b [width=1.5, height=0.5]; a -> b [id=e1] }
    /// """)
    /// result.nodes[0].frame          // 144 × 36 points
    /// result.edges[0].sections       // Bézier curves and arrow tips
    /// ```
    /// - Parameters:
    ///   - source: The graph in the DOT language.
    ///   - options: The layout engine and limits.
    /// - Returns: Every node, subgraph and edge of the source, with its place and Graphviz's warnings.
    /// - Throws: ``GraphvizError``, with ``GraphvizError/engine(_:)`` if ``supportsLayout`` is `false`.
    public func layout(_ source: String, options: GraphvizOptions = GraphvizOptions()) throws -> GraphvizLayoutResult {
        #if GRAPHVIZ_LAYOUT
        try run(source, options: options, maximumDimension: GraphvizOptions.maximumLayoutDimension, call: gvz_layout) { result, warnings in
            let count = gvz_result_layout_json_length(result)
            guard count > 0, count <= LayoutDecoder.maximumBytes, let pointer = gvz_result_layout_json(result) else {
                throw GraphvizError.engine("Invalid layout: no data")
            }
            // Copied, so nothing refers to the buffer after the result is freed.
            return try LayoutDecoder.decode(Data(bytes: pointer, count: count), options: options, warnings: warnings)
        }
        #else
        throw GraphvizError.engine("The linked bridge has no layout geometry")
        #endif
    }

    private static func text(_ pointer: UnsafePointer<UInt8>?, _ length: Int) -> String {
        guard let pointer, length > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: length), as: UTF8.self)
    }

    /// Checks the arguments, calls the bridge, maps failures and frees the result after `read`.
    private func run<Value>(
        _ source: String, options: GraphvizOptions, maximumDimension: Double = GraphvizOptions.maximumDimension,
        call: (UnsafePointer<UInt8>?, Int, UnsafePointer<GVZRenderOptions>?) -> OpaquePointer?,
        read: (OpaquePointer?, [String]) throws -> Value
    ) throws -> Value {
        guard source.utf8.count <= Self.maximumSourceLength else { throw GraphvizError.tooLong }
        guard options.maximumNodes > 0, options.maximumEdges > 0 else {
            throw GraphvizError.invalidOptions("maximumNodes and maximumEdges must be positive")
        }
        var bridgeOptions = GVZRenderOptions(
            engine: options.layout.bridgeValue,
            maximum_length: UInt64(Self.maximumSourceLength),
            maximum_nodes: UInt32(clamping: options.maximumNodes),
            maximum_edges: UInt32(clamping: options.maximumEdges),
            maximum_dimension: maximumDimension
        )
        let result = Array(source.utf8).withUnsafeBufferPointer { buffer in
            call(buffer.baseAddress, buffer.count, &bridgeOptions)
        }
        defer { gvz_result_free(result) }
        let status = Int(gvz_result_status(result))
        guard status == GVZ_STATUS_OK else {
            let message = Self.text(gvz_result_message(result), gvz_result_message_length(result))
            var line: UInt32 = 0
            var column: UInt32 = 0
            gvz_result_position(result, &line, &column)
            switch status {
            case GVZ_STATUS_INVALID_INPUT, GVZ_STATUS_LIMIT_EXCEEDED:
                throw GraphvizError.parse(GraphvizDiagnostic(message: message, line: Int(line), byteColumn: Int(column), in: source))
            case GVZ_STATUS_RENDER_FAILED:
                throw GraphvizError.parse(GraphvizDiagnostic(message: message))
            default:
                throw GraphvizError.engine(message)
            }
        }
        let warnings = Self.text(gvz_result_warnings(result), gvz_result_warnings_length(result))
        return try read(result, warnings.isEmpty ? [] : warnings.components(separatedBy: "\n"))
    }
}
