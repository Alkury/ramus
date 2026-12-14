// Part of Ramus for macOS, GPL-3.0.
// End-to-end over loopback with the real RamusCore storage engine, the real plugins
// (RamusAttributes + RamusIDEF0) and the .rsf fixtures.

import XCTest
@testable import RamusCore
import RamusAttributes
import RamusIDEF0
import RamusReports
import RamusCharts
@testable import RamusNet

final class RSFEndToEndTests: XCTestCase {
    static var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
    }

    var base: URL!
    var server: RamusServer?

    override func setUpWithError() throws {
        RamusAttributes.registerPlugins()
        RamusIDEF0.registerPlugins()
        RamusReports.registerPlugins()
        RamusCharts.registerPlugins()
        base = FileManager.default.temporaryDirectory.appendingPathComponent("ramusnet-rsf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDown() {
        server?.stop()
        try? server?.store.close()
        server = nil
        try? FileManager.default.removeItem(at: base)
    }

    private func startServer(fixture: String) throws -> (RamusServer, URL) {
        let model = base.appendingPathComponent("model.rsf")
        try FileManager.default.copyItem(at: RSFEndToEndTests.fixtures.appendingPathComponent(fixture), to: model)
        let store = try RSFModelStore(fileURL: model, sessionsDirectory: base.appendingPathComponent("sessions"),
                                      ignoreFileVersion: true) // "Attribute.Eval.Function" not yet provided by RamusEval
        var cfg = RamusServerConfiguration()
        cfg.host = "127.0.0.1"
        cfg.port = 0
        cfg.baseDirectory = base
        cfg.initialAdminPassword = "pw"
        cfg.passwordIterations = 1_000
        cfg.autosaveInterval = nil
        let s = try RamusServer(configuration: cfg, store: store)
        try s.start()
        server = s
        return (s, model)
    }

    private func client(_ s: RamusServer, _ login: String = "admin", _ pw: String = "pw") throws -> RamusClient {
        var o = RamusClient.Options(host: "127.0.0.1", port: s.port!)
        o.eventDelivery = .manual
        o.autoReconnect = false
        return try RamusClient.connect(o, login: login, password: pw, pluginFactory: PluginFactory(providers: PluginRegistry.providers))
    }

    /// Every attribute value of every qualifier of every fixture travels server -> client and
    /// equals the value the server engine reads.
    func testAllFixtureValuesRoundTrip() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: RSFEndToEndTests.fixtures.path).filter { $0.hasSuffix(".rsf") }.sorted()
        XCTAssertFalse(names.isEmpty)
        for name in names {
            server?.stop(); try? server?.store.close(); server = nil
            try? FileManager.default.removeItem(at: base.appendingPathComponent("model.rsf"))
            try? FileManager.default.removeItem(at: base.appendingPathComponent("users.json"))
            let (s, _) = try startServer(fixture: name)
            let c = try client(s)
            let local = try RamusDocument.open(url: RSFEndToEndTests.fixtures.appendingPathComponent(name), ignoreFileVersion: true, session: false)
            defer { local.close(); c.close() }
            var errors: [String] = []
            c.remoteEngine.errorHandler = { e, what in errors.append("\(what): \(e)") }

            let localQs = local.engine.qualifiers() + local.engine.systemQualifiers()
            let remoteQs = c.engine.qualifiers() + c.engine.systemQualifiers()
            XCTAssertEqual(Set(remoteQs.map(\.id)), Set(localQs.map(\.id)), name)
            var values = 0
            for q in localQs {
                let attrs = q.attributes + q.systemAttributes
                let expected = local.engine.elements(qualifier: q, attributes: attrs)
                let got = c.engine.elements(qualifier: q, attributes: attrs)
                XCTAssertEqual(Set(got.keys.map(\.id)), Set(expected.keys.map(\.id)), "\(name) / \(q.name)")
                for (el, row) in expected {
                    guard let remoteRow = got[el] else { continue }
                    // Types without a plugin in this build (e.g. "Eval.Function" until RamusEval
                    // provides it) can't be read on either side.
                    for (i, v) in row.enumerated() where i < remoteRow.count
                        && c.pluginFactory.attributePlugin(for: attrs[i].attributeType) != nil {
                        values += 1
                        if !wireValuesEqual(v, remoteRow[i]) {
                            XCTFail("\(name) / \(q.name) / \(attrs[i].attributeType): \(String(describing: v)) != \(String(describing: remoteRow[i]))")
                        }
                    }
                }
            }
            XCTAssertGreaterThan(values, 0, name)
            XCTAssertEqual(errors, [], name)
        }
    }

    func testTwoClientsEditRealModelUndoAndSave() throws {
        let (s, modelURL) = try startServer(fixture: "Model example.rsf")
        let a = try client(s)
        let b = try client(s)
        defer { a.close(); b.close() }

        // A plain catalog with a Core.Text name attribute.
        guard let q = a.engine.qualifiers().first(where: { q in
            q.attributeForName >= 0 && q.attributes.contains { $0.id == q.attributeForName && $0.attributeType.description == "Core.Text" }
        }) else { throw XCTSkip("fixture has no catalog with a text name attribute") }
        let nameAttr = q.attributes.first { $0.id == q.attributeForName }!
        let before = b.engine.elements(qualifierId: q.id).count

        a.engine.startUserTransaction()
        let el = a.engine.createElement(qualifierId: q.id)
        a.engine.setAttributeValue(element: el, attribute: nameAttr, value: "Created over the network")
        a.engine.commitUserTransaction()
        XCTAssertNil(a.remoteEngine.lastError)
        XCTAssertGreaterThan(el.id, 0)

        let deadline = Date().addingTimeInterval(5)
        while b.engine.elements(qualifierId: q.id).count == before, Date() < deadline { b.remoteEngine.waitForRemoteEvents(timeout: 0.2) }
        XCTAssertEqual(b.engine.elements(qualifierId: q.id).count, before + 1)
        XCTAssertEqual(b.engine.attributeValue(element: el, attribute: nameAttr) as? String, "Created over the network")

        // Undo by A removes it for B too.
        XCTAssertTrue(a.engine.canUndo())
        a.engine.undoUserTransaction()
        XCTAssertNil(a.remoteEngine.lastError)
        let d2 = Date().addingTimeInterval(5)
        while b.engine.elements(qualifierId: q.id).count != before, Date() < d2 { b.remoteEngine.waitForRemoteEvents(timeout: 0.2) }
        XCTAssertEqual(b.engine.elements(qualifierId: q.id).count, before)
        a.engine.redoUserTransaction()

        // Change log has the edit.
        XCTAssertTrue(try a.admin.logEvents(qualifierId: q.id).contains { $0.newValue == "Created over the network" })

        // Save and reopen with the plain document API.
        try s.saveNow()
        let doc = try RamusDocument.open(url: modelURL, ignoreFileVersion: true, session: false)
        defer { doc.close() }
        XCTAssertEqual(doc.engine.element(withId: el.id)?.name, "Created over the network")
    }

    func testRightsOnRealModel() throws {
        let (s, _) = try startServer(fixture: "Model example.rsf")
        let admin = try client(s)
        defer { admin.close() }
        guard let q = admin.engine.qualifiers().first(where: { !$0.attributes.isEmpty }) else { throw XCTSkip("no catalog") }
        try admin.admin.createGroup(RamusGroup(name: "g", qualifierIds: []))
        try admin.admin.createUser(RamusUser(login: "ann", name: "Ann", groups: ["g"]), password: "p")
        let ann = try client(s, "ann", "p")
        defer { ann.close() }
        let before = s.withStorage { $0.elements(qualifierId: q.id).count }
        XCTAssertThrowsError(try ann.remoteEngine.checked { _ = ann.engine.createElement(qualifierId: q.id) }) {
            XCTAssertEqual($0 as? RamusNetError, .accessDenied("Can not create element."))
        }
        XCTAssertEqual(s.withStorage { $0.elements(qualifierId: q.id).count }, before)
        try admin.admin.updateGroup(RamusGroup(name: "g", qualifierIds: [q.id]))
        let el = try ann.remoteEngine.checked { ann.engine.createElement(qualifierId: q.id) }
        XCTAssertGreaterThan(el.id, 0)
        try ann.remoteEngine.checked { ann.engine.deleteElement(id: el.id) }
        XCTAssertEqual(s.withStorage { $0.elements(qualifierId: q.id).count }, before)
    }
}
