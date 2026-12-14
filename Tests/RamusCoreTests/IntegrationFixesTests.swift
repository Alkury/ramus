// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import ZIPFoundation
@testable import RamusCore

/// Persistent with a non-optional String column (Java `String` field, nullable).
final class TestNamePersistent: AbstractPersistent {
    var title: String = ""
    override class var schema: PersistentSchema {
        .define(TestNamePersistent.self, javaClass: "test.TestNamePersistent", table: "names", fields: [
            .text("title", id: 2, \.title),
        ])
    }
}

final class IntegrationFixesTests: XCTestCase {
    let text = AttributeType(pluginName: "Core", typeName: "Text")

    func entry(_ url: URL, _ name: String) throws -> Data {
        let a = try Archive(url: url, accessMode: .read)
        var d = Data()
        _ = try a.extract(a[name]!) { d.append($0) }
        return d
    }

    // 1
    func testElementCountIgnoresDeletedElements() {
        let doc = RamusDocument.new(providers: [TestCoreProvider()], session: false)
        defer { doc.close() }
        let e = doc.engine
        let q = e.createQualifier()
        let els = (0..<3).map { _ in e.createElement(qualifierId: q.id) }
        e.deleteElement(id: els[0].id)
        XCTAssertEqual(e.elementCount(qualifierId: q.id), 2)
        XCTAssertEqual(doc.storage.elementCount(qualifierId: q.id), 2)
    }

    // 2
    func testBooleansAndNumbersMatchJavaText() throws {
        let fixture = Fixtures.directory.appendingPathComponent("Model example.rsf")
        let e = FileIEngineImpl(id: 0, pluginFactory: PluginFactory(plugins: [TestTextPlugin()]), sessionPath: nil)
        try e.open(fixture, ignoreFileVersion: true)
        let names = Dictionary(uniqueKeysWithValues: e.rsfEntries().map { ($0.name, $0.data) })
        let persistents = String(decoding: names["data/persistents.xml"]!, as: UTF8.self)
        XCTAssertTrue(persistents.contains("<f id=\"6\">TRUE</f>"))
        XCTAssertFalse(persistents.contains(">true<"))
        // every boolean / double cell text of the fixture tables is reproduced verbatim
        for name in ["data/attributes.xml", "data/qualifiers.xml", "data/qualifiers_attributes.xml"] {
            let original = String(decoding: try entry(fixture, name), as: UTF8.self)
            let ours = String(decoding: names[name]!, as: UTF8.self)
            for token in ["TRUE", "FALSE"] where original.contains(">\(token)<") {
                XCTAssertTrue(ours.contains(">\(token)<"), "\(name) \(token)")
            }
        }
        XCTAssertEqual(TableXML.cellText(.double(72), type: .double), "72.0")
        XCTAssertEqual(TableXML.cellText(.bool(false), type: .boolean), "FALSE")
    }

    // 3
    func testNonOptionalStringKeepsNull() {
        let p = TestNamePersistent()
        p.setValue(.null, forField: "title")
        XCTAssertEqual(p.title, "")
        XCTAssertEqual(p.value(forField: "title"), .null)
        XCTAssertEqual(p.copy().value(forField: "title"), .null)
        p.setValue(.text(""), forField: "title")
        XCTAssertEqual(p.value(forField: "title"), .text(""))
        p.setValue(.null, forField: "title")
        p.title = "x"
        XCTAssertEqual(p.value(forField: "title"), .text("x"))
    }

    // 4
    func testUnknownAttributeTypesKeepStoredComparableFlag() throws {
        let fixture = Fixtures.directory.appendingPathComponent("Model example.rsf")
        let e = FileIEngineImpl(id: 0, pluginFactory: PluginFactory(plugins: []), sessionPath: nil)
        try e.open(fixture, ignoreFileVersion: true)
        let dump = TableXML.parse(try entry(fixture, "data/attributes.xml"))!
        func fid(_ n: String) -> String { dump.fields.first { $0.name == n }!.id }
        var checked = 0
        for r in dump.rows {
            let id = Int(r[fid("ATTRIBUTE_ID")]!)!
            guard let a = e.attribute(withId: id) else { continue }
            XCTAssertEqual(a.attributeType.isComparable, r[fid("ATTRIBUTE_TYPE_COMPARABLE")]!.lowercased() == "true", "\(a)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 10)
        // round trip leaves the attributes table untouched
        let before = tableContents(e)["ramus_attributes"]
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-\(UUID().uuidString).rsf")
        defer { try? FileManager.default.removeItem(at: out) }
        try e.saveToFile(out)
        let e2 = FileIEngineImpl(id: 0, pluginFactory: PluginFactory(plugins: []), sessionPath: nil)
        try e2.open(out, ignoreFileVersion: true)
        XCTAssertEqual(tableContents(e2)["ramus_attributes"], before)
    }

    // 5
    func testElementReferences() throws {
        let fixture = Fixtures.directory.appendingPathComponent("Model example.rsf")
        let e = FileIEngineImpl(id: 0, pluginFactory: PluginFactory(plugins: []), sessionPath: nil)
        try e.open(fixture, ignoreFileVersion: true)
        let tb = e.database.table("ramus_attribute_other_elements")!
        let sample = tb.rowIds().prefix(5).compactMap { tb.value($0, "OTHER_ELEMENT").int }
        XCTAssertFalse(sample.isEmpty)
        let rows = e.persistentRows(table: "other_elements", column: "other_element", in: sample)
        let expected = tb.rowIds().filter { sample.contains(tb.value($0, "OTHER_ELEMENT").int ?? -1) }.count
        XCTAssertEqual(rows.count, expected)
        let refs = e.elementReferences(table: "other_elements", referenceColumn: "other_element", elementIds: sample,
                                       includeSystemAttributes: true)
        XCTAssertFalse(refs.isEmpty)
        XCTAssertTrue(refs.allSatisfy { sample.contains($0.referencedId) })
        XCTAssertTrue(e.persistentRows(table: "nope", column: "x", in: [1]).isEmpty)
    }

    // 6
    func testPropertiesKeepFileOrder() throws {
        let xml = "<?xml version=\"1.0\"?><properties><entry key=\"z\">1</entry><entry key=\"a\">2</entry><entry key=\"m\">3</entry></properties>"
        XCTAssertEqual(PropertiesXml.loadOrdered(Data(xml.utf8)).map { $0.key }, ["z", "a", "m"])
        XCTAssertEqual(PropertiesXml.load(Data(xml.utf8))["a"], "2")
    }

    // 7
    func testSessionRemovedOnCleanCloseAndPurge() throws {
        let doc = RamusDocument.new(providers: [TestCoreProvider()], session: true)
        let session = doc.storage.tmpPath!
        doc.engine.startUserTransaction()
        _ = doc.engine.createQualifier()
        doc.engine.commitUserTransaction()
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.path))
        XCTAssertFalse(RamusDocument.recoverableSessions().contains(session))   // locked while open
        doc.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.path))

        let stale = FileIEngineImpl.sessionsPath.appendingPathComponent("stale-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: stale.appendingPathComponent("ramus-0.journal").path, contents: Data())
        XCTAssertTrue(RamusDocument.purgeStaleSessions().map { $0.lastPathComponent }.contains(stale.lastPathComponent))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
    }

    // 8
    func testCommitFromOtherThreadIsIgnoredLikeJava() {
        let doc = RamusDocument.new(providers: [TestCoreProvider()], session: false)
        defer { doc.close() }
        let e = doc.engine
        e.startUserTransaction()
        let done = expectation(description: "commit")
        Thread { e.commitUserTransaction(); done.fulfill() }.start()
        wait(for: [done], timeout: 5)
        XCTAssertTrue(e.isUserTransactionStarted())
        e.commitUserTransaction()
        XCTAssertFalse(e.isUserTransactionStarted())
    }
}
