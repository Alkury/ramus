// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import ZIPFoundation
@testable import RamusCore

enum Fixtures {
    static let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    static var all: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "rsf" }.sorted { $0.path < $1.path }
    }
}

/// Canonical dump of every table: name -> sorted row strings.
func tableContents(_ e: IEngineImpl) -> [String: [String]] {
    var res: [String: [String]] = [:]
    for (name, t) in e.database.tables where !name.hasSuffix("persistents") && !name.hasSuffix("persistent_fields") {
        res[name] = t.rowIds().map { id in
            t.columns.filter { !(name.hasSuffix("branches") && $0.name == "CREATION_TIME" && t.value(id, "BRANCH_ID").int == 0) }
                .map { c in "\(c.name)=\(TableXML.cellText(t.value(id, c.name), type: c.type) ?? "NULL")" }.joined(separator: "|")
        }.sorted()
    }
    return res
}

final class RsfRoundTripTests: XCTestCase {
    var tmp: URL!

    override func setUp() {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    func factory() -> PluginFactory { PluginFactory(plugins: [TestTextPlugin(), TestHierarchicalPlugin()]) }

    func testFixturesOpenAndRoundTrip() throws {
        XCTAssertEqual(Fixtures.all.count, 3)
        for fixture in Fixtures.all {
            let e1 = FileIEngineImpl(id: 0, pluginFactory: factory(), sessionPath: tmp.appendingPathComponent(UUID().uuidString))
            try e1.open(fixture, ignoreFileVersion: true)
            XCTAssertFalse(e1.qualifiers().isEmpty, fixture.lastPathComponent)
            XCTAssertGreaterThan(e1.database.table("ramus_attribute_texts")!.count, 10)
            // foreign (unregistered) tables preserved
            XCTAssertNotNil(e1.database.table("ramus_attribute_other_elements"), fixture.lastPathComponent)
            let c1 = tableContents(e1)
            let out1 = tmp.appendingPathComponent("a.rsf")
            if let d = ProcessInfo.processInfo.environment["RAMUS_DUMP"] { try? e1.rsfData().write(to: URL(fileURLWithPath: d + "/" + fixture.lastPathComponent)) }
            try e1.saveToFile(out1)

            let e2 = FileIEngineImpl(id: 0, pluginFactory: factory(), sessionPath: tmp.appendingPathComponent(UUID().uuidString))
            try e2.open(out1, ignoreFileVersion: true)
            let c2 = tableContents(e2)
            XCTAssertEqual(Set(c1.keys), Set(c2.keys), fixture.lastPathComponent)
            for (k, v) in c1 where c2[k] != v {
                let a = Set(v), b = Set(c2[k] ?? [])
                XCTFail("\(fixture.lastPathComponent) table \(k): only before \(Array(a.subtracting(b)).prefix(3)) only after \(Array(b.subtracting(a)).prefix(3)) counts \(v.count) \(c2[k]?.count ?? -1)")
            }
            // the writer is deterministic
            let entries1 = e1.rsfEntries().filter { !$0.name.hasSuffix("sequences.xml") }
            let entries2 = e2.rsfEntries().filter { !$0.name.hasSuffix("sequences.xml") }
            XCTAssertEqual(entries1.map { $0.name }, entries2.map { $0.name })
            for (a, b) in zip(entries1, entries2) { XCTAssertEqual(a.data, b.data, a.name) }
            // non-data entries carried over
            let names = Set(entries2.map { $0.name })
            let original = try Archive(url: fixture, accessMode: .read).map { $0.path }.filter { !$0.hasPrefix("data") }
            XCTAssertTrue(Set(original).isSubset(of: names), fixture.lastPathComponent)
            try e1.close()
            try e2.close()
        }
    }

    func testElementNamesComeFromTextAttribute() throws {
        let fixture = Fixtures.directory.appendingPathComponent("Model example.rsf")
        let e = FileIEngineImpl(id: 0, pluginFactory: factory(), sessionPath: nil)
        try e.open(fixture, ignoreFileVersion: true)
        let named = e.qualifiers().flatMap { e.elements(qualifierId: $0.id) }.filter { !$0.name.isEmpty }
        XCTAssertFalse(named.isEmpty)
        let el = named[0]
        XCTAssertEqual(e.element(withId: el.id)?.name, el.name)
        XCTAssertNotNil(e.stream(path: "/properties/idef0.xml"))
        XCTAssertTrue(e.streamNames().contains("/properties/idef0.xml"))
    }

    func testVersionCheckRejectsMissingPlugins() {
        let fixture = Fixtures.directory.appendingPathComponent("Model example.rsf")
        let e = FileIEngineImpl(id: 0, pluginFactory: factory(), sessionPath: nil)
        XCTAssertThrowsError(try e.open(fixture, ignoreFileVersion: false)) { XCTAssertTrue($0 is FileVersionError) }
    }

    func testTableXMLFormat() {
        let t = SQLTable(name: "ramus_x", columns: [SQLColumn("ID", .bigint), SQLColumn("NAME", .clob), SQLColumn("D", .double),
                                                    SQLColumn("B", .varbinary), SQLColumn("T", .timestamp), SQLColumn("F", .boolean)])
        t.insert(["ID": .int(2), "NAME": .text("a<b & \"c\"\r"), "D": .double(1e10), "B": .bytes(Data([0, 255, 128])),
                  "T": .date(Date(timeIntervalSince1970: 1.5)), "F": .bool(true)])
        t.insert(["ID": .int(1), "NAME": .text(""), "D": .double(0.5)])
        let s = String(decoding: TableXML.write(table: t, fileTableName: "x", prefix: "ramus_"), as: UTF8.self)
        XCTAssertEqual(s, "<?xml version=\"1.0\" encoding=\"UTF-8\"?><table generate-from-table=\"x\" prefix=\"ramus_\"><fields>"
            + "<field id=\"0\" name=\"ID\" type=\"BIGINT\"/><field id=\"1\" name=\"NAME\" type=\"CLOB\"/>"
            + "<field id=\"2\" name=\"D\" type=\"DOUBLE\"/><field id=\"3\" name=\"B\" type=\"VARBINARY\"/>"
            + "<field id=\"4\" name=\"T\" type=\"TIMESTAMP\"/><field id=\"5\" name=\"F\" type=\"BOOLEAN\"/></fields><data>"
            + "<row><f id=\"0\">1</f><f id=\"1\"/><f id=\"2\">0.5</f></row>"
            + "<row><f id=\"0\">2</f><f id=\"1\">a&lt;b &amp; \"c\"&#13;</f><f id=\"2\">1.0E10</f><f id=\"3\">807F00</f>"
            + "<f id=\"4\">1970-01-01T00:00:01.500Z</f><f id=\"5\">TRUE</f></row></data></table>")
        let dump = TableXML.parse(Data(s.utf8))!
        let t2 = SQLTable(name: "ramus_x", columns: t.columns)
        XCTAssertEqual(TableXML.load(dump, into: t2), 2)
        XCTAssertEqual(TableXML.write(table: t2, fileTableName: "x", prefix: "ramus_"), Data(s.utf8))
        XCTAssertEqual(JavaFormat.doubleToString(100), "100.0")
        XCTAssertEqual(JavaFormat.doubleToString(0.001), "0.001")
        XCTAssertEqual(JavaFormat.doubleToString(1.0e-4), "1.0E-4")
        XCTAssertEqual(JavaFormat.doubleToString(12345678.9), "1.23456789E7")
        XCTAssertEqual(JavaFormat.doubleToString(-2.5), "-2.5")
    }
}
