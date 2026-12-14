// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.{UserFactoryImpl,CheckableUserFactory,UserProviderImpl} and
// the users/groups/users_groups/group_qualifier_access tables of server/create.sql.
// Storage changed from SQL tables with clear-text passwords to a JSON file with PBKDF2 hashes.

import Foundation
import CryptoKit

/// PBKDF2-HMAC-SHA256 password hashing (CryptoKit HMAC). Format:
/// `pbkdf2-sha256$<iterations>$<salt base64>$<hash base64>`.
public enum PasswordHasher {
    /// OWASP 2023 recommendation for PBKDF2-HMAC-SHA256.
    public static let defaultIterations = 600_000

    public static func hash(_ password: String, iterations: Int = defaultIterations) -> String {
        var salt = [UInt8](repeating: 0, count: 16)
        var rng = SystemRandomNumberGenerator()
        for i in 0..<salt.count { salt[i] = rng.next() }
        let dk = pbkdf2(password: Array(password.utf8), salt: salt, iterations: iterations, keyLength: 32)
        return "pbkdf2-sha256$\(iterations)$\(Data(salt).base64EncodedString())$\(Data(dk).base64EncodedString())"
    }

    /// Constant-time verification. Unknown formats never verify.
    public static func verify(_ password: String, against stored: String) -> Bool {
        let parts = stored.split(separator: "$", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "pbkdf2-sha256", let it = Int(parts[1]), it > 0, it <= 10_000_000,
              let salt = Data(base64Encoded: String(parts[2])), let expected = Data(base64Encoded: String(parts[3])),
              !expected.isEmpty else { return false }
        let dk = pbkdf2(password: Array(password.utf8), salt: [UInt8](salt), iterations: it, keyLength: expected.count)
        var diff: UInt8 = 0
        for (a, b) in zip(dk, expected) { diff |= a ^ b }
        return diff == 0 && dk.count == expected.count
    }

    /// RFC 8018 PBKDF2 with HMAC-SHA256.
    public static func pbkdf2(password: [UInt8], salt: [UInt8], iterations: Int, keyLength: Int) -> [UInt8] {
        let key = SymmetricKey(data: password)
        var out: [UInt8] = []
        var block: UInt32 = 1
        while out.count < keyLength {
            var msg = salt
            msg += [UInt8(block >> 24), UInt8((block >> 16) & 0xFF), UInt8((block >> 8) & 0xFF), UInt8(block & 0xFF)]
            var u = [UInt8](HMAC<SHA256>.authenticationCode(for: msg, using: key))
            var t = u
            if iterations > 1 {
                for _ in 1..<iterations {
                    u = [UInt8](HMAC<SHA256>.authenticationCode(for: u, using: key))
                    for i in 0..<t.count { t[i] ^= u[i] }
                }
            }
            out += t
            block += 1
        }
        return Array(out.prefix(keyLength))
    }
}

/// Users, groups and group rights of one server (Java `UserFactory` over the SQL tables).
/// Thread-safe. Persists to `fileURL` (JSON, written atomically, mode 0600) after each change;
/// `fileURL == nil` keeps everything in memory.
public final class UserStore: @unchecked Sendable {
    struct StoredUser: Codable {
        var login: String
        var name: String
        var passwordHash: String
        var groups: [String]
    }

    struct FileContents: Codable {
        var version: Int
        var users: [StoredUser]
        var groups: [RamusGroup]
    }

    public let fileURL: URL?
    /// PBKDF2 iterations for new hashes.
    public let iterations: Int
    private let lock = NSLock()
    private var users: [String: StoredUser] = [:]
    private var groups: [String: RamusGroup] = [:]

    public init(fileURL: URL?, iterations: Int = PasswordHasher.defaultIterations) throws {
        self.fileURL = fileURL
        self.iterations = iterations
        if let url = fileURL, FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            let contents = try JSONDecoder().decode(FileContents.self, from: data)
            for u in contents.users { users[u.login] = u }
            for g in contents.groups { groups[g.name] = g }
        }
    }

    /// Java `create.sql` bootstrap (group "admin", user "admin" in it). Java used the password
    /// "admin"; here the caller provides one, or a random one is generated and returned.
    /// Does nothing (returns nil) when an admin user already exists.
    @discardableResult
    public func bootstrapIfNeeded(adminPassword: String?) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        if groups[RamusGroup.adminGroupName] == nil { groups[RamusGroup.adminGroupName] = RamusGroup(name: RamusGroup.adminGroupName) }
        guard users["admin"] == nil else { try persistLocked(); return nil }
        let pw = adminPassword ?? UserStore.randomPassword()
        users["admin"] = StoredUser(login: "admin", name: "Administrator", passwordHash: PasswordHasher.hash(pw, iterations: iterations),
                                    groups: [RamusGroup.adminGroupName])
        try persistLocked()
        return adminPassword == nil ? pw : nil
    }

    /// Java `EngineFactory.checkIfGroupsExists`: creates the groups plugins declare (`Plugin.groups`).
    public func ensureGroups(_ names: [String]) throws {
        lock.lock(); defer { lock.unlock() }
        var changed = false
        for n in names where groups[n] == nil {
            groups[n] = RamusGroup(name: n)
            changed = true
        }
        if changed { try persistLocked() }
    }

    static func randomPassword() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var rng = SystemRandomNumberGenerator()
        return String((0..<16).map { _ in alphabet[Int(rng.next(upperBound: UInt64(alphabet.count)))] })
    }

    // MARK: authentication

    /// Java `RamusService.login` password check. Returns nil for unknown login or wrong password.
    public func authenticate(login: String, password: String) -> RamusUser? {
        lock.lock()
        let stored = users[login]
        lock.unlock()
        guard let s = stored else {
            // Equalize timing for unknown logins.
            _ = PasswordHasher.verify(password, against: UserStore.dummyHash(iterations))
            return nil
        }
        return PasswordHasher.verify(password, against: s.passwordHash) ? public_(s) : nil
    }

    private static let dummyLock = NSLock()
    nonisolated(unsafe) private static var dummies: [Int: String] = [:]
    private static func dummyHash(_ iterations: Int) -> String {
        dummyLock.lock(); defer { dummyLock.unlock() }
        if let d = dummies[iterations] { return d }
        let d = PasswordHasher.hash("dummy", iterations: iterations)
        dummies[iterations] = d
        return d
    }

    /// Java `UserProvider.changePassword` (old password now required).
    public func changePassword(login: String, oldPassword: String, newPassword: String) throws {
        guard !newPassword.isEmpty else { throw RamusNetError.invalidArgument("Password must not be empty") }
        lock.lock()
        let stored = users[login]
        lock.unlock()
        guard var s = stored else { throw RamusNetError.notFound("user \(login)") }
        guard PasswordHasher.verify(oldPassword, against: s.passwordHash) else {
            throw RamusNetError.invalidArgument("Current password is wrong")
        }
        s.passwordHash = PasswordHasher.hash(newPassword, iterations: iterations)
        lock.lock(); defer { lock.unlock() }
        users[login] = s
        try persistLocked()
    }

    // MARK: queries (Java UserFactory)

    /// Java `getUsers()` — ordered by login.
    public func allUsers() -> [RamusUser] {
        lock.lock(); defer { lock.unlock() }
        return users.values.sorted { $0.login < $1.login }.map(public_)
    }

    /// Java `getUser(String)`.
    public func user(login: String) -> RamusUser? {
        lock.lock(); defer { lock.unlock() }
        return users[login].map(public_)
    }

    /// Java `getGroups()` — ordered by name.
    public func allGroups() -> [RamusGroup] {
        lock.lock(); defer { lock.unlock() }
        return groups.values.sorted { $0.name < $1.name }
    }

    /// Java `getGroup(String)` (Java returned an empty group object; here the stored group).
    public func group(named name: String) -> RamusGroup? {
        lock.lock(); defer { lock.unlock() }
        return groups[name]
    }

    /// Groups of a user with their qualifier lists (what Java's `User.getGroups()` held).
    public func groups(of user: RamusUser) -> [RamusGroup] {
        lock.lock(); defer { lock.unlock() }
        return user.groups.map { groups[$0] ?? RamusGroup(name: $0) }
    }

    // MARK: mutations (Java UserFactory)

    /// Java `createUser(User)`.
    public func createUser(_ user: RamusUser, password: String) throws {
        let login = user.login.trimmingCharacters(in: .whitespaces)
        guard !login.isEmpty, login.count <= 60 else { throw RamusNetError.invalidArgument("Login must be 1...60 characters") }
        guard !password.isEmpty else { throw RamusNetError.invalidArgument("Password must not be empty") }
        let hash = PasswordHasher.hash(password, iterations: iterations)
        lock.lock(); defer { lock.unlock() }
        guard users[login] == nil else { throw RamusNetError.invalidArgument("User \(login) exists") }
        try checkGroupsExistLocked(user.groups)
        users[login] = StoredUser(login: login, name: user.name, passwordHash: hash, groups: uniqueSorted(user.groups))
        try persistLocked()
    }

    /// Java `updateUser(User)`: name, password (if given) and group membership. The "admin"
    /// user always stays in group "admin" (Java intended this but tested the *name*).
    public func updateUser(_ user: RamusUser, password: String?) throws {
        var hash: String?
        if let p = password {
            guard !p.isEmpty else { throw RamusNetError.invalidArgument("Password must not be empty") }
            hash = PasswordHasher.hash(p, iterations: iterations)
        }
        lock.lock(); defer { lock.unlock() }
        guard var s = users[user.login] else { throw RamusNetError.notFound("user \(user.login)") }
        var gs = user.groups
        if user.login == "admin" && !gs.contains(RamusGroup.adminGroupName) { gs.append(RamusGroup.adminGroupName) }
        try checkGroupsExistLocked(gs)
        s.name = user.name
        s.groups = uniqueSorted(gs)
        if let h = hash { s.passwordHash = h }
        users[user.login] = s
        try persistLocked()
    }

    /// Java `deleteUser(String)`; "admin" can't be deleted (Java ignored the call silently).
    public func deleteUser(login: String) throws {
        guard login != "admin" else { throw RamusNetError.invalidArgument("User admin can not be deleted") }
        lock.lock(); defer { lock.unlock() }
        guard users.removeValue(forKey: login) != nil else { throw RamusNetError.notFound("user \(login)") }
        try persistLocked()
    }

    /// Java `createGroup(Group)`.
    public func createGroup(_ group: RamusGroup) throws {
        let name = group.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 60 else { throw RamusNetError.invalidArgument("Group name must be 1...60 characters") }
        lock.lock(); defer { lock.unlock() }
        guard groups[name] == nil else { throw RamusNetError.invalidArgument("Group \(name) exists") }
        groups[name] = RamusGroup(name: name, qualifierIds: Array(Set(group.qualifierIds)).sorted())
        try persistLocked()
    }

    /// Java `updateGroup(Group)`: replaces the qualifier list.
    public func updateGroup(_ group: RamusGroup) throws {
        lock.lock(); defer { lock.unlock() }
        guard groups[group.name] != nil else { throw RamusNetError.notFound("group \(group.name)") }
        groups[group.name] = RamusGroup(name: group.name, qualifierIds: Array(Set(group.qualifierIds)).sorted())
        try persistLocked()
    }

    /// Java `deleteGroup(String)`: also removes memberships; "admin" can't be deleted.
    public func deleteGroup(named name: String) throws {
        guard name != RamusGroup.adminGroupName else { throw RamusNetError.invalidArgument("Group admin can not be deleted") }
        lock.lock(); defer { lock.unlock() }
        guard groups.removeValue(forKey: name) != nil else { throw RamusNetError.notFound("group \(name)") }
        for (k, var u) in users where u.groups.contains(name) {
            u.groups.removeAll { $0 == name }
            users[k] = u
        }
        try persistLocked()
    }

    // MARK: helpers

    private func public_(_ s: StoredUser) -> RamusUser { RamusUser(login: s.login, name: s.name, groups: s.groups) }

    private func uniqueSorted(_ a: [String]) -> [String] { Array(Set(a)).sorted() }

    private func checkGroupsExistLocked(_ names: [String]) throws {
        for n in names where groups[n] == nil { throw RamusNetError.invalidArgument("Unknown group \(n)") }
    }

    private func persistLocked() throws {
        guard let url = fileURL else { return }
        let contents = FileContents(version: 1, users: users.values.sorted { $0.login < $1.login },
                                    groups: groups.values.sorted { $0.name < $1.name })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(contents)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
