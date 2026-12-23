// SPDX-License-Identifier: Apache-2.0
import Foundation
#if GRAPHVIZ_LAYOUT_PREVIEW
import CGraphVizBridge
#endif

/// Internal wire model for validating the first bridge round trip.
/// Positions retain the Graphviz coordinate system until GV02.
struct LayoutPreview: Decodable, Sendable {
    struct Object: Decodable, Sendable {
        let _gvid: Int
        let name: String
        let pos: String?
        let width: String?
        let height: String?
        let bb: String?
    }

    struct Edge: Decodable, Sendable {
        let _gvid: Int
        let id: String?
        let tail: Int
        let head: Int
        let pos: String?
        let style: String?
    }

    let bb: String
    let objects: [Object]?
    let edges: [Edge]?

    static func decode(_ data: Data, options: GraphvizOptions) throws -> Self {
        guard data.count <= 16 * 1024 * 1024 else { throw GraphvizError.engine("Oversized layout") }
        let value = try JSONDecoder().decode(Self.self, from: data)
        let bounds = value.bb.split(separator: ",", omittingEmptySubsequences: false)
            .map { Double($0.trimmingCharacters(in: .whitespaces)) ?? .nan }
        let limit = GraphvizOptions.maximumDimension
        guard bounds.count == 4, bounds.allSatisfy({ $0.isFinite }),
              (0...limit).contains(bounds[2] - bounds[0]),
              (0...limit).contains(bounds[3] - bounds[1]) else {
            throw GraphvizError.engine("Invalid or oversized layout bounds")
        }
        let ids = (value.objects ?? []).map { $0._gvid }
        let known = Set(ids)
        let edges = value.edges ?? []
        guard known.count == ids.count, edges.count <= options.maximumEdges,
              edges.allSatisfy({ known.contains($0.tail) && known.contains($0.head) }) else {
            throw GraphvizError.engine("Invalid layout references")
        }
        return value
    }
}

#if GRAPHVIZ_LAYOUT_PREVIEW
// Requires the locally rebuilt bridge. Keep preview symbols out of released clients.
extension GraphvizEngine {
    func layoutPreview(_ source: String, options: GraphvizOptions = .init()) throws -> (LayoutPreview, [String]) {
        guard source.utf8.count <= Self.maximumSourceLength else { throw GraphvizError.tooLong }
        guard options.maximumNodes > 0, options.maximumEdges > 0 else {
            throw GraphvizError.invalidOptions("maximumNodes and maximumEdges must be positive")
        }
        var config = GVZRenderOptions(
            engine: options.layout.bridgeValue, maximum_length: UInt64(Self.maximumSourceLength),
            maximum_nodes: UInt32(clamping: options.maximumNodes),
            maximum_edges: UInt32(clamping: options.maximumEdges),
            maximum_dimension: GraphvizOptions.maximumDimension
        )
        let result = Array(source.utf8).withUnsafeBufferPointer {
            gvz_layout($0.baseAddress, $0.count, &config)
        }
        defer { gvz_result_free(result) }
        func string(_ pointer: UnsafePointer<UInt8>?, _ count: Int) -> String {
            guard let pointer, count > 0 else { return "" }
            return String(decoding: UnsafeBufferPointer(start: pointer, count: count), as: UTF8.self)
        }
        guard Int(gvz_result_status(result)) == GVZ_STATUS_OK else {
            throw GraphvizError.engine(string(gvz_result_message(result), gvz_result_message_length(result)))
        }
        let count = gvz_result_layout_json_length(result)
        guard count > 0, count <= 16 * 1024 * 1024, let pointer = gvz_result_layout_json(result) else {
            throw GraphvizError.engine("Invalid layout buffer")
        }
        let warnings = string(gvz_result_warnings(result), gvz_result_warnings_length(result))
        return (try LayoutPreview.decode(Data(bytes: pointer, count: count), options: options),
                warnings.split(separator: "\n").map(String.init))
    }
}
#endif
