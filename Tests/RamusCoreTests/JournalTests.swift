// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
@testable import RamusCore

final class TestCoreProvider: PluginProvider {
    func plugins() -> [Plugin] { [TestHierarchicalPlugin(), TestTextPlugin(), TestSequencePlugin()] }
}

final class EventLog: QualifierListener, ElementListener, ElementAttributeListener, AttributeListener, StreamListener,
    FormulaListener, BranchListener {
    var items: [String] = []
    func qualifierCreated(_ e: QualifierEvent) { items.append("qc\(e.isJournaled ? "J" : "")") }
    func qualifierDeleted(_ e: QualifierEvent) { items.append("qd\(e.isJournaled ? "J" : "")") }
    func qualifierUpdated(_ e: QualifierEvent) { items.append("qu\(e.isJournaled ? "J" : "")") }
    func elementCreated(_ e: ElementEvent) { items.append("ec\(e.isJournaled ? "J" : "")") }
    func elementDeleted(_ e: ElementEvent) { items.append("ed\(e.isJournaled ? "J" : "")") }
    func attributeChanged(_ e: AttributeEvent) { items.append("av\(e.isJournaled ? "J" : "")") }
    func attributeCreated(_ e: AttributeEvent) { items.append("ac\(e.isJournaled ? "J" : "")") }
    func attributeDeleted(_ e: AttributeEvent) { items.append("ad\(e.isJournaled ? "J" : "")") }
    func attributeUpdated(_ e: AttributeEvent) { items.append("au\(e.isJournaled ? "J" : "")") }
    func streamUpdated(_ e: StreamEvent) { items.append("su\(e.isJournaled ? "J" : "")") }
    func formulaChanged(_ e: FormulaEvent) { items.append("fc\(e.isJournaled ? "J" : "")") }
    func branchCreated(_ e: BranchEvent) { items.append("bc") }
    func branchActivated(_ e: BranchEvent) { items.append("ba") }
    func branchDeleted(_ e: BranchEvent) { items.append("bd") }
}

final class JournalTests: XCTestCase {
    let text = AttributeType(pluginName: "Core", typeName: "Text")
    var doc: RamusDocument!
    var e: TransactionalEngine { doc.engine }
    let log = EventLog()

    override func setUp() {
        doc = RamusDocument.new(providers: [TestCoreProvider()], session: false)
        e.addQualifierListener(log)
        e.addElementListener(log, qualifier: nil)
        e.addElementAttributeListener(log, qualifier: nil)
        e.addAttributeListener(log)
        e.addStreamListener(log)
        e.addFormulaListener(log)
        e.addBranchListener(log)
    }

    override func tearDown() { doc.close() }

    func tx(_ body: () -> Void) {
        e.startUserTransaction()
        body()
        e.commitUserTransaction()
    }

    /// Builds qualifier "Q" with a text name attribute and one element named "A".
    func makeModel() -> (Qualifier, Attribute, Element) {
        var q: Qualifier!, a: Attribute!, el: Element!
        tx {
            a = e.createAttribute(text)
            a.name = "Name"
            e.updateAttribute(a)
            q = e.createQualifier()
            q.name = "Q"
            q.attributes = [a]
            q.attributeForName = a.id
            e.updateQualifier(q)
        }
        tx {
            el = e.createElement(qualifierId: q.id)
            e.setAttributeValue(element: el, attribute: a, value: "A")
        }
        return (q, a, el)
    }

    func testCreateUndoRedoChain() {
        let (q, a, el) = makeModel()
        XCTAssertEqual(e.qualifier(withId: q.id)?.name, "Q")
        XCTAssertEqual(e.qualifier(withId: q.id)?.attributes.map { $0.id }, [a.id])
        XCTAssertEqual(e.elements(qualifierId: q.id).map { $0.name }, ["A"])
        XCTAssertEqual(el.name, "A")
        XCTAssertTrue(e.canUndo())
        XCTAssertEqual(log.items.filter { $0.hasSuffix("J") }, [])

        e.undoUserTransaction()   // element + value
        XCTAssertTrue(e.elements(qualifierId: q.id).isEmpty)
        XCTAssertTrue(log.items.contains("edJ"))
        e.undoUserTransaction()   // attribute + qualifier
        XCTAssertNil(e.qualifier(withId: q.id))
        XCTAssertNil(e.attribute(withId: a.id))
        XCTAssertFalse(e.canUndo())
        XCTAssertTrue(e.canRedo())

        e.redoUserTransaction()
        XCTAssertEqual(e.qualifier(withId: q.id)?.name, "Q")
        XCTAssertEqual(e.attribute(withId: a.id)?.name, "Name")
        e.redoUserTransaction()
        XCTAssertEqual(e.elements(qualifierId: q.id).map { $0.name }, ["A"])
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        XCTAssertFalse(e.canRedo())
    }

    func testAttributeValueUndo() {
        let (_, a, el) = makeModel()
        tx { e.setAttributeValue(element: el, attribute: a, value: "B") }
        tx { e.setAttributeValue(element: el, attribute: a, value: nil) }
        XCTAssertNil(e.attributeValue(element: el, attribute: a))
        e.undoUserTransaction()
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "B")
        e.undoUserTransaction()
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        XCTAssertEqual(e.element(withId: el.id)?.name, "A")
        e.redoUserTransaction()
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "B")
        XCTAssertTrue(log.items.contains("avJ"))
    }

    func testDeleteElementRestoresData() {
        let (q, a, el) = makeModel()
        tx { e.deleteElement(id: el.id) }
        XCTAssertNil(e.element(withId: el.id))
        e.undoUserTransaction()
        XCTAssertEqual(e.element(withId: el.id)?.name, "A")
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        e.redoUserTransaction()
        XCTAssertTrue(e.elements(qualifierId: q.id).isEmpty)
    }

    func testUpdateQualifierRemovingAttributeRestoresData() {
        let (q, a, el) = makeModel()
        tx {
            let q2 = e.qualifier(withId: q.id)!
            q2.attributes = []
            q2.attributeForName = -1
            e.updateQualifier(q2)
        }
        XCTAssertEqual(e.qualifier(withId: q.id)?.attributes.count, 0)
        XCTAssertNil(e.attributeValue(element: el, attribute: a))
        e.undoUserTransaction()
        XCTAssertEqual(e.qualifier(withId: q.id)?.attributes.map { $0.id }, [a.id])
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        XCTAssertTrue(log.items.contains("quJ"))
    }

    func testAttributeUpdateAndDelete() {
        let a = e.createAttribute(text)
        tx {
            a.name = "X"
            e.updateAttribute(a)
        }
        tx {
            a.name = "Y"
            e.updateAttribute(a)
        }
        e.undoUserTransaction()
        XCTAssertEqual(e.attribute(withId: a.id)?.name, "X")
        tx { e.deleteAttribute(id: a.id) }
        XCTAssertNil(e.attribute(withId: a.id))
        e.undoUserTransaction()
        XCTAssertEqual(e.attribute(withId: a.id)?.name, "X")
        XCTAssertTrue(log.items.contains("adJ") || log.items.contains("acJ"))
    }

    func testDeleteQualifierUndo() {
        var q: Qualifier!
        tx {
            q = e.createQualifier()
            q.name = "Gone"
            e.updateQualifier(q)
        }
        tx { e.deleteQualifier(id: q.id) }
        XCTAssertNil(e.qualifier(withId: q.id))
        e.undoUserTransaction()
        XCTAssertEqual(e.qualifier(withId: q.id)?.name, "Gone")
        XCTAssertTrue(log.items.contains("qcJ"))
    }

    func testSetElementQualifierUndo() {
        let (q, a, el) = makeModel()
        var q2: Qualifier!
        tx { q2 = e.createQualifier() }
        tx { e.setElementQualifier(elementId: el.id, qualifierId: q2.id) }
        XCTAssertEqual(e.qualifierId(forElement: el.id), q2.id)
        XCTAssertNil(e.attributeValue(element: Element(id: el.id, qualifierId: q2.id, name: nil), attribute: a))
        e.undoUserTransaction()
        XCTAssertEqual(e.qualifierId(forElement: el.id), q.id)
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
    }

    func testFormulaStreamAndSequence() {
        let info = CalculateInfo(elementId: 1, attributeId: 2, formula: "1+1")
        tx { e.setCalculateInfo(info) }
        XCTAssertEqual(e.calculateInfo(elementId: 1, attributeId: 2)?.formula, "1+1")
        XCTAssertEqual(e.findCalculateInfos(like: "1%", autoRecalculate: false).count, 1)
        e.undoUserTransaction()
        XCTAssertNil(e.calculateInfo(elementId: 1, attributeId: 2))
        e.redoUserTransaction()
        XCTAssertNotNil(e.calculateInfo(elementId: 1, attributeId: 2))
        XCTAssertTrue(log.items.contains("fcJ"))

        tx { e.setUndoableStream(path: "/user/x", data: Data([1])) }
        tx { e.setUndoableStream(path: "/user/x", data: Data([2, 3])) }
        e.undoUserTransaction()
        XCTAssertEqual(e.stream(path: "/user/x"), Data([1]))
        XCTAssertTrue(log.items.contains("suJ"))

        var v1 = 0
        tx { v1 = e.nextValue(sequence: "test_sequence") }
        XCTAssertEqual(e.nextValue(sequence: "test_sequence"), v1 + 1)
    }

    func testRollback() {
        let (q, a, el) = makeModel()
        e.startUserTransaction()
        e.setAttributeValue(element: el, attribute: a, value: "Z")
        _ = e.createElement(qualifierId: q.id)
        e.rollbackUserTransaction()
        XCTAssertFalse(e.isUserTransactionStarted())
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        XCTAssertEqual(e.elements(qualifierId: q.id).count, 1)
    }

    func testBranches() {
        let (q, a, el) = makeModel()
        let b = e.createBranch(parent: 0, reason: "try", type: 0, module: "core")
        XCTAssertEqual(e.activeBranch, b)
        XCTAssertEqual(log.items.suffix(2), ["bc", "ba"])
        tx { e.setAttributeValue(element: el, attribute: a, value: "InBranch") }
        let el2 = e.createElement(qualifierId: q.id)
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "InBranch")
        XCTAssertEqual(e.elements(qualifierId: q.id).count, 2)
        e.setActiveBranch(0)
        XCTAssertEqual(e.activeBranch, 0)
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "A")
        XCTAssertNil(e.element(withId: el2.id))
        XCTAssertEqual(e.rootBranch().children.map { $0.branchId }, [b])
        e.setActiveBranch(b)
        XCTAssertEqual(e.attributeValue(element: el, attribute: a) as? String, "InBranch")
    }

    func testCachedDocument() {
        let d = RamusDocument.new(providers: [TestCoreProvider()], session: false, cached: true)
        defer { d.close() }
        let c = d.engine
        let a = c.createAttribute(text)
        let q = c.createQualifier()
        q.attributes = [a]
        q.attributeForName = a.id
        c.updateQualifier(q)
        let el = c.createElement(qualifierId: q.id)
        XCTAssertNotNil(d.cachedEngine)
        c.startUserTransaction()
        c.setAttributeValue(element: el, attribute: a, value: "v1")
        c.commitUserTransaction()
        XCTAssertEqual(c.attributeValue(element: el, attribute: a) as? String, "v1")
        XCTAssertEqual(c.elements(qualifierId: q.id).first?.name, "v1")
        c.undoUserTransaction()
        XCTAssertNil(c.attributeValue(element: el, attribute: a))
        XCTAssertEqual(c.findElements(qualifierId: q.id, attribute: a, value: nil).map { $0.id }, [el.id])
    }

    func testBinaryAccessFileJavaEncoding() throws {
        let f = BinaryAccessFile()
        try f.writeLong(-2)
        try f.writeInt(258)
        try f.writeSwimedString("hé")
        try f.writeSwimedString(String(repeating: "x", count: 300))
        try f.writeBinary(nil)
        try f.writeDouble(1.5)
        XCTAssertEqual([UInt8](f.data.prefix(12)), [255, 255, 255, 255, 255, 255, 255, 254, 0, 0, 1, 2])
        f.seek(0)
        XCTAssertEqual(try f.readLong(), -2)
        XCTAssertEqual(try f.readInt(), 258)
        XCTAssertEqual(try f.readSwimedString(), "hé")
        XCTAssertEqual(try f.readSwimedString()?.count, 300)
        XCTAssertNil(try f.readBinary())
        XCTAssertEqual(try f.readDouble(), 1.5)
    }
}

final class DocumentTests: XCTestCase {
    let text = AttributeType(pluginName: "Core", typeName: "Text")

    func testSaveOpenAndRecover() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-doc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let file = tmp.appendingPathComponent("m.rsf")

        let d = RamusDocument.new(providers: [TestCoreProvider()], session: true)
        let e = d.engine
        e.startUserTransaction()
        let a = e.createAttribute(text)
        let q = e.createQualifier()
        q.name = "Q"
        q.attributes = [a]
        q.attributeForName = a.id
        e.updateQualifier(q)
        let el = e.createElement(qualifierId: q.id)
        e.setAttributeValue(element: el, attribute: a, value: "Saved")
        e.setStream(path: "/user/data.bin", data: Data([9, 8]))
        e.commitUserTransaction()
        try d.save(to: file)

        let d2 = try RamusDocument.open(url: file, providers: [TestCoreProvider()])
        XCTAssertEqual(d2.engine.qualifier(named: "Q")?.id, q.id)
        XCTAssertEqual(d2.engine.attributeValue(element: el, attribute: a) as? String, "Saved")
        XCTAssertEqual(d2.engine.stream(path: "/user/data.bin"), Data([9, 8]))
        d2.close()

        // simulate a crash: modify, keep the session, recover
        e.startUserTransaction()
        e.setAttributeValue(element: el, attribute: a, value: "Unsaved")
        e.commitUserTransaction()
        let session = d.storage.tmpPath!
        d.storage.clearSessionPath = false
        d.close()
        let r = try RamusDocument.recover(session: session, providers: [TestCoreProvider()])
        XCTAssertNotNil(r)
        XCTAssertEqual(r?.engine.attributeValue(element: el, attribute: a) as? String, "Unsaved")
        XCTAssertEqual(r?.url?.lastPathComponent, "m.rsf")
        r?.close()
    }
}
