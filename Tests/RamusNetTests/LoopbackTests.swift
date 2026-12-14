// Part of Ramus for macOS, GPL-3.0.
// End-to-end tests over 127.0.0.1 with an in-memory model.

import XCTest
@testable import RamusCore
@testable import RamusNet

final class LoopbackTests: XCTestCase {
    var fx: ServerFixture!

    override func setUpWithError() throws {
        fx = try ServerFixture()
    }

    override func tearDown() {
        fx?.shutdown()
        fx = nil
    }

    private func makeUser(_ c: RamusClient, _ login: String, groups: [String] = [], qualifiers: [Int] = []) throws {
        if !qualifiers.isEmpty {
            try c.admin.createGroup(RamusGroup(name: login + "-g", qualifierIds: qualifiers))
        }
        try c.admin.createUser(RamusUser(login: login, name: login.capitalized,
                                         groups: groups + (qualifiers.isEmpty ? [] : [login + "-g"])), password: "pw-" + login)
    }

    func testHandshakeLoginAndAuthenticationErrors() throws {
        let probe = try RamusClient.probe(fx.options())
        XCTAssertTrue(probe.canLogin)
        XCTAssertTrue(probe.canUndoRedo)
        XCTAssertEqual(probe.serverName, "Ramus Server")
        XCTAssertThrowsError(try fx.connect("admin", "wrong")) { XCTAssertEqual($0 as? RamusNetError, .authenticationFailed) }
        XCTAssertThrowsError(try fx.connect("nobody", "x")) { XCTAssertEqual($0 as? RamusNetError, .authenticationFailed) }

        // Calls before login are refused.
        let raw = RamusConnection(host: "127.0.0.1", port: fx.port, callTimeout: 5)
        try raw.open()
        XCTAssertThrowsError(try raw.call(.getQualifiers)) { XCTAssertEqual($0 as? RamusNetError, .notAuthenticated) }
        XCTAssertThrowsError(try raw.call(name: "engine.noSuchMethod", [])) {
            guard case .unsupported = $0 as? RamusNetError else { return XCTFail("\($0)") }
        }
        raw.close()

        let c = try fx.connect()
        defer { c.close() }
        XCTAssertTrue(c.user.isAdmin)
        XCTAssertEqual(try c.admin.me().login, "admin")
        XCTAssertEqual(fx.server.sessionInfos().filter { $0.login == "admin" }.count, 1)
    }

    func testTooManyFailedLoginsClosesConnection() throws {
        let raw = RamusConnection(host: "127.0.0.1", port: fx.port, callTimeout: 5)
        try raw.open()
        for _ in 0..<5 {
            XCTAssertThrowsError(try raw.call(.login, [.string("admin"), .string("bad")]))
        }
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertThrowsError(try raw.call(.canLogin))
    }

    func testConnectionLimit() throws {
        fx.shutdown()
        fx = try ServerFixture { $0.maxConnections = 1 }
        let a = try fx.connect()
        defer { a.close() }
        XCTAssertFalse(try RamusClient.probe(fx.options()).canLogin)
        XCTAssertThrowsError(try fx.connect()) { XCTAssertEqual($0 as? RamusNetError, .serverBusy) }
    }

    func testEngineOperationsThroughCachedRemoteEngine() throws {
        let m = seedModel(fx.store)
        let c = try fx.connect()
        defer { c.close() }
        let e = c.engine
        XCTAssertEqual(e.qualifiers().map(\.name), ["Processes"])
        let q = e.qualifier(withId: m.q.id)!
        XCTAssertEqual(q.attributes.map(\.name), ["Name", "Location"])
        XCTAssertEqual(Set(e.attributeTypes()), [textType, pointType])

        let el = e.createElement(qualifierId: q.id)
        XCTAssertGreaterThan(el.id, 0)
        e.setAttributeValue(element: el, attribute: m.name, value: "Plan")
        e.setAttributeValue(element: el, attribute: m.point, value: NetPoint(x: 1.5, y: -2))  // converter fallback
        XCTAssertEqual(e.attributeValue(element: el, attribute: m.name) as? String, "Plan")
        XCTAssertEqual(e.element(withId: el.id)?.name, "Plan")
        XCTAssertNil(c.remoteEngine.lastError)

        // Server storage really holds the rows.
        let stored = fx.server.withStorage { $0.binaryAttribute(elementId: el.id, attributeId: m.point.id) }
        XCTAssertEqual((stored.first?.first as? NetPointPersistent)?.x, 1.5)

        // Fresh client (empty cache) reads everything back through bulk load.
        let c2 = try fx.connect()
        defer { c2.close() }
        XCTAssertEqual(c2.engine.attributeValue(element: el, attribute: m.point) as? NetPoint, NetPoint(x: 1.5, y: -2))
        XCTAssertEqual(c2.engine.elements(qualifierId: q.id).map(\.name), ["Plan"])
        XCTAssertEqual(c2.engine.findElements(qualifierId: q.id, attribute: m.name, value: "Plan").map(\.id), [el.id])
        XCTAssertEqual(c2.engine.elementCount(qualifierId: q.id), 1)
        XCTAssertEqual(c2.engine.toUserValue(attribute: m.name, element: el, value: "Plan") as? String, "Plan")

        // Streams, properties, sequences, formulas.
        e.setProperties(path: "/gui/props", ["k": "v"])
        XCTAssertEqual(c2.engine.properties(path: "/gui/props"), ["k": "v"])
        XCTAssertEqual(e.nextValue(sequence: "s"), 1)
        XCTAssertEqual(c2.engine.nextValue(sequence: "s"), 2)
        e.setCalculateInfo(CalculateInfo(elementId: el.id, attributeId: m.name.id, formula: "1+1"))
        XCTAssertEqual(c2.engine.calculateInfo(elementId: el.id, attributeId: m.name.id)?.formula, "1+1")
        let rows = e.binaryAttribute(elementId: el.id, attributeId: m.name.id)
        XCTAssertEqual((rows.first?.first as? NetTextPersistent)?.value, "Plan")

        // Delete.
        e.deleteElement(id: el.id)
        XCTAssertNil(e.element(withId: el.id))
        XCTAssertNil(c.remoteEngine.lastError)
        XCTAssertEqual(fx.server.withStorage { $0.elements(qualifierId: q.id).count }, 0)
    }

    func testTwoClientsSeeEachOthersChanges() throws {
        let m = seedModel(fx.store)
        let a = try fx.connect()
        let b = try fx.connect()
        defer { a.close(); b.close() }

        // b loads the qualifier into its cache first.
        XCTAssertEqual(b.engine.elements(qualifierId: m.q.id).count, 0)

        final class Rec: ElementListener, ElementAttributeListener, QualifierListener, JournalListener {
            var created: [ElementEvent] = []
            var changed: [AttributeEvent] = []
            var qualifierUpdates = 0
            var journal: [Int] = []
            func elementCreated(_ e: ElementEvent) { created.append(e) }
            func attributeChanged(_ e: AttributeEvent) { changed.append(e) }
            func qualifierUpdated(_ e: QualifierEvent) { qualifierUpdates += 1 }
            func afterStore(_ e: JournalEvent) { journal.append(e.command.flatMap { Command.typeCode(of: $0) } ?? -1) }
        }
        let rec = Rec()
        b.engine.addElementListener(rec, qualifier: nil)
        b.engine.addElementAttributeListener(rec, qualifier: nil)
        b.engine.addQualifierListener(rec)
        b.engine.addJournalListener(rec)

        a.engine.startUserTransaction()
        let el = a.engine.createElement(qualifierId: m.q.id)
        a.engine.setAttributeValue(element: el, attribute: m.name, value: "From A")
        a.engine.commitUserTransaction()

        let deadline = Date().addingTimeInterval(5)
        while rec.changed.isEmpty || rec.journal.count < 2, Date() < deadline { b.remoteEngine.waitForRemoteEvents(timeout: 0.2) }
        XCTAssertEqual(rec.created.map { $0.newElement?.id }, [el.id])
        XCTAssertTrue(rec.created[0].isJournaled)                      // other client's events are journaled
        XCTAssertEqual(rec.changed.first?.newValue as? String, "From A")
        XCTAssertTrue(rec.changed.first?.engine === b.engine)
        XCTAssertEqual(rec.journal.count, 2)                           // start + end user transaction markers

        // b's cache was updated by the events (no reload needed).
        XCTAssertEqual(b.engine.attributeValue(element: el, attribute: m.name) as? String, "From A")
        XCTAssertEqual(b.engine.element(withId: el.id)?.name, "From A")

        // b edits; a sees it; ordering preserved with b's own later edit.
        b.engine.setAttributeValue(element: el, attribute: m.name, value: "From B")
        XCTAssertTrue(a.remoteEngine.waitForRemoteEvents(timeout: 5))
        XCTAssertEqual(a.engine.attributeValue(element: el, attribute: m.name) as? String, "From B")
        a.engine.setAttributeValue(element: el, attribute: m.name, value: "A again")
        b.engine.setAttributeValue(element: el, attribute: m.point, value: NetPoint(x: 9, y: 9)) // drains a's push first
        XCTAssertEqual(b.engine.attributeValue(element: el, attribute: m.name) as? String, "A again")

        // Qualifier change invalidates the cache entry on the other side.
        let q2 = a.engine.qualifier(withId: m.q.id)!
        q2.name = "Renamed"
        a.engine.updateQualifier(q2)
        XCTAssertTrue(b.remoteEngine.waitForRemoteEvents(timeout: 5))
        XCTAssertEqual(rec.qualifierUpdates, 1)
        XCTAssertEqual(b.engine.qualifier(withId: m.q.id)?.name, "Renamed")
    }

    func testAccessRulesEnforcedForOrdinaryUsers() throws {
        let m = seedModel(fx.store)
        let other = fx.store.memory.createQualifier()
        other.name = "Other"
        fx.store.memory.updateQualifier(other)
        let admin = try fx.connect()
        defer { admin.close() }
        try makeUser(admin, "ann", qualifiers: [m.q.id])
        let ann = try fx.connect("ann", "pw-ann")
        defer { ann.close() }
        XCTAssertFalse(ann.user.isAdmin)

        // Rules as seen by the client (Java AccessRules proxy).
        XCTAssertFalse(ann.accessRules.canCreateQualifier())
        XCTAssertTrue(ann.accessRules.canCreateElement(qualifierId: m.q.id))
        XCTAssertFalse(ann.accessRules.canCreateElement(qualifierId: other.id))

        // Allowed: edit elements of her qualifier.
        let el = ann.engine.createElement(qualifierId: m.q.id)
        ann.engine.setAttributeValue(element: el, attribute: m.name, value: "mine")
        XCTAssertNil(ann.remoteEngine.lastError)

        // Denied operations come back as accessDenied and change nothing.
        XCTAssertThrowsError(try ann.remoteEngine.checked { _ = ann.engine.createQualifier() }) {
            XCTAssertEqual($0 as? RamusNetError, .accessDenied("Can not create qualifier."))
        }
        XCTAssertThrowsError(try ann.remoteEngine.checked { _ = ann.engine.createElement(qualifierId: other.id) }) {
            XCTAssertEqual($0 as? RamusNetError, .accessDenied("Can not create element."))
        }
        XCTAssertThrowsError(try ann.remoteEngine.checked { ann.engine.deleteAttribute(id: m.name.id) })
        XCTAssertThrowsError(try ann.remoteEngine.checked {
            ann.engine.setAttributeValue(element: nil, attribute: m.name, value: "prop")
        })
        XCTAssertThrowsError(try ann.remoteEngine.checked { ann.engine.setStream(path: "/script/x.js", data: Data()) })
        XCTAssertEqual(fx.server.withStorage { $0.qualifiers().count }, 2)
        XCTAssertNotNil(fx.server.withStorage { $0.attribute(withId: m.name.id) })

        // Admin API is admin-only.
        XCTAssertThrowsError(try ann.admin.users()) { XCTAssertEqual($0 as? RamusNetError, .adminRequired) }
        XCTAssertThrowsError(try ann.admin.createGroup(RamusGroup(name: "x"))) { XCTAssertEqual($0 as? RamusNetError, .adminRequired) }

        // Granting rights takes effect without reconnect.
        try admin.admin.updateGroup(RamusGroup(name: "ann-g", qualifierIds: [m.q.id, other.id]))
        ann.accessRules.invalidate()
        XCTAssertTrue(ann.accessRules.canCreateElement(qualifierId: other.id))
        XCTAssertGreaterThan(ann.engine.createElement(qualifierId: other.id).id, 0)

        // Per-user /user/ streams.
        ann.engine.setStream(path: "/user/gui/layout", data: Data("ann".utf8))
        XCTAssertEqual(fx.server.withStorage { $0.stream(path: "/user/ann/gui/layout") }, Data("ann".utf8))
        XCTAssertNil(admin.engine.stream(path: "/user/gui/layout"))
    }

    func testAdminApiAndPasswordChange() throws {
        let admin = try fx.connect()
        defer { admin.close() }
        XCTAssertEqual(try admin.admin.groups().map(\.name), ["admin", "designers"])   // plugin group auto-created
        var changes = UserAdminChanges()
        changes.groupsToSave = [RamusGroup(name: "bob", qualifierIds: [1])]
        changes.usersToSave = [(RamusUser(login: "bob", name: "Bob", groups: ["bob"]), "pw")]
        try admin.admin.apply(changes)
        XCTAssertEqual(try admin.admin.user(login: "bob")?.groups, ["bob"])
        XCTAssertThrowsError(try admin.admin.createUser(RamusUser(login: "bob", name: "B"), password: "x"))
        XCTAssertThrowsError(try admin.admin.deleteUser(login: "admin"))
        XCTAssertThrowsError(try admin.admin.deleteGroup(named: "admin"))

        let bob = try fx.connect("bob", "pw")
        XCTAssertThrowsError(try bob.admin.changePassword(old: "nope", new: "x"))
        try bob.admin.changePassword(old: "pw", new: "pw2")
        bob.close()
        XCTAssertThrowsError(try fx.connect("bob", "pw"))
        let bob2 = try fx.connect("bob", "pw2")
        XCTAssertEqual(try admin.admin.sessions().compactMap(\.login).sorted(), ["admin", "bob"])
        bob2.close()

        changes = UserAdminChanges()
        changes.usersToDelete = ["bob"]
        changes.groupsToDelete = ["bob"]
        try admin.admin.apply(changes)
        XCTAssertNil(try admin.admin.user(login: "bob"))
        XCTAssertNil(try admin.admin.group(named: "bob"))
    }

    func testChangeLogRecordsUserAndValues() throws {
        let m = seedModel(fx.store)
        let admin = try fx.connect()
        defer { admin.close() }
        try makeUser(admin, "ann", qualifiers: [m.q.id])
        let ann = try fx.connect("ann", "pw-ann")
        defer { ann.close() }
        ann.engine.startUserTransaction()
        let el = ann.engine.createElement(qualifierId: m.q.id)
        ann.engine.setAttributeValue(element: el, attribute: m.name, value: "v1")
        ann.engine.commitUserTransaction()
        ann.engine.setAttributeValue(element: el, attribute: m.name, value: "v2")

        let events = try ann.admin.logEvents(qualifierId: m.q.id)
        XCTAssertGreaterThanOrEqual(events.count, 2)
        XCTAssertEqual(events.first?.user, "ann")
        XCTAssertEqual(events.first?.newValue, "v2")
        XCTAssertEqual(events.first?.oldValue, "v1")
        XCTAssertEqual(events.first?.elementId, el.id)
        XCTAssertTrue(events.contains { $0.newValue == "v1" })
        XCTAssertFalse(try ann.admin.logEvents(limit: 10).isEmpty)
        XCTAssertEqual(try ann.admin.logEvents(qualifierId: 424242).count, 0)
    }

    func testServerExtensionsAndCodecRegistry() throws {
        let m = seedModel(fx.store)
        fx.server.registerExtension("Test.countElements") { ctx, args in
            .int(ctx.engine.elements(qualifierId: args.first?.intValue ?? -1).count)
        }
        let c = try fx.connect()
        defer { c.close() }
        _ = c.engine.createElement(qualifierId: m.q.id)
        XCTAssertEqual(try c.remoteEngine.callExtension("Test.countElements", [m.q.id]) as? Int, 1)
        XCTAssertThrowsError(try c.remoteEngine.callExtension("missing", []))
    }

    func testUndoRedoDisabledAndJournalCalls() throws {
        fx.shutdown()
        fx = try ServerFixture { $0.canUndoRedo = false }
        let c = try fx.connect()
        defer { c.close() }
        XCTAssertFalse(c.canUndoRedo)
        XCTAssertFalse(c.engine.canUndo())
        XCTAssertThrowsError(try c.remoteEngine.checked { c.engine.undoUserTransaction() }) {
            guard case .unsupported = $0 as? RamusNetError else { return XCTFail("\($0)") }
        }
        XCTAssertThrowsError(try c.remoteEngine.checked { c.engine.commitUserTransaction() }) // not started
        c.engine.startUserTransaction()
        XCTAssertTrue(c.engine.isUserTransactionStarted())
        c.engine.commitUserTransaction()
        XCTAssertFalse(c.engine.isUserTransactionStarted())
    }

    func testSaveOnCommitAndStop() throws {
        let m = seedModel(fx.store)
        let c = try fx.connect()
        c.engine.startUserTransaction()
        _ = c.engine.createElement(qualifierId: m.q.id)
        c.engine.commitUserTransaction()
        let deadline = Date().addingTimeInterval(4)
        while fx.store.saveCount == 0 && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(fx.store.saveCount, 1)
        _ = c.engine.createElement(qualifierId: m.q.id)   // dirty again, saved on stop
        var lost = false
        c.remoteEngine.errorHandler = { e, _ in if case .notConnected = e { lost = true } }
        fx.server.stop()
        XCTAssertEqual(fx.store.saveCount, 2)
        Thread.sleep(forTimeInterval: 0.2)
        _ = c.engine.qualifiers()
        XCTAssertTrue(lost || c.remoteEngine.lastError != nil)
    }

    func testReconnectAfterServerRestart() throws {
        let m = seedModel(fx.store)
        let c = try fx.connect()
        defer { c.close() }
        XCTAssertEqual(c.engine.elements(qualifierId: m.q.id).count, 0)
        // Kick the session; the client notices and reconnects explicitly.
        let id = fx.server.sessionInfos().first!.sessionId
        fx.server.disconnect(sessionId: id)
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertTrue(c.engine.qualifiers().isEmpty)          // failed call -> neutral value
        XCTAssertNotNil(c.remoteEngine.lastError)
        _ = fx.store.memory.createElement(qualifierId: m.q.id) // changed while away
        try c.reconnect()
        XCTAssertEqual(c.state, .connected)
        XCTAssertEqual(c.engine.elements(qualifierId: m.q.id).count, 1) // cache was cleared
    }

    func testAutomaticReconnect() throws {
        fx.shutdown()
        fx = try ServerFixture()
        var o = fx.options()
        o.autoReconnect = true
        o.eventDelivery = .queue(DispatchQueue(label: "test.client"))
        let c = try RamusClient.connect(o, login: "admin", password: ServerFixture.adminPassword,
                                        pluginFactory: PluginFactory(providers: [NetTestProvider()]))
        defer { c.close() }
        let reconnected = expectation(description: "reconnected")
        c.onReconnected = { reconnected.fulfill() }
        fx.server.disconnect(sessionId: fx.server.sessionInfos().first!.sessionId)
        wait(for: [reconnected], timeout: 10)
        XCTAssertEqual(c.state, .connected)
        XCTAssertNotNil(c.engine.attributeTypes().first)
    }

    func testHTTPEndpoints() throws {
        fx.shutdown()
        fx = try ServerFixture { $0.http = RamusHTTPConfiguration(host: "127.0.0.1", port: 0) }
        let m = seedModel(fx.store)
        _ = fx.store.memory.createElement(qualifierId: m.q.id)
        let port = try XCTUnwrap(fx.server.httpPort)
        func get(_ path: String, auth: String? = nil) throws -> (Int, Data) {
            var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
            if let a = auth { req.setValue("Basic " + Data(a.utf8).base64EncodedString(), forHTTPHeaderField: "Authorization") }
            let sem = DispatchSemaphore(value: 0)
            var out: (Int, Data) = (0, Data())
            URLSession.shared.dataTask(with: req) { d, r, _ in
                out = ((r as? HTTPURLResponse)?.statusCode ?? 0, d ?? Data())
                sem.signal()
            }.resume()
            _ = sem.wait(timeout: .now() + 10)
            return out
        }
        let (s1, d1) = try get("/status")
        XCTAssertEqual(s1, 200)
        XCTAssertTrue(String(decoding: d1, as: UTF8.self).contains("\"protocol\":1"))
        XCTAssertEqual(try get("/model/qualifiers").0, 401)
        XCTAssertEqual(try get("/model/qualifiers", auth: "admin:wrong").0, 401)
        let (s2, d2) = try get("/model/qualifiers", auth: "admin:" + ServerFixture.adminPassword)
        XCTAssertEqual(s2, 200)
        XCTAssertTrue(String(decoding: d2, as: UTF8.self).contains("Processes"))
        XCTAssertEqual(try get("/model/qualifiers/\(m.q.id)/elements", auth: "admin:" + ServerFixture.adminPassword).0, 200)
        let (s3, d3) = try get("/backup.rsf", auth: "admin:" + ServerFixture.adminPassword)
        XCTAssertEqual(s3, 200)
        XCTAssertEqual(String(decoding: d3, as: UTF8.self), "RSF:1")
        XCTAssertEqual(try get("/nope", auth: "admin:" + ServerFixture.adminPassword).0, 404)
        XCTAssertEqual(try get("/log?qualifier=1", auth: "admin:" + ServerFixture.adminPassword).0, 200)
    }

    func testLightServerControllerStartStopRestart() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("light-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        var p = LightServerPreferences(baseDirectory: base.path)
        p.host = "127.0.0.1"
        p.port = 0
        let stores = MemoryModelStore()
        let ctl = RamusLightServer(preferences: p, storeFactory: { _ in stores })
        ctl.passwordIterations = 1000
        var statuses: [RamusLightServer.Status] = []
        ctl.onStatusChange = { statuses.append($0) }
        try ctl.start()
        guard case .running(let port, nil) = ctl.status else { return XCTFail("\(ctl.status)") }
        XCTAssertGreaterThan(port, 0)
        let pw = try XCTUnwrap(ctl.generatedAdminPassword)
        var o = RamusClient.Options(host: "127.0.0.1", port: port)
        o.eventDelivery = .manual
        o.autoReconnect = false
        let c = try RamusClient.connect(o, login: "admin", password: pw, pluginFactory: PluginFactory(providers: [NetTestProvider()]))
        c.close()
        try ctl.restart()
        if case .running = ctl.status {} else { XCTFail() }
        ctl.stop()
        XCTAssertEqual(ctl.status, .stopped)
        XCTAssertTrue(stores.closed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: base.appendingPathComponent("users.json").path))
        try p.save(to: base.appendingPathComponent("conf/ramus-server.json"))
        XCTAssertEqual(LightServerPreferences.load(from: base.appendingPathComponent("conf/ramus-server.json")), p)
    }
}
