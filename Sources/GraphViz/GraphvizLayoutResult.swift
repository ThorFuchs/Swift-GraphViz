// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// A laid-out graph: where its nodes, subgraphs and edges are, without any drawing.
///
/// All coordinates are points. The origin is the upper left of the graph's bounding box and y
/// points down, as in the SVG of the same graph without its padding. Labels and tips may lie
/// slightly outside of ``size``.
///
/// Names and `id` attributes are those of the source. Treat them as data, not as markup.
public struct GraphvizLayoutResult: Equatable, Sendable {
    /// The engine that ran: the graph's `layout` attribute, or else the one in the options.
    public let engine: GraphvizLayout
    /// Whether the edges point from ``Edge/tail`` to ``Edge/head`` (`digraph`).
    public let isDirected: Bool
    /// The size of the bounding box. Zero for a graph without nodes.
    public let size: CGSize
    /// The graph's own label.
    public let label: Label?
    /// The nodes in source order.
    public let nodes: [Node]
    /// The subgraphs, parents before children, including those without a box.
    public let groups: [Group]
    /// Every edge of the graph in source order. Parallel edges and loops stay separate.
    public let edges: [Edge]
    /// Whether this layout routes edges. `false` for patchwork and with `splines=none`.
    public let routesEdges: Bool
    /// Graphviz's warnings, one per element. A visible edge without a route is always named here:
    /// `Warning: the edge c -> a:x has no route in the layout`.
    public let warnings: [String]

    /// Text and the center of the space reserved for it.
    public struct Label: Equatable, Sendable {
        /// The label as written in the source. Escapes such as `\n` and `\N` aren't expanded, and
        /// an HTML-like label is its markup.
        public let source: String
        /// The center of the label.
        public let center: CGPoint
        /// The reserved size, where Graphviz reports it (graphs and clusters only).
        public let size: CGSize?
    }

    /// A node and its box.
    public struct Node: Equatable, Sendable {
        /// The node's name, unique in the graph.
        public let name: String
        /// The `id` attribute, unexpanded.
        public let id: String?
        /// The box around the node's shape.
        public let frame: CGRect
        /// The `shape` attribute, `ellipse` if unset.
        public let shape: String
        /// The label as written in the source, `\N` for the name.
        public let label: String
        /// The external label (`xlabel`) and its place.
        public let externalLabel: Label?
        /// The fields of a `record` or `Mrecord` in reading order.
        public let fields: [Field]
    }

    /// One field of a record node.
    public struct Field: Equatable, Sendable {
        /// The port name, if the field has one.
        public let port: String?
        /// The field's box.
        public let frame: CGRect
    }

    /// A subgraph.
    public struct Group: Equatable, Sendable {
        /// The subgraph's name. Graphviz numbers anonymous ones, such as `%3`.
        public let name: String
        /// The `id` attribute, unexpanded.
        public let id: String?
        /// The index of the enclosing subgraph in ``GraphvizLayoutResult/groups``.
        public let parent: Int?
        /// The box, for clusters in engines that draw them (dot, fdp, osage and patchwork).
        public let frame: CGRect?
        /// The cluster's label.
        public let label: Label?
        /// The names of all nodes inside, including those of nested subgraphs.
        public let nodes: [String]
    }

    /// One end of an edge.
    public struct Endpoint: Equatable, Sendable {
        /// What an edge is attached to.
        public enum Target: Equatable, Sendable {
            /// A node, by name.
            case node(String)
            /// A cluster, by name. Only fdp attaches edges to clusters.
            case group(String)
        }
        /// The node or cluster.
        public let target: Target
        /// The port and compass point as written, such as `out`, `n` or `out:e`.
        public let port: String?
        /// The cluster that clips the edge (`lhead` or `ltail` with `compound=true`).
        public let clippedBy: String?
    }

    /// An edge with its route.
    public struct Edge: Equatable, Sendable {
        /// The `id` attribute, unexpanded.
        public let id: String?
        /// The end written first.
        public let tail: Endpoint
        /// The end written second.
        public let head: Endpoint
        /// Whether `style` contains `invis`. Such an edge shapes the layout but isn't drawn.
        public let isInvisible: Bool
        /// The pieces of the route from tail to head. Empty without a route.
        public let sections: [Section]
        /// The main label. Its size isn't reported by Graphviz.
        public let label: Label?
        /// The external label (`xlabel`).
        public let externalLabel: Label?
        /// The label at the head.
        public let headLabel: Label?
        /// The label at the tail.
        public let tailLabel: Label?
    }

    /// A connected piece of a route: cubic Bézier curves, end to end.
    public struct Section: Equatable, Sendable {
        /// Where the path starts.
        public let start: CGPoint
        /// The curves. Each one starts where the previous one ends.
        public let curves: [Curve]
        /// The tip of an arrowhead at the start. The path itself ends before it.
        public let startTip: CGPoint?
        /// The tip of an arrowhead at the end. The path itself ends before it.
        public let endTip: CGPoint?
    }

    /// A cubic Bézier curve.
    public struct Curve: Equatable, Sendable {
        /// The first control point.
        public let control1: CGPoint
        /// The second control point.
        public let control2: CGPoint
        /// The end of the curve.
        public let end: CGPoint
    }
}
