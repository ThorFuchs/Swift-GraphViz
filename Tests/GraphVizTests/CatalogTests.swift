// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphViz
import Testing
import VectorKit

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

@Suite struct CatalogTests {
    @Test func manifestIsComplete() throws {
        let catalog = try Catalog.load()
        #expect(catalog.schemaVersion == 1)
        #expect(catalog.engine == "graphviz")
        #expect(catalog.tiers == ["simple", "advanced", "showcase"])
        #expect(Set(catalog.types.map(\.id)).count == catalog.types.count, "type ids are unique")
        for layout in GraphvizLayout.allCases {
            #expect(catalog.types.contains { $0.id == layout.rawValue }, "a type for \(layout)")
        }
        for type in catalog.types {
            #expect(type.examples.prefix(catalog.tiers.count).map(\.tier) == catalog.tiers.map(Optional.some), "\(type.id) has one example per tier, in order")
            #expect(type.examples.dropFirst(catalog.tiers.count).allSatisfy { $0.tier == nil }, "\(type.id) lists its variations after the tiers")
            #expect(!type.title.isEmpty && !type.symbol.isEmpty && !type.summary.isEmpty)
            for example in type.examples {
                let name = (example.file as NSString).lastPathComponent
                #expect(example.file.hasPrefix(type.id + "/"), "\(example.file) is in its type's folder")
                #expect(name.hasPrefix((example.tier ?? "variation") + "-") && name.hasSuffix(".dot"), "\(example.file)")
                #expect((2...6).contains(example.features.count), "\(example.file) lists 2-6 features")
                #expect(!example.title.isEmpty && !example.summary.isEmpty)
                #expect(FileManager.default.fileExists(atPath: Catalog.directory.appendingPathComponent(example.file).path))
            }
        }
    }

    @Test func everyFileIsListed() throws {
        let listed = Set(try Catalog.load().types.flatMap(\.examples).map(\.file))
        let enumerator = try #require(FileManager.default.enumerator(atPath: Catalog.directory.path))
        let onDisk = Set(enumerator.compactMap { $0 as? String }.filter { $0.hasSuffix(".dot") })
        #expect(onDisk == listed)
    }

    @Test(arguments: Catalog.examples)
    func exampleRenders(_ example: Catalog.Example) throws {
        let source = try Catalog.source(of: example)
        let drawing = try GraphvizEngine().svg(source, options: GraphvizOptions(layout: example.layout))
        #expect(drawing.svg.hasPrefix("<svg"))
        #expect(drawing.size.width > 10 && drawing.size.height > 10)
        #expect(drawing.warnings.isEmpty, "\(drawing.warnings)")
        let pdf = try drawing.pdf()
        #expect(pdf.data.starts(with: Array("%PDF".utf8)))
        #expect(pdf.data.count > 500)
    }
}
