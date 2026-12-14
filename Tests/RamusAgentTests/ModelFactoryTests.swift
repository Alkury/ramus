// Part of Ramus for macOS, GPL-3.0.
import Foundation
import RamusCore
import RamusIDEF0
import RamusWorkspace
import XCTest
@testable import RamusAgent

final class ModelFactoryTests: XCTestCase {
    func testWizardProjectRoundTrip() throws {
        RamusRuntime.registerAll()
        let doc = try RamusDocument.new()
        defer { doc.close() }
        let data = NewProjectData(author: "A. Analyst", projectName: "Retail", modelName: "Sales", usedAt: "HQ",
                                  definition: "How we sell", diagramType: .idef0, catalogs: ["Roles", "Systems"], owners: ["Roles"])
        let m = try ModelFactory.createProject(document: doc, data: data)
        XCTAssertEqual(m.topActivity?.name, "Sales")
        XCTAssertEqual(m.root.projectOptions.projectAutor, "A. Analyst")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wizard-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: url) }
        try doc.save(to: url)

        let (re, _) = try RamusRuntime.open(url)
        defer { re.close() }
        let q = try XCTUnwrap(IDEF0Models.models(re.engine).first)
        let root = try XCTUnwrap(IDEF0Models.root(q, engine: re.engine))
        XCTAssertEqual(root.projectOptions.projectName, "Retail")
        XCTAssertEqual(root.projectOptions.usedAt, "HQ")
        let a0 = try XCTUnwrap(root.childFunctions.first)
        let kit = DiagramEditor.frameKit(for: a0, dataPlugin: IDEF0Models.dataPlugin(q, engine: re.engine))
        XCTAssertEqual(kit.project, "Retail")
        let names = Set(re.engine.qualifiers().filter { !$0.isSystem }.map(\.name))
        XCTAssertTrue(names.isSuperset(of: ["Roles", "Systems"]), "\(names)")
        let roles = try XCTUnwrap(re.engine.qualifiers().first { $0.name == "Roles" })
        XCTAssertGreaterThanOrEqual(roles.attributeForName, 0)
        let owners = IDEF0Models.dataPlugin(q, engine: re.engine).nDataPlugin.property(DataPluginConstants.propertyOuners) ?? ""
        XCTAssertEqual(owners.split(separator: " ").count, 1)
    }
}
