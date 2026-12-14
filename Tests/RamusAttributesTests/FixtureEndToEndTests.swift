// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
//
// End-to-end: open Fixtures/*.rsf with the real storage engine (FileIEngineImpl + JournaledEngine,
// and the MemoryDatabase stack), then check values and hierarchy through the plugins and RowSet
// against expectations computed straight from the XML table dumps.

import XCTest
import RamusCore
@testable import RamusAttributes

final class FixtureEndToEndTests: XCTestCase {
    private func openEngine(_ rsf: URL) throws -> (JournaledEngine, PluginFactory) {
        let factory = PluginFactory(plugins: SimpleAttributePluginSuit().plugins())
        let impl = FileIEngineImpl(id: 0, pluginFactory: factory, sessionPath: nil)
        try impl.open(rsf, ignoreFileVersion: true)
        let pf = PersistentFactory(prefix: "ramus_", plugins: factory.attributePlugins)
        pf.rebuild()
        let je = JournaledEngine(pluginFactory: factory, delegate: impl, rows: pf.rows,
                                 journalFactory: DirectoryJournalFactory(directory: nil), accessRules: impl.accessor)
        je.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: factory)
        return (je, factory)
    }

    /// Pre-order element ids of a qualifier computed from elements.xml + attribute_hierarchicals.xml
    /// (well-formed previous chains only).
    private func expectedOutline(_ rsf: URL, qualifierId: Int, hierarchicalAttributeId: Int) throws -> [Int] {
        let elements = try Fixtures.table(rsf, "data/elements.xml")
            .filter { Int($0["QUALIFIER_ID"] ?? "") == qualifierId }.compactMap { Int($0["ELEMENT_ID"] ?? "") }
        let ids = Set(elements)
        var hp: [Int: (parent: Int, prev: Int)] = [:]
        for r in try Fixtures.table(rsf, "data/Core/attribute_hierarchicals.xml")
            where Int(r["ATTRIBUTE_ID"] ?? "") == hierarchicalAttributeId {
            guard let e = Int(r["ELEMENT_ID"] ?? ""), ids.contains(e) else { continue }
            hp[e] = (Int(r["PARENT_ELEMENT_ID"] ?? "") ?? -1, Int(r["PREVIOUS_ELEMENT_ID"] ?? "") ?? -1)
        }
        func parent(_ e: Int) -> Int {
            let p = hp[e]?.parent ?? -1
            return ids.contains(p) && p != e ? p : -1
        }
        var out: [Int] = []
        func walk(_ p: Int) {
            let children = elements.filter { parent($0) == p }
            var prev = -1
            var left = Set(children)
            while let next = children.first(where: { left.contains($0) && hp[$0]?.prev == prev }) {
                out.append(next)
                left.remove(next)
                walk(next)
                prev = next
            }
            for c in children where left.contains(c) { out.append(c); walk(c) } // broken chains: appended
        }
        walk(-1)
        return out
    }

    func testOpenFixturesThroughPluginsAndRowSet() throws {
        XCTAssertFalse(Fixtures.all.isEmpty)
        for rsf in Fixtures.all {
            let (engine, factory) = try openEngine(rsf)
            defer { factory.clear() }
            let name = rsf.lastPathComponent
            // StandardAttributesPlugin found the existing system qualifiers instead of creating them.
            let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
            XCTAssertEqual(qq.name, "QualifiersQualifier", name)
            XCTAssertEqual(engine.systemQualifiers().filter { $0.name == "QualifiersQualifier" }.count, 1, name)
            let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
            XCTAssertEqual(h.name, "HierarchicalAttribute")

            let fileQualifiers = try Fixtures.table(rsf, "data/qualifiers.xml")
            let userQualifiers = engine.qualifiers()
            XCTAssertEqual(userQualifiers.count, fileQualifiers.filter { $0["QUALIFIER_SYSTEM"] == "FALSE" }.count, name)

            // Mirror elements of the qualifiers-qualifier point at real qualifiers.
            for e in engine.elements(qualifierId: qq.id) {
                if let qid = StandardAttributesPlugin.qualifierId(engine, element: e) {
                    XCTAssertNotNil(engine.qualifier(withId: qid), "\(name): mirror \(e.id)")
                }
            }

            let texts = try Fixtures.table(rsf, "data/Core/attribute_texts.xml")
            var checkedValues = 0
            for q in userQualifiers {
                let rs = RowSet(engine: engine, qualifier: q, attributes: q.attributes, readOnly: true)
                defer { rs.close() }
                let expected = try expectedOutline(rsf, qualifierId: q.id, hierarchicalAttributeId: h.id)
                XCTAssertEqual(rs.allRows().map { $0.elementId }, expected, "\(name): \(q.name)")
                // Text values via the Core.Text converter equal the XML dump.
                for a in q.attributes where a.attributeType.description == "Core.Text" {
                    for row in rs.allRows().prefix(20) {
                        let xml = texts.first { Int($0["ATTRIBUTE_ID"] ?? "") == a.id && Int($0["ELEMENT_ID"] ?? "") == row.elementId }
                        XCTAssertEqual(row.attribute(a) as? String, xml?["VALUE"], "\(name): \(q.name) e\(row.elementId)")
                        checkedValues += 1
                    }
                }
                // Codes are "1", "1.1", ... and unique.
                let codes = rs.allRows().map { $0.code }
                XCTAssertEqual(Set(codes).count, codes.count, "\(name): \(q.name)")
            }
            XCTAssertGreaterThan(checkedValues, 0, name)
        }
    }

    func testModelExampleSpecificValues() throws {
        let rsf = Fixtures.url("Model example.rsf")
        let (engine, factory) = try openEngine(rsf)
        defer { factory.clear() }
        // Attribute 45 "Персонал-Документы" is a user ElementList.
        guard let link = engine.attribute(withId: 45) else { return XCTFail("attribute 45") }
        XCTAssertEqual(link.attributeType.description, "Core.ElementList")
        let prop = engine.attributeValue(element: nil, attribute: link) as? ElementListPropertyPersistent
        XCTAssertNotNil(prop)
        let rows = try Fixtures.table(rsf, "data/Core/attribute_element_lists.xml").filter { $0["ATTRIBUTE_ID"] == "45" }
        if let first = rows.first, let e1 = Int(first["ELEMENT1_ID"] ?? ""), let element = engine.element(withId: e1) {
            let list = engine.attributeValue(element: element, attribute: link) as? [ElementListPersistent]
            let expected = rows.filter { Int($0["ELEMENT1_ID"] ?? "") == e1 }.compactMap { Int($0["ELEMENT2_ID"] ?? "") }.sorted()
            XCTAssertEqual(list?.map { $0.element2Id }, expected)
        }
        // Attribute 37 "Описание" is an HTMLText stored as a stream.
        if let html = engine.attribute(withId: 37) {
            XCTAssertEqual(html.attributeType.description, "Core.HTMLText")
            XCTAssertFalse(html.attributeType.isLight)
        }
        // Mirror element of attribute 38 carries its type name.
        if let a38 = engine.attribute(withId: 38), let mirror = StandardAttributesPlugin.element(engine, forAttribute: a38) {
            XCTAssertEqual(engine.attributeValue(element: mirror, attribute: StandardAttributesPlugin.attributeTypeNameAttribute(engine)) as? String,
                           "Core.Text")
        }
    }

    func testMemoryDatabaseStack() throws {
        PluginRegistry.removeAll()
        RamusAttributes.registerPlugins()
        // The fixture needs Eval.Function (RamusEval's plugin); a stand-in goes in through the hook.
        SimpleAttributePluginSuit.functionPluginFactory = { StandInFunctionPlugin() }
        SimpleAttributePluginSuit.evalPluginFactory = { StandInEvalPlugin() }
        defer {
            SimpleAttributePluginSuit.evalPluginFactory = nil
            PluginRegistry.removeAll()
            SimpleAttributePluginSuit.functionPluginFactory = nil
        }
        // Empty database: system qualifiers are created by StandardAttributesPlugin.
        let empty = try MemoryDatabase()
        XCTAssertNotNil(empty.engine(named: nil).systemQualifier(named: "QualifiersQualifier"))
        empty.pluginFactory.clear()
        // The fixtures also hold IDEF0 data (RamusIDEF0 plugins aren't linked here), so skip the
        // strict plugin-version check like Java's ignoreFileVersion.
        final class Lenient: MemoryDatabase { override var isIgnoreUnregisteredPlugins: Bool { true } }
        let db = try Lenient(file: Fixtures.url("Model example.rsf"))
        let engine = db.engine(named: nil)
        XCTAssertTrue(engine is Journaled)
        XCTAssertTrue(engine.pluginProperty(pluginName: "Core", key: "PluginFactory") is PluginFactory)
        XCTAssertEqual(db.pluginFactory.plugins.filter { $0 is StandardAttributesPlugin }.count, 1, "suit not loaded twice")
        let q = engine.qualifiers().first!
        // RowSet over the JournaledEngine (the transactional facet needs the PHASE-B journal only
        // when it has to write).
        let rs = RowSet(engine: db.journaledEngine, qualifier: q, attributes: q.attributes, readOnly: true)
        XCTAssertFalse(rs.allRows().isEmpty)
        rs.close()
        db.pluginFactory.clear()
    }
}

/// Test stand-in for RamusEval's `com.ramussoft.eval.FunctionPlugin` (schema as in the fixtures).
final class StandInFunctionPersistent: AbstractPersistent {
    var function: String?
    var qualifierAttributeId: Int = 0
    var autochange: Int = 0
    var qualifierTableAttributeId: Int = 0

    override class var schema: PersistentSchema {
        .define(StandInFunctionPersistent.self, javaClass: "com.ramussoft.eval.FunctionPersistent",
                table: "functions", fields: [
                    .text("function", id: 2, \.function),
                    .long("qualifierAttributeId", id: 3, \.qualifierAttributeId, primary: true),
                    .integer("autochange", id: 4, \.autochange),
                    .long("qualifierTableAttributeId", id: 5, \.qualifierTableAttributeId, primary: true),
                ])
    }
}

final class StandInFunctionPlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toObject(_ p: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? { p.first ?? [] }
        override func toPersistents(_ o: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            [(o as? [Persistent]) ?? []]
        }
    }
    override var name: String { "Eval" }
    override var typeName: String { "Function" }
    override var isSystem: Bool { true }
    override var isLight: Bool { false }
    override var attributePersistents: [Persistent.Type] { [StandInFunctionPersistent.self] }
    override var attributeConverter: AttributeConverter { Converter() }
}

final class StandInEvalPlugin: AbstractPlugin {
    override var name: String { "Eval" }
}
