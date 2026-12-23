// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphViz
import Testing

/// The example catalogue in `Examples/Catalog`, which Swift-Diagram-Gallery copies.
struct Catalog: Decodable {
    struct Example: Decodable, Sendable, CustomTestStringConvertible {
        let file: String
        let tier: String?
        let title: String
        let summary: String
        let features: [String]
        let darkSafe: Bool
        let layout: GraphvizLayout

        var testDescription: String { file }
    }

    struct ExampleType: Decodable {
        let id: String
        let title: String
        let symbol: String
        let summary: String
        let examples: [Example]
    }

    let schemaVersion: Int
    let engine: String
    let tiers: [String]
    let types: [ExampleType]

    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Examples/Catalog")

    static func load() throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: directory.appendingPathComponent("catalog.json")))
    }

    static var examples: [Example] {
        (try? load().types.flatMap(\.examples)) ?? []
    }

    static func source(of example: Example) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(example.file), encoding: .utf8)
    }
}
