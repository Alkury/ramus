// Part of Ramus for macOS, GPL-3.0.
import Foundation
import RamusCore
import XCTest
@testable import RamusAgent

final class CatalogTransferTests: XCTestCase {
    func testExportThenImport() throws {
        RamusRuntime.registerAll()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/Enterprise activity.rsf")
        let (src, _) = try RamusRuntime.open(fixture)
        defer { src.close() }
        let qs = src.engine.qualifiers().filter { ["Documents", "Manpower"].contains($0.name) }
        XCTAssertEqual(qs.count, 2)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("catalogs-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: out) }
        let r = try CatalogTransfer.export(qs, from: src.engine, to: out)
        XCTAssertEqual(Set(r.catalogs), ["Documents", "Manpower"])
        XCTAssertEqual(r.created, 34 + 13)

        // The exported file holds both catalogs with their item trees.
        let (exported, list) = try CatalogTransfer.catalogs(in: out)
        defer { exported.close() }
        XCTAssertEqual(Set(list.map(\.name)), ["Documents", "Manpower"])
        let docs = try XCTUnwrap(list.first { $0.name == "Documents" })
        XCTAssertEqual(exported.engine.elements(qualifierId: docs.id).count, 34)
        XCTAssertNotNil(exported.engine.elements(qualifierId: docs.id).first { $0.name == "Regulatory legal documents" })

        // Import into a fresh model; a second import with "skip" creates nothing new.
        let dst = try RamusDocument.new()
        defer { dst.close() }
        let first = try CatalogTransfer.copy(list, from: exported.engine, to: dst.engine, rules: dst.accessRules)
        XCTAssertEqual(first.created, 47)
        let second = try CatalogTransfer.copy(list, from: exported.engine, to: dst.engine, rules: dst.accessRules,
                                              options: .init(updateExisting: false))
        XCTAssertEqual(second.created, 0)
        let dd = try XCTUnwrap(dst.engine.qualifiers().first { $0.name == "Documents" })
        XCTAssertEqual(dst.engine.elements(qualifierId: dd.id).count, 34)
    }
}
