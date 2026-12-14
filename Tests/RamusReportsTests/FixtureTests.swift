// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// End-to-end tests against the reports stored in Fixtures/*.rsf.

import XCTest
import RamusCore
import RamusAttributes
import RamusIDEF0
@testable import RamusReports

enum ReportFixtures {
    static let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    static var all: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "rsf" }.sorted { $0.path < $1.path }
    }

    /// Entries of the .rsf ZIP (read with /usr/bin/unzip, independent of the storage engine).
    static func entries(_ url: URL) -> [String] {
        let out = run(["-Z1", url.path])
        return out.split(separator: "\n").map(String.init)
    }

    static func entry(_ url: URL, _ name: String) -> Data {
        Data(run(["-p", url.path, name], unzipFlagFirst: false).utf8)
    }

    private static func run(_ args: [String], unzipFlagFirst: Bool = true) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: unzipFlagFirst && args.first == "-Z1" ? "/usr/bin/zipinfo" : "/usr/bin/unzip")
        p.arguments = args.first == "-Z1" ? ["-1", args[1]] : args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

/// The Eval module does not register its "Function" attribute plugin yet: open anyway.
final class LenientDatabase: LoadableDatabase {
    override var isIgnoreUnregisteredPlugins: Bool { true }
}

final class FixtureTests: XCTestCase {
    /// Every stored XML report form loads into the editor model and re-saves to an equivalent form.
    func testXMLFormsRoundTrip() throws {
        var count = 0
        for fixture in ReportFixtures.all {
            for name in ReportFixtures.entries(fixture) where name.hasSuffix("report.1.xml") {
                let data = ReportFixtures.entry(fixture, name)
                let doc = try ReportDocument(xml: data)
                XCTAssertFalse(doc.components.isEmpty, name)
                let again = try ReportDocument(xml: doc.xmlData())
                XCTAssertEqual(doc.xmlString(), again.xmlString())
                // same attribute values as the original
                XCTAssertEqual(ReportDocument.formAttributes(data)["BaseRow"], ReportDocument.formAttributes(doc.xmlData())["BaseRow"])
                count += 1
            }
        }
        XCTAssertGreaterThanOrEqual(count, 10)
    }

    func testFormModelOperations() throws {
        let fixture = ReportFixtures.all.first { $0.lastPathComponent == "Model example.rsf" }!
        let doc = try ReportDocument(xml: ReportFixtures.entry(fixture, "elements/767/17/report.1.xml"))
        XCTAssertEqual(doc.settings.value("BaseRow"), "9")
        XCTAssertEqual(doc.components.count, 8)
        let tables = doc.components.compactMap { $0 as? ReportTableComponent }
        XCTAssertEqual(tables.map { $0.columns.count }, [1, 1, 3, 3])
        XCTAssertEqual(tables[2].columns[0].header.value("ColumntWidth"), "8%")
        XCTAssertEqual(tables[2].columns[0].attributes.first { $0.name == "Text" }?.title(language: "en"), "Text (head)")
        let layout = doc.layout()
        XCTAssertEqual(layout.first?.frame, ReportRect(x: 20, y: 20, width: 800, height: 30))
        XCTAssertEqual(doc.canvasSize.height, 40 + 4 * 30 + 4 * 90)
        // move the last table to the top, add / remove things
        doc.move([tables[3]], toIndex: 0)
        XCTAssertTrue(doc.components[0] === tables[3])
        let col = doc.addColumn(to: tables[0])!
        XCTAssertEqual(tables[0].columns.count, 2)
        doc.moveColumns([col], of: tables[0], toIndex: 0)
        XCTAssertTrue(tables[0].columns[0] === col)
        doc.remove([tables[1], col])
        XCTAssertEqual(doc.components.count, 7)
        let sheet = ReportPropertySheet(components: [doc.components[1], doc.components[2]])
        XCTAssertFalse(sheet.attributes.isEmpty)
        XCTAssertTrue(doc.xmlString().hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?><Report><attribute name=\"BaseRow\">9</attribute>"))
    }

    /// Opens each fixture with the real storage stack and runs every report it contains.
    func testRunFixtureReports() throws {
        RamusAttributes.registerPlugins()
        RamusIDEF0.registerPlugins()
        RamusReports.registerPlugins()
        var ran = 0
        for fixture in ReportFixtures.all {
            let db: MemoryDatabase
            do {
                db = try LenientDatabase(file: fixture)
            } catch {
                XCTFail("\(fixture.lastPathComponent): cannot open (\(error))")
                continue
            }
            let engine = db.engine(named: nil)
            let q = RamusReports.reportQuery(engine)
            let reports = q.htmlReports()
            XCTAssertFalse(reports.isEmpty, fixture.lastPathComponent)
            for r in reports {
                let html = (q as? ReportQueryImpl)?.htmlReportOrErrorPage(r) ?? ((try? q.htmlReport(r, parameters: [:])) ?? "")
                let name = "\(fixture.lastPathComponent) / \(r.name)"
                XCTAssertTrue(html.contains("<html>"), "\(name): \(html.prefix(300))")
                XCTAssertFalse(html.contains("at line number"), "\(name): \(html.prefix(600))")
                XCTAssertFalse(html.contains("<td>["), "\(name): stream names printed as a list")
                let attachment = XCTAttachment(string: html)
                attachment.name = name
                attachment.lifetime = .keepAlways
                add(attachment)
                if ProcessInfo.processInfo.environment["RAMUS_REPORTS_DUMP"] != nil {
                    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ramus-reports")
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? Data(html.utf8).write(to: dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_") + ".html"))
                }
                ran += 1
            }
            // Streams of deleted reports still stored in the file (Model example: 770, 774).
            for path in engine.streamNames() where path.hasPrefix("/elements/") {
                guard !reports.contains(where: { path.hasPrefix("/elements/\($0.id)/") }), let bytes = engine.stream(path: path) else { continue }
                if path.hasSuffix("report.jssp") {
                    let html = JSSPReportEngine(engine: engine, reportQuery: ReportQueryImpl(engine: engine))
                        .run(jssp: String(decoding: bytes, as: UTF8.self), parameters: [:])
                    XCTAssertFalse(html.contains("at line number"), "\(path): \(html.prefix(600))")
                    XCTAssertTrue(html.contains("<td>2.1.1</td><td>План производства СБЕ №1</td>"), "\(path): \(html.prefix(800))")
                    ran += 1
                } else if path.hasSuffix("report.1.xml") {
                    // Orphaned forms may name qualifiers of another language version: Java threw
                    // the same DataException ("Catalog ... not found").
                    do {
                        let html = try XMLReportEngine(engine: engine).execute(form: bytes, query: nil)
                        XCTAssertTrue(html.contains("<html>"), "\(path): \(html.prefix(600))")
                    } catch let e as DataException {
                        XCTAssertTrue(["Error.qualifierNoFound", "Error.noModelProperty"].contains(e.messageKey ?? ""), "\(path): \(e.message)")
                    }
                    ran += 1
                }
            }
        }
        XCTAssertGreaterThan(ran, 0)
    }
}
