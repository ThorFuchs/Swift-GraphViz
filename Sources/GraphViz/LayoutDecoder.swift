// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Turns the bridge's layout JSON into ``GraphvizLayoutResult``.
///
/// The only place that converts units and flips the y axis. It checks everything it reads again,
/// because the bridge is a separate binary that may have another version.
struct LayoutDecoder: Sendable {
    static let maximumBytes = 16 * 1024 * 1024
    static let maximumCoordinate = GraphvizOptions.maximumLayoutDimension

    private struct Envelope: Decodable {
        struct Expected: Decodable {
            let tail, head: String
            let tailPort, headPort: String?
            let invisible, routed: Bool
            let edge: Int?
        }
        let format: Int
        let engine: String
        let routes, clusters: Bool
        let expected: [Expected]
        let layout: Graph
    }

    private struct Graph: Decodable {
        let directed: Bool
        let bb: String
        let label, lp, lwidth, lheight: String?
        let objects: [Object]?
        let edges: [Edge]?
    }

    private struct Object: Decodable {
        let _gvid: Int
        let name: String
        let id, pos, width, height, shape, label, xlabel, xlp, rects: String?
        let bb, lp, lwidth, lheight: String?
        let subgraphs, nodes: [Int]?
    }

    private struct Edge: Decodable {
        let tail, head: Int
        let id, pos, lhead, ltail: String?
        let label, lp, xlabel, xlp, headlabel, head_lp, taillabel, tail_lp: String?
    }

    static func decode(_ data: Data, options: GraphvizOptions, warnings: [String]) throws -> GraphvizLayoutResult {
        guard data.count <= maximumBytes else { throw broken("more than \(maximumBytes) bytes") }
        let envelope: Envelope
        do { envelope = try JSONDecoder().decode(Envelope.self, from: data) } catch { throw broken("undecodable JSON: \(error)") }
        guard envelope.format == 1 else { throw broken("unknown format \(envelope.format)") }
        guard let engine = GraphvizLayout(rawValue: envelope.engine) else { throw broken("unknown engine \(envelope.engine)") }
        let graph = envelope.layout
        let converter = try Converter(bounds: graph.bb)
        let objects = graph.objects ?? [], edges = graph.edges ?? []
        guard envelope.expected.count <= options.maximumEdges, edges.count <= envelope.expected.count else { throw broken("too many edges") }

        var endpoints: [Int: GraphvizLayoutResult.Endpoint.Target] = [:]
        var nodes: [GraphvizLayoutResult.Node] = []
        var names: [Int: String] = [:]
        var subgraphs: [Object] = []
        for object in objects {
            guard endpoints[object._gvid] == nil else { throw broken("repeated object number") }
            guard object.pos != nil else {
                endpoints[object._gvid] = .group(object.name)
                subgraphs.append(object)
                continue
            }
            endpoints[object._gvid] = .node(object.name)
            names[object._gvid] = object.name
            nodes.append(try node(object, converter))
        }
        guard nodes.count <= options.maximumNodes, Set(nodes.map(\.name)).count == nodes.count else { throw broken("too many or repeated nodes") }

        func label(_ source: String?, at position: String?, width: String? = nil, height: String? = nil) throws -> GraphvizLayoutResult.Label? {
            guard let source, !source.isEmpty, let position, !position.isEmpty else { return nil }
            let size = try width.flatMap { width in
                try height.map { CGSize(width: try converter.inches(width), height: try converter.inches($0)) }
            }
            return .init(source: source, center: try converter.point(position), size: size)
        }

        var parents: [Int: Int] = [:]
        let places = Dictionary(uniqueKeysWithValues: subgraphs.enumerated().map { ($1._gvid, $0) })
        for (index, object) in subgraphs.enumerated() {
            for child in object.subgraphs ?? [] {
                // json0 writes parents first, so a cycle would point backward.
                guard let place = places[child], place > index, parents.updateValue(index, forKey: place) == nil else { throw broken("invalid subgraph nesting") }
            }
        }
        let groups = try subgraphs.enumerated().map { index, object in
            let isCluster = envelope.clusters && object.bb?.isEmpty == false
            return GraphvizLayoutResult.Group(
                name: object.name, id: object.id.nonEmpty, parent: parents[index],
                frame: isCluster ? try converter.box(object.bb ?? "") : nil,
                label: isCluster ? try label(object.label, at: object.lp, width: object.lwidth, height: object.lheight) : nil,
                nodes: try (object.nodes ?? []).map { id in
                    guard let name = names[id] else { throw broken("a subgraph lists an unknown node") }
                    return name
                })
        }

        var used = Set<Int>()
        let resultEdges = try envelope.expected.map { expected in
            guard let index = expected.edge else {
                guard !expected.routed else { throw broken("a routed edge without geometry") }
                let clusters = Set(groups.map(\.name))
                func end(_ name: String, _ port: String?) -> GraphvizLayoutResult.Endpoint {
                    .init(target: clusters.contains(name) ? .group(name) : .node(name), port: port, clippedBy: nil)
                }
                return GraphvizLayoutResult.Edge(id: nil, tail: end(expected.tail, expected.tailPort), head: end(expected.head, expected.headPort),
                                                 isInvisible: expected.invisible, sections: [], label: nil, externalLabel: nil, headLabel: nil, tailLabel: nil)
            }
            guard edges.indices.contains(index), used.insert(index).inserted else { throw broken("invalid edge reference") }
            let edge = edges[index]
            func end(_ id: Int, _ name: String, _ port: String?, _ clip: String?) throws -> GraphvizLayoutResult.Endpoint {
                guard let target = endpoints[id] else { throw broken("an edge refers to an unknown object") }
                switch target {
                case .node(let found), .group(let found): guard found == name else { throw broken("an edge changed its ends") }
                }
                return .init(target: target, port: port, clippedBy: clip.nonEmpty)
            }
            return GraphvizLayoutResult.Edge(
                id: edge.id.nonEmpty,
                tail: try end(edge.tail, expected.tail, expected.tailPort, edge.ltail),
                head: try end(edge.head, expected.head, expected.headPort, edge.lhead),
                isInvisible: expected.invisible,
                sections: expected.routed ? try converter.route(edge.pos ?? "") : [],
                label: try label(edge.label, at: edge.lp), externalLabel: try label(edge.xlabel, at: edge.xlp),
                headLabel: try label(edge.headlabel, at: edge.head_lp), tailLabel: try label(edge.taillabel, at: edge.tail_lp))
        }
        return GraphvizLayoutResult(
            engine: engine, isDirected: graph.directed, size: converter.size,
            label: try label(graph.label, at: graph.lp, width: graph.lwidth, height: graph.lheight),
            nodes: nodes, groups: groups, edges: resultEdges, routesEdges: envelope.routes, warnings: warnings)
    }

    private static func node(_ object: Object, _ converter: Converter) throws -> GraphvizLayoutResult.Node {
        let center = try converter.point(object.pos ?? "")
        let width = try converter.inches(object.width ?? ""), height = try converter.inches(object.height ?? "")
        let shape = object.shape.nonEmpty ?? "ellipse"
        var fields: [GraphvizLayoutResult.Field] = []
        if shape == "record" || shape == "Mrecord", let rects = object.rects {
            let boxes = try rects.split(separator: " ").map { try converter.box(String($0)) }
            let ports = recordPorts(object.label ?? "")
            guard ports.count == boxes.count else { throw broken("the fields of the record \(object.name) don't match its label") }
            fields = zip(ports, boxes).map { .init(port: $0, frame: $1) }
        }
        let external = object.xlabel.nonEmpty.flatMap { text in object.xlp.nonEmpty.map { (text, $0) } }
        return .init(
            name: object.name, id: object.id.nonEmpty,
            frame: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height),
            shape: shape, label: object.label ?? "\\N",
            externalLabel: try external.map { .init(source: $0, center: try converter.point($1), size: nil) }, fields: fields)
    }

    /// The port of every field in a record label, `nil` for fields without one, in the order of `rects`.
    static func recordPorts(_ label: String) -> [String?] {
        var result: [String?] = []
        var port: String?, name = "", readsPort = false, closedGroup = false
        var escaped = false
        func finish() {
            // A nested {…} already added its own fields.
            if !closedGroup { result.append(port) }
            port = nil
            closedGroup = false
        }
        for character in label {
            if escaped {
                escaped = false
                if readsPort { name.append(character) }
                continue
            }
            switch character {
            case "\\": escaped = true
            case "<" where !readsPort: (readsPort, name) = (true, "")
            case ">" where readsPort:
                readsPort = false
                port = name.split(separator: " ").joined(separator: " ")
            case _ where readsPort: name.append(character)
            case "|": finish()
            case "{": break
            case "}":
                finish()
                closedGroup = true
            default: break
            }
        }
        finish()
        return result
    }

    private static func broken(_ reason: String) -> GraphvizError { .engine("Invalid layout: \(reason)") }

    /// Graphviz's points with y up, relative to a bounding box, to points with y down from its upper left.
    private struct Converter {
        let left, top: Double
        let size: CGSize

        init(bounds: String) throws {
            let b = try Self.numbers(bounds, count: 4)
            let limit = GraphvizOptions.maximumLayoutDimension
            guard (0...limit).contains(b[2] - b[0]), (0...limit).contains(b[3] - b[1]) else { throw broken("invalid or oversized bounds") }
            left = b[0]
            top = b[3]
            size = CGSize(width: b[2] - b[0], height: b[3] - b[1])
        }

        static func numbers(_ text: some StringProtocol, count: Int) throws -> [Double] {
            let values = text.split(separator: ",", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) ?? .nan }
            guard values.count >= count, values.allSatisfy({ $0.isFinite && abs($0) <= maximumCoordinate }) else { throw broken("invalid coordinates") }
            return values
        }

        func point(_ text: some StringProtocol) throws -> CGPoint {
            // `!` marks an input position that was pinned.
            let values = try Self.numbers(text.hasSuffix("!") ? String(text.dropLast()) : String(text), count: 2)
            return CGPoint(x: values[0] - left, y: top - values[1])
        }

        func box(_ text: String) throws -> CGRect {
            let b = try Self.numbers(text, count: 4)
            // Record fields of a turned graph may list their corners the other way around.
            return CGRect(x: min(b[0], b[2]) - left, y: top - max(b[1], b[3]), width: abs(b[2] - b[0]), height: abs(b[3] - b[1]))
        }

        func inches(_ text: String) throws -> Double {
            let points = try Self.numbers(text, count: 1)[0] * 72
            guard (0...GraphvizOptions.maximumLayoutDimension).contains(points) else { throw broken("invalid or oversized box") }
            return points
        }

        /// `[s,x,y] [e,x,y] p0 c c p …`, with `;` between sections.
        func route(_ text: String) throws -> [Section] {
            try text.split(separator: ";", omittingEmptySubsequences: false).map { spline in
                var startTip: CGPoint?, endTip: CGPoint?, points: [CGPoint] = []
                for item in spline.split(separator: " ") {
                    if item.hasPrefix("s,"), points.isEmpty {
                        startTip = try point(item.dropFirst(2))
                    } else if item.hasPrefix("e,"), points.isEmpty {
                        endTip = try point(item.dropFirst(2))
                    } else {
                        points.append(try point(item))
                    }
                }
                guard points.count >= 4, points.count % 3 == 1 else { throw broken("an incomplete route") }
                let curves = stride(from: 1, to: points.count, by: 3).map {
                    GraphvizLayoutResult.Curve(control1: points[$0], control2: points[$0 + 1], end: points[$0 + 2])
                }
                return Section(start: points[0], curves: curves, startTip: startTip, endTip: endTip)
            }
        }

        typealias Section = GraphvizLayoutResult.Section
    }
}

private extension String? {
    var nonEmpty: String? { self?.isEmpty == false ? self : nil }
}
