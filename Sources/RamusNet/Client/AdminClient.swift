// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: the `UserFactory` / `UserProvider` / `ILog` proxies of com.ramussoft.client.TcpLightClient
// used by AdminPanelPlugin + EditUsersDialog (user/group admin), ClientPlugin (change password)
// and LogPlugin (change log).

import Foundation

/// Account, administration and log API for the UI. All methods are blocking and throwing.
/// Admin-only calls throw `RamusNetError.adminRequired` for ordinary users (Java's
/// `CheckableUserFactory` silently returned null / ignored them).
public final class AdminClient {
    public let engine: RemoteEngine
    private var coder: WireCoder { engine.coder }

    public init(engine: RemoteEngine) { self.engine = engine }

    private func call(_ m: RemoteMethod, _ args: [WireValue] = []) throws -> WireValue { try engine.invoke(m, args) }

    // MARK: own account (Java UserProvider / Logable)

    /// Java `UserProvider.me()`.
    public func me() throws -> RamusUser { try coder.decodeUser(call(.me)) }
    /// Java `Logable.isAdmin()`.
    public func isAdmin() throws -> Bool { try call(.isAdmin).boolValue ?? false }
    /// Java `UserProvider.changePassword` — the old password is verified by the server.
    public func changePassword(old: String, new: String) throws { _ = try call(.changePassword, [.string(old), .string(new)]) }

    // MARK: users & groups (Java UserFactory)

    public func users() throws -> [RamusUser] { try (call(.getUsers).arrayValue ?? []).map(coder.decodeUser) }
    public func user(login: String) throws -> RamusUser? {
        let w = try call(.getUser, [.string(login)])
        return w.isNull ? nil : try coder.decodeUser(w)
    }
    public func createUser(_ user: RamusUser, password: String) throws {
        _ = try call(.createUser, [coder.encodeUser(user), .string(password)])
    }
    /// `password == nil` keeps the current password.
    public func updateUser(_ user: RamusUser, password: String? = nil) throws {
        _ = try call(.updateUser, [coder.encodeUser(user), password.map { .string($0) } ?? .null])
    }
    public func deleteUser(login: String) throws { _ = try call(.deleteUser, [.string(login)]) }

    public func groups() throws -> [RamusGroup] { try (call(.getGroups).arrayValue ?? []).map(coder.decodeGroup) }
    public func group(named name: String) throws -> RamusGroup? {
        let w = try call(.getGroup, [.string(name)])
        return w.isNull ? nil : try coder.decodeGroup(w)
    }
    public func createGroup(_ group: RamusGroup) throws { _ = try call(.createGroup, [coder.encodeGroup(group)]) }
    /// Replaces the group's qualifier (catalog) rights.
    public func updateGroup(_ group: RamusGroup) throws { _ = try call(.updateGroup, [coder.encodeGroup(group)]) }
    public func deleteGroup(named name: String) throws { _ = try call(.deleteGroup, [.string(name)]) }

    /// Applies the pending edits of the "Edit users" dialog in Java's order (`EditUsersDialog.onOk`):
    /// create/update groups, create/update users, delete groups, delete users.
    public func apply(_ changes: UserAdminChanges) throws {
        let existingGroups = Set(try groups().map(\.name))
        for g in changes.groupsToSave {
            if existingGroups.contains(g.name) { try updateGroup(g) } else { try createGroup(g) }
        }
        let existingUsers = Set(try users().map(\.login))
        for (u, pw) in changes.usersToSave {
            if existingUsers.contains(u.login) { try updateUser(u, password: pw) }
            else {
                guard let pw = pw else { throw RamusNetError.invalidArgument("password required for new user \(u.login)") }
                try createUser(u, password: pw)
            }
        }
        for g in changes.groupsToDelete { try deleteGroup(named: g) }
        for u in changes.usersToDelete { try deleteUser(login: u) }
    }

    /// Connected clients (admin).
    public func sessions() throws -> [SessionInfo] { try (call(.getSessions).arrayValue ?? []).map(coder.decodeSessionInfo) }

    // MARK: change log (Java ILog)

    /// Java `getEvents(int)`: newest first.
    public func logEvents(limit: Int = 150) throws -> [ServerLogEvent] {
        try (call(.getLogEvents, [.int(limit)]).arrayValue ?? []).map(coder.decodeLogEvent)
    }

    /// Java `getEventsWithParams(new String[]{"qualifier_id"}, new Object[]{qId}, 150)` etc.
    public func logEvents(qualifierId: Int? = nil, elementId: Int? = nil, attributeId: Int? = nil, limit: Int = 150) throws -> [ServerLogEvent] {
        var keys: [WireValue] = [], values: [WireValue] = []
        if let q = qualifierId { keys.append(.string("qualifier_id")); values.append(.int(q)) }
        if let e = elementId { keys.append(.string("element_id")); values.append(.int(e)) }
        if let a = attributeId { keys.append(.string("attribute_id")); values.append(.int(a)) }
        guard !keys.isEmpty else { return try logEvents(limit: limit) }
        return try (call(.getLogEventsWithParams, [.array(keys), .array(values), .int(limit)]).arrayValue ?? []).map(coder.decodeLogEvent)
    }
}

/// Batched edits of the user-administration dialog (Java `EditUsersDialog` kept
/// `usersToUpdate`, `groupsToUpdate`, `usersToDelete`, `groupsToDelete` and applied them on OK).
public struct UserAdminChanges {
    /// Users to create or update; password nil = keep (update) — required for new users.
    public var usersToSave: [(RamusUser, String?)] = []
    public var groupsToSave: [RamusGroup] = []
    public var usersToDelete: [String] = []
    public var groupsToDelete: [String] = []
    public init() {}
}
