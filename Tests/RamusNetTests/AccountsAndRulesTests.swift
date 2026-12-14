// Part of Ramus for macOS, GPL-3.0.

import XCTest
@testable import RamusCore
@testable import RamusNet

final class PasswordTests: XCTestCase {
    func testPBKDF2Vectors() {
        func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
        let p = Array("password".utf8), s = Array("salt".utf8)
        XCTAssertEqual(hex(PasswordHasher.pbkdf2(password: p, salt: s, iterations: 1, keyLength: 32)),
                       "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        XCTAssertEqual(hex(PasswordHasher.pbkdf2(password: p, salt: s, iterations: 2, keyLength: 32)),
                       "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
        XCTAssertEqual(hex(PasswordHasher.pbkdf2(password: p, salt: s, iterations: 4096, keyLength: 32)),
                       "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    func testHashAndVerify() {
        let h = PasswordHasher.hash("s3cret", iterations: 1000)
        XCTAssertTrue(h.hasPrefix("pbkdf2-sha256$1000$"))
        XCTAssertFalse(h.contains("s3cret"))
        XCTAssertTrue(PasswordHasher.verify("s3cret", against: h))
        XCTAssertFalse(PasswordHasher.verify("s3cret!", against: h))
        XCTAssertFalse(PasswordHasher.verify("s3cret", against: "s3cret"))
        XCTAssertNotEqual(h, PasswordHasher.hash("s3cret", iterations: 1000)) // salted
    }
}

final class UserStoreTests: XCTestCase {
    func testJavaUserFactorySemanticsAndPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("users-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s = try UserStore(fileURL: url, iterations: 500)
        let generated = try s.bootstrapIfNeeded(adminPassword: nil)
        XCTAssertNotNil(generated)
        XCTAssertTrue(s.user(login: "admin")!.isAdmin)
        XCTAssertNotNil(s.authenticate(login: "admin", password: generated!))
        XCTAssertNil(try s.bootstrapIfNeeded(adminPassword: "x"))   // already bootstrapped

        try s.createGroup(RamusGroup(name: "editors", qualifierIds: [5, 3, 5]))
        XCTAssertEqual(s.group(named: "editors")?.qualifierIds, [3, 5])
        XCTAssertThrowsError(try s.createGroup(RamusGroup(name: "editors")))
        try s.createUser(RamusUser(login: "ann", name: "Ann", groups: ["editors"]), password: "pw1")
        XCTAssertThrowsError(try s.createUser(RamusUser(login: "ann", name: "x"), password: "p"))
        XCTAssertThrowsError(try s.createUser(RamusUser(login: "bob", name: "Bob", groups: ["nope"]), password: "p"))
        XCTAssertNil(s.authenticate(login: "ann", password: "wrong"))
        XCTAssertNil(s.authenticate(login: "nobody", password: "pw1"))
        XCTAssertEqual(s.authenticate(login: "ann", password: "pw1")?.name, "Ann")

        // admin keeps the admin group; admin user/group can't be deleted.
        try s.updateUser(RamusUser(login: "admin", name: "Root", groups: []), password: nil)
        XCTAssertTrue(s.user(login: "admin")!.isAdmin)
        XCTAssertThrowsError(try s.deleteUser(login: "admin"))
        XCTAssertThrowsError(try s.deleteGroup(named: "admin"))

        try s.changePassword(login: "ann", oldPassword: "pw1", newPassword: "pw2")
        XCTAssertThrowsError(try s.changePassword(login: "ann", oldPassword: "pw1", newPassword: "pw3"))

        // Reload from disk; no plaintext stored.
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.contains("pw2"))
        let s2 = try UserStore(fileURL: url, iterations: 500)
        XCTAssertEqual(s2.authenticate(login: "ann", password: "pw2")?.groups, ["editors"])
        XCTAssertEqual(s2.user(login: "admin")?.name, "Root")

        try s2.deleteGroup(named: "editors")
        XCTAssertEqual(s2.user(login: "ann")?.groups, [])
        try s2.deleteUser(login: "ann")
        XCTAssertNil(s2.user(login: "ann"))
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }
}

final class ServerAccessRulesTests: XCTestCase {
    func testPermissionSemanticsMatchJava() throws {
        let store = MemoryModelStore()
        let m = seedModel(store)
        let other = store.memory.createQualifier(); other.name = "Other"; store.memory.updateQualifier(other)
        let qq = store.memory.createSystemQualifier(); qq.name = qualifiersQualifierName; store.memory.updateQualifier(qq)
        let sys = store.memory.createSystemQualifier(); sys.name = "Hierarchy"; store.memory.updateQualifier(sys)
        let e1 = store.memory.createElement(qualifierId: m.q.id)
        let e2 = store.memory.createElement(qualifierId: other.id)

        let users = try UserStore(fileURL: nil, iterations: 100)
        try users.bootstrapIfNeeded(adminPassword: "a")
        try users.createGroup(RamusGroup(name: "proc", qualifierIds: [m.q.id]))
        try users.createUser(RamusUser(login: "ann", name: "Ann", groups: ["proc"]), password: "p")
        var login = "ann"
        let r = ServerAccessRules(engine: store.memory, userStore: users, login: { login })

        // ordinary user
        XCTAssertFalse(r.canCreateQualifier())
        XCTAssertFalse(r.canCreateAttribute())
        XCTAssertFalse(r.canDeleteAttribute(m.name.id))
        XCTAssertFalse(r.canUpdateAttribute(m.name.id))
        XCTAssertTrue(r.canCreateElement(qualifierId: m.q.id))
        XCTAssertFalse(r.canCreateElement(qualifierId: other.id))
        XCTAssertTrue(r.canUpdateElement(e1.id, attributeId: m.name.id))
        XCTAssertFalse(r.canUpdateElement(e2.id, attributeId: m.name.id))
        XCTAssertFalse(r.canUpdateElement(-1, attributeId: m.name.id))        // attribute property: admin only
        XCTAssertTrue(r.canDeleteElements([e1.id]))
        XCTAssertFalse(r.canDeleteElements([e1.id, e2.id]))
        XCTAssertTrue(r.canUpdateQualifier(m.q.id))
        XCTAssertTrue(r.canUpdateQualifier(sys.id))                          // system qualifier
        XCTAssertFalse(r.canUpdateQualifier(qq.id))                          // QualifiersQualifier
        XCTAssertFalse(r.canUpdateQualifier(9999))                           // unknown
        XCTAssertFalse(r.canDeleteQualifier(m.q.id))
        XCTAssertTrue(r.canDeleteQualifier(sys.id))
        XCTAssertTrue(r.canUpdateAttribute(qualifierId: m.q.id, attributeId: m.name.id))
        XCTAssertTrue(r.canReadQualifier(other.id))
        XCTAssertTrue(r.canUpdateStream(path: "/user/gui/x"))
        XCTAssertFalse(r.canUpdateStream(path: "/script/a.js"))
        XCTAssertFalse(r.canCreateScript())

        // rights edits apply immediately
        try users.updateGroup(RamusGroup(name: "proc", qualifierIds: [m.q.id, other.id]))
        XCTAssertTrue(r.canCreateElement(qualifierId: other.id))

        // admin
        login = "admin"
        XCTAssertTrue(r.canCreateQualifier())
        XCTAssertTrue(r.canUpdateQualifier(qq.id))
        XCTAssertTrue(r.canUpdateElement(-1, attributeId: m.name.id))
        XCTAssertTrue(r.canUpdateStream(path: "/script/a.js"))

        // unknown/logged-out user gets nothing
        login = "ghost"
        XCTAssertFalse(r.canCreateElement(qualifierId: m.q.id))
    }

    func testGuardedStorageRecordsDenialsAndUserStreams() throws {
        let store = MemoryModelStore()
        let m = seedModel(store)
        let users = try UserStore(fileURL: nil, iterations: 100)
        try users.bootstrapIfNeeded(adminPassword: "a")
        try users.createUser(RamusUser(login: "ann", name: "Ann"), password: "p")
        var login = "ann"
        let rules = ServerAccessRules(engine: store.memory, userStore: users, login: { login })
        let g = GuardedIEngine(base: store.memory, rules: rules, login: { login })
        let e = g.createElement(qualifierId: m.q.id)
        XCTAssertEqual(e.id, -1)
        XCTAssertEqual(g.violation, .accessDenied("Can not create element."))
        g.resetViolation()
        g.setStream(path: "/user/gui/layout", data: Data([1]))
        XCTAssertNil(g.violation)
        XCTAssertEqual(store.memory.streams["/user/ann/gui/layout"], Data([1]))
        XCTAssertEqual(g.stream(path: "/user/gui/layout"), Data([1]))
        g.setStream(path: "no-slash", data: nil)
        XCTAssertEqual(g.violation, .accessDenied("Path should start with / symbol."))
        login = "admin"
        g.resetViolation()
        XCTAssertNil(g.stream(path: "/user/gui/layout"))   // admin sees raw paths
        XCTAssertGreaterThan(g.createElement(qualifierId: m.q.id).id, 0)
        XCTAssertNil(g.violation)
    }
}

final class ChangeLogTests: XCTestCase {
    func testStoreQueryAndReload() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = try ServerChangeLog(fileURL: url)
        func ev(_ q: Int, _ e: Int?, _ v: String?) -> ServerLogEvent {
            ServerLogEvent(id: log.nextId(), time: Date(), user: "ann", changeType: ServerLogEvent.dataUpdated,
                           oldValue: nil, newValue: v, attributeId: 1, elementId: e, qualifierId: q)
        }
        log.append(ev(1, 10, "a"))
        log.append(ev(1, 11, "b"))
        log.append(ev(2, 12, "c"))
        log.append(ev(2, 12, nil))   // skipped: no values
        XCTAssertEqual(log.events(limit: 10).map(\.newValue), ["c", "b", "a"])
        XCTAssertEqual(log.events(keys: ["qualifier_id"], values: [1], limit: 10).map(\.newValue), ["b", "a"])
        XCTAssertEqual(log.events(keys: ["qualifier_id", "element_id"], values: [1, 10], limit: 10).map(\.newValue), ["a"])
        XCTAssertEqual(log.events(keys: ["bogus"], values: [1], limit: 10).count, 0)
        let log2 = try ServerChangeLog(fileURL: url)
        XCTAssertEqual(log2.events(limit: 1).first?.newValue, "c")
        XCTAssertEqual(log2.nextId(), 4)
    }
}
