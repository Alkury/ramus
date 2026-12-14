// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Java origin of the scenarios: storage-test ProjectRoundTripTest.

import XCTest
@testable import RamusCore

final class ProjectRoundTripTests: XCTestCase {

    /// A model touching every feature of the format.
    static func buildModel() -> FmtEngine {
        let engine = FmtEngine(pluginFactory: FmtTypes.makeFactory())
        let name = engine.createAttribute(id: 5, type: FmtTypes.text, system: false)
        name.name = "Название"
        let note = engine.createAttribute(id: 6, type: FmtTypes.text, system: false)
        note.name = "Note with spaces: 'quoted'"
        let dupA = engine.createAttribute(id: 7, type: FmtTypes.rich, system: false)
        dupA.name = "Same"
        let dupB = engine.createAttribute(id: 8, type: FmtTypes.two, system: false)
        dupB.name = "Same"
        let unnamed = engine.createAttribute(id: 9, type: FmtTypes.elementList, system: false)
        unnamed.name = ""
        let hier = engine.createAttribute(id: 2, type: FmtTypes.hierarchical, system: true)
        hier.name = "Hierarchical"
        let wide = engine.createAttribute(id: 1 << 31, type: FmtTypes.text, system: false)
        wide.name = "true"

        let q = engine.createQualifier(id: 11)
        q.name = "Функции / процессы"
        q.attributes = [name, note, dupA, dupB, unnamed, wide]
        q.systemAttributes = [hier]
        q.attributeForName = name.id
        engine.updateQualifier(q)

        let sys = engine.createSystemQualifier(id: 3)
        sys.name = "System qualifier"
        sys.attributes = [name]
        engine.updateQualifier(sys)

        let empty = engine.createQualifier(id: 12)
        empty.name = ""
        engine.updateQualifier(empty)

        let e1 = engine.createElement(qualifierId: 11, elementId: 100)
        e1.name = "Первый"
        let e2 = engine.createElement(qualifierId: 11, elementId: 101)
        e2.name = ""
        let e3 = engine.createElement(qualifierId: 3, elementId: 102)
        e3.name = "sys element"

        let t = FmtTextPersistent(); t.value = "Первый"
        engine.put(100, 5, t)
        let multi = FmtTextPersistent(); multi.value = "line one\nline two\n\n  indented\n"
        engine.put(100, 6, multi)
        let quote = FmtTextPersistent(); quote.value = "it's \"quoted\" \t tab"
        engine.put(101, 6, quote)
        let emptyText = FmtTextPersistent(); emptyText.value = ""
        engine.put(101, 5, emptyText)

        let r = FmtRichPersistent()
        r.count = 1234567890123
        r.ratio = 0.1
        r.when = Date(timeIntervalSince1970: 1_234_567_890.123)
        r.blob = Data([0, 1, 2, 255, 254, 0x0A, 0x27])
        r.label = "ünïcødé ✓ 𝄞"
        r.other = 101
        r.optionalLong = nil
        r.small = -7
        engine.put(100, 7, r)
        let r2 = FmtRichPersistent()
        r2.ratio = 1e20
        r2.other = 999 // dangling reference -> -1
        r2.optionalLong = 42
        engine.put(101, 7, r2)

        let a1 = FmtRowA(); a1.text = "a1"
        let a2 = FmtRowA(); a2.text = "a2"
        let b1 = FmtRowB(); b1.a = 1; b1.b = 2; b1.q = 11
        engine.put(100, 8, a1, a2, b1)
        let b2 = FmtRowB(); b2.a = 3; b2.b = 4; b2.q = 77
        engine.put(101, 8, b2)
        let prop = FmtPropPersistent(); prop.setting = "x: y"; prop.level = 3
        engine.put(-1, 8, prop)

        let h = FmtHierarchicalPersistent(); h.parentElementId = -1; h.previousElementId = 100; h.iconId = nil
        engine.put(101, 2, h)

        let l1 = FmtLinkPersistent(); l1.element1Id = 100; l1.element2Id = 101; l1.comment = "c"
        engine.put(100, 9, l1)
        let l2 = FmtLinkPersistent(); l2.element1Id = 100; l2.element2Id = 101; l2.comment = "c"
        engine.put(101, 9, l2) // the same link seen from the other end

        let w = FmtTextPersistent(); w.value = "wide"
        engine.put(102, 1 << 31, w)
        engine.put(102, 5, { let p = FmtTextPersistent(); p.value = "sys"; return p }())

        engine.streams["/properties/model.xml"] = Data("<props/>".utf8)
        engine.streams["/elements/100/6/report.1.xml"] = Data([1, 2, 3])
        engine.streams["/elements/999/6/orphan"] = Data([4])
        engine.streams["/user/gui/layout.xml"] = Data("<layout/>".utf8)
        engine.streams["/other/../weird name"] = Data([5])
        engine.sequenceValues["rich_sequence"] = 17
        return engine
    }

    static func write(_ engine: IEngine, to dir: URL) throws {
        try ProjectWriter(engine: engine, sequences: ["rich_sequence", "another_seq"],
                          requiredPlugins: ["IDEF0", "Attribute.Core.Text"],
                          applicationName: "Ramus", applicationVersion: "2.0.2", minimumVersion: "2.0")
            .write(to: dir)
    }

    func testTreeLayoutAndContent() throws {
        let dir = FmtFiles.temporaryDirectory()
        try Self.write(Self.buildModel(), to: dir)
        let files = FmtFiles.snapshot(dir)
        let names = files.keys.sorted()
        XCTAssertEqual(names, [
            ".gitignore",
            ".local/streams.yaml",
            ".local/user/gui/layout.xml",
            "attachments/" + StableIds.of("element", 100) + "/Note-with-spaces---quoted-/report.1.xml",
            "attributes.yaml",
            "project.ramus",
            "properties/model.xml",
            "qualifiers/" + StableIds.fileName("qualifier", "System qualifier", 3) + ".yaml",
            "qualifiers/" + StableIds.fileName("qualifier", "Функции / процессы", 11) + ".yaml",
            "qualifiers/unnamed--" + StableIds.of("qualifier", 12) + ".yaml",
            "streams.yaml",
            "streams/elements/999/6/orphan",
            "streams/other/weird-name",
        ].sorted())
        XCTAssertEqual(String(decoding: files[".gitignore"]!, as: UTF8.self), ".local/\n")
        XCTAssertEqual(String(decoding: files["project.ramus"]!, as: UTF8.self), """
            schema: 4
            application: 'Ramus'
            application-version: '2.0.2'
            minimum-version: '2.0'
            plugins:
            - 'Attribute.Core.Text'
            - 'IDEF0'
            sequences:
              another_seq: 1
              rich_sequence: 17

            """)
        let attributes = String(decoding: files["attributes.yaml"]!, as: UTF8.self)
        XCTAssertTrue(attributes.hasPrefix("schema: 4\nattributes:\n- ref: 'Hierarchical'\n  id: '"), attributes)
        XCTAssertTrue(attributes.contains("- ref: 'Same#" + StableIds.of("attribute", 7) + "'"), attributes)
        XCTAssertTrue(attributes.contains("- ref: '#" + StableIds.of("attribute", 9) + "'"), attributes)
        XCTAssertTrue(attributes.contains("  id: '_" + String(1 << 31, radix: 32) + "'"), attributes)
        XCTAssertTrue(attributes.contains("  properties:\n    level: 3\n    setting: 'x: y'\n"), attributes)

        let qFile = "qualifiers/" + StableIds.fileName("qualifier", "Функции / процессы", 11) + ".yaml"
        let q = String(decoding: files[qFile]!, as: UTF8.self)
        XCTAssertTrue(q.contains("name-attribute: 'Название'\n"), q)
        XCTAssertTrue(q.contains("""
                'Note with spaces: ''quoted''': |
                  line one
                  line two

                    indented

            """), q)
        XCTAssertTrue(q.contains("    'Note with spaces: ''quoted''': \"it's \\\"quoted\\\" \\t tab\"\n"), q)
        XCTAssertTrue(q.contains("    Название: ''\n"), q)
        XCTAssertTrue(q.contains("      other: -1\n"), q) // dangling element reference
        XCTAssertTrue(q.contains("      other: '" + StableIds.of("element", 101) + "'\n"), q)
        XCTAssertTrue(q.contains("      ratio: 1.0E20\n"), q)
        XCTAssertTrue(q.contains("      when: '2009-02-13T23:31:30.123Z'\n"), q)
        XCTAssertTrue(q.contains("      blob: 'AAEC//4KJw=='\n"), q)
        XCTAssertTrue(q.contains("    - - 'a1'\n      - 'a2'\n    - - a: 1\n"), q)
        XCTAssertTrue(q.contains("      parentElementId: -1\n      previousElementId: '" + StableIds.of("element", 100) + "'\n"), q)
    }

    func testRoundTripIsByteIdentical() throws {
        let first = FmtFiles.temporaryDirectory()
        let model = Self.buildModel()
        try Self.write(model, to: first)

        let copy = FmtEngine(pluginFactory: FmtTypes.makeFactory())
        let reader = ProjectReader(engine: copy, pluginFactory: copy.pluginFactory)
        try reader.read(from: first)
        XCTAssertEqual(reader.warnings, [])

        // Ids survive.
        XCTAssertEqual(Set(copy.attributeMap.keys), Set(model.attributeMap.keys))
        XCTAssertEqual(Set(copy.elementMap.keys), Set(model.elementMap.keys))
        XCTAssertEqual(copy.qualifier(withId: 11)?.attributeForName, 5)
        XCTAssertEqual(copy.qualifier(withId: 3)?.isSystem, true)
        XCTAssertEqual(copy.attribute(withId: 2)?.isSystem, true)
        XCTAssertEqual(copy.attribute(withId: 5)?.attributeType.isComparable, true)
        XCTAssertEqual(copy.attribute(withId: 7)?.attributeType.isComparable, false)
        XCTAssertEqual(copy.element(withId: 100)?.name, "Первый")
        XCTAssertEqual(copy.sequenceValues["rich_sequence"], 17) // the value the writer consumed
        XCTAssertEqual(copy.streams["/elements/100/6/report.1.xml"], Data([1, 2, 3]))
        XCTAssertEqual(copy.streams["/user/gui/layout.xml"], Data("<layout/>".utf8))
        XCTAssertEqual(copy.streams["/elements/999/6/orphan"], Data([4]))

        let rich = copy.binaryAttribute(elementId: 100, attributeId: 7)[0][0] as! FmtRichPersistent
        XCTAssertEqual(rich.count, 1234567890123)
        XCTAssertEqual(rich.ratio, 0.1)
        XCTAssertEqual(rich.when, Date(timeIntervalSince1970: 1_234_567_890.123))
        XCTAssertEqual(rich.blob, Data([0, 1, 2, 255, 254, 0x0A, 0x27]))
        XCTAssertEqual(rich.label, "ünïcødé ✓ 𝄞")
        XCTAssertEqual(rich.other, 101)
        XCTAssertNil(rich.optionalLong)
        XCTAssertEqual(rich.small, -7)
        XCTAssertEqual(rich.valueBranchId, 0)
        let rich2 = copy.binaryAttribute(elementId: 101, attributeId: 7)[0][0] as! FmtRichPersistent
        XCTAssertEqual(rich2.other, -1)
        XCTAssertEqual(rich2.optionalLong, 42)
        XCTAssertNil(rich2.when)

        let text = copy.binaryAttribute(elementId: 100, attributeId: 6)[0][0] as! FmtTextPersistent
        XCTAssertEqual(text.value, "line one\nline two\n\n  indented\n")
        let two = copy.binaryAttribute(elementId: 100, attributeId: 8)
        XCTAssertEqual(two[0].count, 2)
        XCTAssertEqual((two[1][0] as! FmtRowB).q, 11)
        XCTAssertEqual((copy.binaryAttribute(elementId: 101, attributeId: 8)[1][0] as! FmtRowB).q, -1)
        XCTAssertEqual((copy.binaryAttribute(elementId: -1, attributeId: 8)[0][0] as! FmtPropPersistent).setting, "x: y")
        let h = copy.binaryAttribute(elementId: 101, attributeId: 2)[0][0] as! FmtHierarchicalPersistent
        XCTAssertEqual(h.previousElementId, 100)
        XCTAssertEqual(h.parentElementId, -1)
        XCTAssertNil(h.iconId)
        // Core.ElementList: a link stored on both ends is loaded once.
        XCTAssertEqual(copy.binaryAttribute(elementId: 100, attributeId: 9)[0].count, 1)
        XCTAssertEqual(copy.binaryAttribute(elementId: 101, attributeId: 9)[0].count, 0)

        // Writing the copy reproduces the tree byte for byte except for the
        // Core.ElementList link stored on both ends (loaded once, as in Java), so the
        // stable comparison is between the second and the third generation.
        let second = FmtFiles.temporaryDirectory()
        try Self.write(copy, to: second)
        let again = FmtEngine(pluginFactory: FmtTypes.makeFactory())
        try ProjectReader(engine: again, pluginFactory: again.pluginFactory).read(from: second)
        let third = FmtFiles.temporaryDirectory()
        try Self.write(again, to: third)
        FmtFiles.assertSameTree(second, third)
    }

    func testDeterministicRewriteTouchesNothing() throws {
        let dir = FmtFiles.temporaryDirectory()
        let model = Self.buildModel()
        try Self.write(model, to: dir)
        let before = FmtFiles.snapshot(dir)
        var dates: [String: Date] = [:]
        for path in before.keys {
            dates[path] = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(path).path)[.modificationDate] as? Date
        }
        model.sequenceValues = model.sequenceValues.mapValues { $0 - 1 } // undo the consumed values
        Thread.sleep(forTimeInterval: 0.05)
        try Self.write(model, to: dir)
        let after = FmtFiles.snapshot(dir)
        XCTAssertEqual(before, after)
        for path in before.keys {
            let d = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(path).path)[.modificationDate] as? Date
            XCTAssertEqual(d, dates[path], "\(path) was rewritten")
        }
    }

    func testStaleFilesAreRemovedAndGitignoreKept() throws {
        let dir = FmtFiles.temporaryDirectory()
        let model = Self.buildModel()
        try Self.write(model, to: dir)
        try "build/\n*.tmp".write(to: dir.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        let keep = dir.appendingPathComponent("README.md")
        try "hello".write(to: keep, atomically: true, encoding: .utf8)

        model.qualifierMap[12] = nil
        model.streams["/user/gui/layout.xml"] = nil
        model.streams["/elements/100/6/report.1.xml"] = nil
        try Self.write(model, to: dir)
        let files = FmtFiles.snapshot(dir)
        XCTAssertNil(files["qualifiers/unnamed--" + StableIds.of("qualifier", 12) + ".yaml"])
        XCTAssertNil(files[".local/user/gui/layout.xml"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".local/user").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("attachments").path))
        XCTAssertEqual(files["README.md"], Data("hello".utf8))
        XCTAssertEqual(String(decoding: files[".gitignore"]!, as: UTF8.self), "build/\n*.tmp\n.local/\n")
        XCTAssertEqual(String(decoding: files[".local/streams.yaml"]!, as: UTF8.self), "schema: 4\nstreams: []\n")

        try Self.write(model, to: dir)
        XCTAssertEqual(String(decoding: FmtFiles.snapshot(dir)[".gitignore"]!, as: UTF8.self), "build/\n*.tmp\n.local/\n")
    }

    func testHandEditedValuesAreRead() throws {
        let dir = FmtFiles.temporaryDirectory()
        try Self.write(Self.buildModel(), to: dir)
        let qFile = dir.appendingPathComponent("qualifiers/" + StableIds.fileName("qualifier", "Функции / процессы", 11) + ".yaml")
        var text = try String(contentsOf: qFile, encoding: .utf8)
        text = text.replacingOccurrences(of: "    Название: 'Первый'\n", with: "    Название: \"Edited\\tby hand\"\n")
        try text.write(to: qFile, atomically: true, encoding: .utf8)
        let copy = FmtEngine(pluginFactory: FmtTypes.makeFactory())
        try ProjectReader(engine: copy, pluginFactory: copy.pluginFactory).read(from: dir)
        XCTAssertEqual((copy.binaryAttribute(elementId: 100, attributeId: 5)[0][0] as! FmtTextPersistent).value, "Edited\tby hand")
    }

    func testProjectDetectionAndErrors() throws {
        let dir = FmtFiles.temporaryDirectory()
        XCTAssertFalse(ProjectReader.isProject(dir))
        try Self.write(Self.buildModel(), to: dir)
        XCTAssertTrue(ProjectReader.isProject(dir))
        XCTAssertTrue(ProjectReader.isProject(dir.appendingPathComponent("project.ramus")))
        XCTAssertEqual(ProjectReader.directoryOf(dir.appendingPathComponent("project.ramus")).standardizedFileURL.path,
                       dir.standardizedFileURL.path)
        let project = try ProjectReader.readProject(dir)
        XCTAssertThrowsError(try ProjectReader.checkProjectVersion(project, plugins: [], applicationVersion: "2.0.2")) {
            XCTAssertEqual(($0 as? FileVersionError)?.message.contains("Attribute.Core.Text"), true)
        }
        XCTAssertThrowsError(try ProjectReader.checkProjectVersion(project, plugins: [], applicationVersion: "1.9"))

        try "schema: 5\n".write(to: dir.appendingPathComponent("project.ramus"), atomically: true, encoding: .utf8)
        let copy = FmtEngine(pluginFactory: FmtTypes.makeFactory())
        XCTAssertThrowsError(try ProjectReader(engine: copy, pluginFactory: copy.pluginFactory).read(from: dir)) {
            XCTAssertTrue($0.localizedDescription.contains("Format version 5 is not supported"))
        }
    }
}
