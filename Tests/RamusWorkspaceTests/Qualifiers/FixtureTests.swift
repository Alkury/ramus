// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Real-fixture tests: Fixtures/Enterprise activity.rsf through the
// qualifier view-models.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class FixtureTests: QualifierTestCase {
    /// Pre-order "code name" computed straight from the engine's hierarchy values (independent of RowSet).
    func expectedOutline(_ q: Qualifier) -> [String] {
        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        let elements = engine.elements(qualifierId: q.id).sorted { $0.id < $1.id }
        let ids = Set(elements.map(\.id))
        var hp: [Int: (parent: Int, prev: Int)] = [:]
        for e in elements {
            if let p = engine.attributeValue(element: e, attribute: h) as? HierarchicalPersistent {
                hp[e.id] = (p.parentElementId, p.previousElementId)
            }
        }
        let nameAttr = engine.attribute(withId: q.attributeForName)
        func name(_ id: Int) -> String {
            guard let e = engine.element(withId: id) else { return "" }
            if let a = nameAttr, let v = engine.attributeValue(element: e, attribute: a) { return "\(v)" }
            return e.name
        }
        func parent(_ e: Int) -> Int {
            let p = hp[e]?.parent ?? -1
            return ids.contains(p) && p != e ? p : -1
        }
        var out: [String] = []
        func walk(_ p: Int, _ prefix: String) {
            let children = elements.map(\.id).filter { parent($0) == p }
            var prev = -1
            var left = children
            var n = 0
            func emit(_ c: Int) {
                n += 1
                let code = prefix.isEmpty ? "\(n)" : prefix + ".\(n)"
                out.append("\(code) \(name(c))")
                walk(c, code)
            }
            while let next = left.first(where: { hp[$0]?.prev == prev }) {
                left.removeAll { $0 == next }
                emit(next)
                prev = next
            }
            for c in left { emit(c) }
        }
        walk(-1, "")
        return out
    }

    func testCatalogTreeMatchesFile() throws {
        try openFixture()
        let tree = QualifierTreeModel(engine: engine, accessRules: rules, language: .english)
        defer { tree.close() }
        tree.table.expandAll()
        let rows = tree.rows
        XCTAssertEqual(tree.table.columns.first?.title, "Name")
        // every user qualifier appears exactly once as a leaf (folders have children)
        let leafNames = rows.filter { !$0.hasChildren }.map(\.title).sorted()
        let userNames = engine.qualifiers().map(\.name)
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        XCTAssertEqual(rows.count, engine.elements(qualifierId: qq.id).count)
        for row in rows where !row.hasChildren {
            XCTAssertEqual(tree.qualifier(forElement: row.elementId!)?.name, row.title)
        }
        XCTAssertTrue(Set(leafNames).isSubset(of: Set(userNames)))
        // "Enterprise activity" (the IDEF0 model qualifier) has no catalog row in the file.
        XCTAssertFalse(rows.contains { $0.title == "Enterprise activity" })
        XCTAssertEqual(rows.map { "\($0.code) \($0.title)" }, expectedOutline(StandardAttributesPlugin.qualifiersQualifier(engine)))
        let infra = try XCTUnwrap(rows.first { $0.title == "Infrastructure" })
        XCTAssertTrue(infra.hasChildren)
        tree.table.select(elementIds: [infra.elementId!])
        XCTAssertFalse(tree.isEnabled(.openQualifier))
        XCTAssertFalse(tree.isEnabled(.deleteElement))
        let cons = try XCTUnwrap(rows.first { $0.title == "Constructions" })
        tree.table.select(elementIds: [cons.elementId!])
        XCTAssertTrue(tree.isEnabled(.openQualifier))
        XCTAssertEqual(tree.catalogsToOpen().map(\.name), ["Constructions"])
    }

    func testEveryCatalogTableMatchesFile() throws {
        try openFixture()
        for q in engine.qualifiers() {
            let m = ElementTableModel(engine: engine, accessRules: rules, qualifier: q,
                                      options: .init(settingsViewClassName: nil, language: .english))
            m.expandAll()
            XCTAssertEqual(m.rows.map { "\($0.code) \($0.title)" }, expectedOutline(q), q.name)
            XCTAssertEqual(m.rows.count, engine.elements(qualifierId: q.id).count, q.name)
            XCTAssertEqual(m.columns.first?.id, q.attributeForName, q.name)
            m.close()
        }
    }

    func testSavedViewSettingsAreRead() throws {
        try openFixture()
        let q = try XCTUnwrap(engine.qualifier(withId: 11))
        let m = ElementTableModel(engine: engine, accessRules: rules, qualifier: q)
        defer { m.close() }
        XCTAssertEqual(m.settingsPath, "/user/gui/table/view/com.ramussoft.gui.qualifier.QualifierPlugin$1$2.11.xml")
        XCTAssertEqual(m.settings.activeHierarchy, -1)
        XCTAssertEqual(m.settings.legacyColumnWidths["Name"], 1600)
        XCTAssertEqual(m.columns.first?.width, 1600)
    }

    func testStructuralOperationsUndoRedoOnFixture() throws {
        try openFixture()
        let q = try XCTUnwrap(engine.qualifier(named: "Enterprise activity"))
        let m = ElementTableModel(engine: engine, accessRules: rules, qualifier: q,
                                  options: .init(settingsViewClassName: nil, language: .english))
        defer { m.close() }
        m.expandAll()
        let original = expectedOutline(q)
        XCTAssertEqual(modelOutline(m), original)
        func roundTrip(_ name: String, _ op: () -> Bool) {
            let before = expectedOutline(q)
            XCTAssertTrue(op(), name)
            let after = expectedOutline(q)
            XCTAssertNotEqual(after, before, name)
            XCTAssertEqual(modelOutline(m), after, name + " model")
            undo()
            XCTAssertEqual(expectedOutline(q), before, name + " undo")
            XCTAssertEqual(modelOutline(m), before, name + " undo model")
            redo()
            XCTAssertEqual(expectedOutline(q), after, name + " redo")
            XCTAssertEqual(modelOutline(m), after, name + " redo model")
            undo()
        }
        let all = m.rowSet.allRows()
        let withSiblings = try XCTUnwrap(all.first { r in (r.parent?.childCount ?? 0) > 2 && r.parent!.index(of: r) == 1 })
        roundTrip("up") { m.select(elementIds: [withSiblings.elementId]); return m.moveSelection(.up) }
        roundTrip("down") { m.select(elementIds: [withSiblings.elementId]); return m.moveSelection(.down) }
        roundTrip("right") { m.select(elementIds: [withSiblings.elementId]); return m.moveSelection(.right) }
        let nested = try XCTUnwrap(all.first { $0.parent?.parent != nil })
        roundTrip("left") { m.select(elementIds: [nested.elementId]); return m.moveSelection(.left) }
        roundTrip("add") { m.select(elementIds: [withSiblings.elementId]); return m.addElement() != nil }
        roundTrip("add child") { m.select(elementIds: [withSiblings.elementId]); return m.addChildElement() != nil }
        roundTrip("insert") { m.select(elementIds: [withSiblings.elementId]); return m.insertElement() != nil }
        roundTrip("sort") { m.sortByName(); return true }
        let leaf = try XCTUnwrap(all.last { $0.childCount == 0 })
        roundTrip("delete") { m.confirmDelete(m.delete(ids: [leaf.elementId])) }
        roundTrip("rename") { m.rename(elementId: leaf.elementId, to: "Renamed", allowDuplicateName: true) == .applied }
        roundTrip("drop") { m.drop(ids: [leaf.elementId], target: .on(elementId: all[0].elementId)) }
        XCTAssertEqual(expectedOutline(q), original)
        XCTAssertEqual(modelOutline(m), original)
    }
}
