// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusAttributes

final class RowSetTests: XCTestCase {
    private var engine: TestEngine!
    private var factory: PluginFactory!
    private var nameA: Attribute!
    private var q: Qualifier!
    private var h: Attribute!

    override func setUp() {
        super.setUp()
        (engine, factory) = makeTestEngine()
        nameA = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        nameA.name = "Name"
        engine.updateAttribute(nameA)
        q = makeQualifier(engine, name: "Things", nameAttribute: nameA)
        h = StandardAttributesPlugin.hierarchicalAttribute(engine)
    }

    override func tearDown() {
        RowSet.elementLoadFilters = []
        factory.clear()
        engine = nil
        super.tearDown()
    }

    @discardableResult
    private func element(_ name: String, parent: Int = -1, previous: Int = -1) -> Element {
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: nameA, value: name)
        engine.setAttributeValue(element: e, attribute: h, value: HierarchicalPersistent(parentElementId: parent, previousElementId: previous))
        return e
    }

    private func outline(_ rs: RowSet) -> [String] { rs.allRows().map { "\($0.code) \($0.name)" } }

    func testBuildsTreeFromPreviousChain() {
        // Created out of order; ids are assigned in creation order.
        let e = engine.createElement(qualifierId: q.id)       // E
        let c = engine.createElement(qualifierId: q.id)       // C
        let a = engine.createElement(qualifierId: q.id)       // A
        let d = engine.createElement(qualifierId: q.id)       // D
        let b = engine.createElement(qualifierId: q.id)       // B
        func set(_ el: Element, _ name: String, _ parent: Element?, _ prev: Element?) {
            engine.setAttributeValue(element: el, attribute: nameA, value: name)
            engine.setAttributeValue(element: el, attribute: h,
                                     value: HierarchicalPersistent(parentElementId: parent?.id ?? -1, previousElementId: prev?.id ?? -1))
        }
        set(a, "A", nil, nil); set(b, "B", nil, a); set(e, "E", nil, b); set(c, "C", a, nil); set(d, "D", a, c)
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        XCTAssertEqual(outline(rs), ["1 A", "1.1 C", "1.2 D", "2 B", "3 E"])
        XCTAssertEqual(rs.root.name, "Things")
        XCTAssertTrue(rs.root is RowSet.RootRow)
        XCTAssertEqual(rs.findRow(d.id)?.parent?.elementId, a.id)
        XCTAssertEqual(rs.findRow(named: "E")?.elementId, e.id)
        XCTAssertEqual(rs.attributesWithH.map { $0.id }, [h.id, nameA.id])
        XCTAssertEqual(rs.findRow(b.id)?.attribute(at: 0) as? String, "B")
        XCTAssertEqual(rs.attributeIndex(nameA), 1)
        XCTAssertEqual(rs.attributeIndex(Attribute(id: 12345)), -1)
        XCTAssertEqual(rs.findRow(a.id)?.id, 1)
        XCTAssertEqual(rs.root.id, 0)
    }

    func testRowsWithoutHierarchyGetOneInATransaction() {
        let e1 = engine.createElement(qualifierId: q.id)
        let e2 = engine.createElement(qualifierId: q.id)
        let commitsBefore = engine.commits
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        XCTAssertEqual(rs.root.childCount, 2)
        XCTAssertEqual(engine.commits - commitsBefore, 2, "each missing hierarchy value is written in its own transaction")
        let hps = [e1, e2].map { engine.attributeValue(element: $0, attribute: h) as? HierarchicalPersistent }
        XCTAssertTrue(hps.allSatisfy { $0?.parentElementId == -1 })
        // The first row Java visited becomes the "root" (previous -1); the other points to it.
        let prevs = hps.map { $0!.previousElementId }.sorted()
        XCTAssertTrue(prevs == [-1, e1.id] || prevs == [-1, e2.id], "\(prevs)")
        XCTAssertEqual(rs.root.children.first?.hierarchicalPersistent?.previousElementId, -1)
    }

    func testCreateMoveAndDeleteRows() {
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        var added: [(Int, Int)] = []
        var createdByRowSet: [Int] = []
        let listener = RowChildAdapter(added: { parent, row, index in added.append((parent.elementId, index)) },
                                       addedByThisRowSet: { createdByRowSet.append($0.elementId) })
        rs.addRowChildListener(listener)
        var named: [Int] = []
        let r1 = rs.createRow(nil) { named.append($0.id) }
        r1.setName("one")
        let r2 = rs.createRow(nil)
        r2.setName("two")
        let r3 = rs.createRow(nil)
        r3.setName("three")
        let child = rs.createRow(r1)
        child.setAttribute(nameA, "child")
        XCTAssertEqual(named, [r1.elementId])
        XCTAssertEqual(createdByRowSet, [r1, r2, r3, child].map { $0.elementId })
        XCTAssertEqual(outline(rs), ["1 one", "1.1 child", "2 two", "3 three"])
        XCTAssertEqual(added.last?.0, r1.elementId)
        XCTAssertEqual(engine.transactionDepth, 0)

        // Move "three" under "two" through the row API (engine event moves it in the tree).
        r3.setParent(r2)
        XCTAssertEqual(outline(rs), ["1 one", "1.1 child", "2 two", "2.1 three"])

        rs.deleteRow(child)
        // Deleting "one" re-links "two" to the previous of "one".
        rs.deleteRow(r1)
        XCTAssertEqual(outline(rs).first, "1 two")
        XCTAssertEqual((engine.attributeValue(element: r2.element, attribute: h) as? HierarchicalPersistent)?.previousElementId, -1)
        XCTAssertNil(rs.findRow(r1.elementId))
        rs.removeRowChildListener(listener)

        // A fresh RowSet sees the same tree from storage.
        let rs2 = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        XCTAssertEqual(outline(rs2), outline(rs))
        rs2.close()
    }

    func testRowSetFollowsValueAndNameChanges() {
        let e = element("old")
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        final class Hook: RowSet {
            var changes: [String] = []
            override func attributeChanged(_ row: Row, _ attribute: Attribute, newValue: Any?, oldValue: Any?, journaled: Bool) {
                changes.append("\(oldValue ?? "nil")->\(newValue ?? "nil")")
            }
        }
        let hook = Hook(engine: engine, qualifier: q, attributes: [nameA])
        defer { hook.close() }
        engine.setAttributeValue(element: e, attribute: nameA, value: "new")
        XCTAssertEqual(rs.findRow(e.id)?.name, "new")
        XCTAssertEqual(rs.findRow(e.id)?.element?.name, "new", "updateElement() on name attribute change")
        XCTAssertEqual(hook.changes, ["old->new"])
        // Readonly row sets don't listen.
        let ro = RowSet(engine: engine, qualifier: q, attributes: [nameA], readOnly: true)
        engine.setAttributeValue(element: e, attribute: nameA, value: "newer")
        XCTAssertEqual(ro.findRow(e.id)?.name, "new")
        ro.close()
    }

    func testNonLightAttributesAreNotCached() {
        let html = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "HTMLText"))
        let long = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
        let e = element("x")
        engine.setAttributeValue(element: e, attribute: html, value: HTMLPage(data: Data("p".utf8), path: nil))
        engine.setAttributeValue(element: e, attribute: long, value: 5)
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA, html, long])
        defer { rs.close() }
        let row = rs.findRow(e.id)!
        XCTAssertNil(row.objects[2], "non-light slot stays empty")
        XCTAssertEqual(row.objects[3] as? Int, 5, "light values keep their positions")
        XCTAssertEqual((row.attribute(html) as? HTMLPage)?.description, "p")
        XCTAssertEqual(row.attribute(at: 2) as? Int, 5)
    }

    func testSortByNameUsesNumericPrefix() {
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        for n in ["Beta", "10 b", "2 a", "alpha"] { rs.createRow(nil).setName(n) }
        rs.sortByName()
        XCTAssertEqual(rs.allRows().map { $0.name }, ["2 a", "10 b", "alpha", "Beta"])
    }

    func testRowMover() {
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        let rows = ["a", "b", "c", "d"].map { n -> Row in let r = rs.createRow(nil); r.setName(n); return r }
        // Indent "b" under "a".
        RowMover(base: rs.root, group: rows, selected: [1], accessor: AllowAllAccessRules(), rowSet: rs).moveRight()
        XCTAssertEqual(outline(rs), ["1 a", "1.1 b", "2 c", "3 d"])
        // Move "d" to the top.
        var group = rs.allRows()
        RowMover(base: rs.root, group: group, selected: [3], accessor: AllowAllAccessRules(), rowSet: rs).insert(0)
        XCTAssertEqual(outline(rs), ["1 d", "2 a", "2.1 b", "3 c"])
        // Drop "c" on "b".
        group = rs.allRows()
        RowMover(base: rs.root, group: group, selected: [3], accessor: AllowAllAccessRules(), rowSet: rs).on(2)
        XCTAssertEqual(outline(rs), ["1 d", "2 a", "2.1 b", "2.1.1 c"])
        // Can't drop a row into its own branch.
        group = rs.allRows()
        RowMover(base: rs.root, group: group, selected: [1], accessor: AllowAllAccessRules(), rowSet: rs).on(3)
        XCTAssertEqual(outline(rs), ["1 d", "2 a", "2.1 b", "2.1.1 c"])
        // Read-only rows are not moved.
        final class ReadOnly: AllowAllAccessRules { override func canUpdateElement(_ e: Int, attributeId: Int) -> Bool { false } }
        group = rs.allRows()
        RowMover(base: rs.root, group: group, selected: [0], accessor: ReadOnly(), rowSet: rs).insert(4)
        XCTAssertEqual(outline(rs).first, "1 d")
        XCTAssertFalse(RowMover.isEducational)
    }

    func testElementLoadFilter() {
        final class HideSecret: ElementLoadFilter {
            func load(_ element: Element?, rowSet: RowSet) -> Bool { element?.name != "secret" }
        }
        element("visible")
        element("secret", previous: -1)
        RowSet.elementLoadFilters = [HideSecret()]
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        XCTAssertEqual(rs.allRows().map { $0.name }, ["visible"])
        XCTAssertEqual(rs.rowHash.count, 2, "filtered rows stay registered")
    }

    func testElementListenersAreNotifiedLastAddedFirst() {
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        var order: [String] = []
        let l1 = ElementAdapter(elementCreated: { _ in order.append("first") })
        let l2 = ElementAdapter(elementCreated: { _ in order.append("second") })
        rs.addElementListener(l1)
        rs.addElementListener(l2)
        rs.createRow(nil)
        XCTAssertEqual(order, ["second", "first"])
        rs.removeElementListener(l2)
        XCTAssertEqual(rs.elementListeners().count, 1)
    }

    func testDeletedElementLeavesTree() {
        let a = element("a")
        let b = element("b", previous: a.id)
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        defer { rs.close() }
        engine.deleteElement(id: a.id)
        XCTAssertEqual(rs.allRows().map { $0.elementId }, [b.id])
        rs.refresh()
        XCTAssertEqual(rs.allRows().map { $0.elementId }, [b.id])
    }

    func testSetRowQualifier() {
        let other = makeQualifier(engine, name: "Other", nameAttribute: nameA)
        let x = element("x")
        let rs = RowSet(engine: engine, qualifier: q, attributes: [nameA])
        let row = rs.findRow(x.id)!
        rs.setRowQualifier(row, other)
        rs.close()
        XCTAssertEqual(engine.qualifierId(forElement: x.id), other.id)
        let rs2 = RowSet(engine: engine, qualifier: other, attributes: [nameA])
        XCTAssertEqual(rs2.allRows().map { $0.name }, ["x"])
        rs2.close()
    }

    // MARK: Helpers with Java semantics

    func testJavaHashtableIterationOrder() {
        var t = JavaHashtable<Int, Int>(hash: JavaHash.long)
        for k in 1...5 { t.put(k, k) }
        XCTAssertEqual(t.keys, [5, 4, 3, 2, 1])
        var c = JavaHashtable<Int, Int>(hash: JavaHash.long)
        for k in [0, 11, 22] { c.put(k, k) }
        XCTAssertEqual(c.keys, [22, 11, 0], "bucket chains are head-inserted")
        var r = JavaHashtable<Int, Int>(hash: JavaHash.long)
        for k in [11, 22, 1, 2, 3, 4, 5, 6, 33] { r.put(k, k) }
        XCTAssertEqual(r.keys, [22, 11, 33, 6, 5, 4, 3, 2, 1], "rehash to 23 buckets at the 9th entry")
        r.remove(33)
        XCTAssertEqual(r.count, 8)
        XCTAssertNil(r[33])
        XCTAssertEqual(JavaHash.long(-1), 0)
        XCTAssertEqual(JavaHash.element(id: 1, qualifierId: 2), 33)
        XCTAssertEqual(JavaString.hashCode("Ab"), 2113)
    }

    func testStringCollator() {
        XCTAssertEqual(StringCollator.compare(nil, nil), 0)
        XCTAssertEqual(StringCollator.compare(nil, "a"), -1)
        XCTAssertEqual(StringCollator.compare("a", nil), 1)
        XCTAssertEqual(StringCollator.compare("2 b", "10 a"), -1)
        XCTAssertEqual(StringCollator.compare("10", "9"), 1)
        XCTAssertLessThan(StringCollator.compare("apple", "Banana"), 0)
        XCTAssertEqual(StringCollator.compare("1.2", "1.10"), 1, "same leading number -> collator")
    }
}
