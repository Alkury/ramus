// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.net.common.{User,Group,UserFactory,UserProvider,Logable} and the
// log row of com.ramussoft.server.StorageLogExtension (table ramus_qualifiers_log).

import Foundation

/// Java `net.common.User` without the password (passwords never leave the server; Java sent
/// them in clear text to every admin client and to the user himself).
///
/// Equality: by `login` (Java `equals`).
public struct RamusUser: Hashable, CustomStringConvertible, Codable {
    public var login: String
    public var name: String
    /// Names of the groups the user belongs to (Java `List<Group>`; group rights are looked up
    /// by name — use `RamusGroup` for the qualifier list).
    public var groups: [String]

    public init(login: String, name: String, groups: [String] = []) {
        self.login = login
        self.name = name
        self.groups = groups
    }

    /// Java `isAdmin()`: member of group "admin".
    public var isAdmin: Bool { isGroupPresent(RamusGroup.adminGroupName) }
    /// Java `isGroupPresent(String)`.
    public func isGroupPresent(_ groupName: String) -> Bool { groups.contains(groupName) }

    public static func == (l: RamusUser, r: RamusUser) -> Bool { l.login == r.login }
    public func hash(into h: inout Hasher) { h.combine(login) }

    /// Java `toString()`.
    public var description: String { "User name: \"\(name)\", login: \"\(login)\", password [HIDE]" }
}

/// Java `net.common.Group`: a named set of qualifier (catalog) ids whose elements members may
/// create/update/delete. Equality: by `name`.
public struct RamusGroup: Hashable, CustomStringConvertible, Codable {
    /// Java hard-coded name of the administrators group (`"admin"`).
    public static let adminGroupName = "admin"

    public var name: String
    /// Java `getQualifierIds()` — sorted ascending like Java's `ORDER BY qualifier_id`.
    public var qualifierIds: [Int]

    public init(name: String, qualifierIds: [Int] = []) {
        self.name = name
        self.qualifierIds = qualifierIds
    }

    public static func == (l: RamusGroup, r: RamusGroup) -> Bool { l.name == r.name }
    public func hash(into h: inout Hasher) { h.combine(name) }
    public var description: String { name }
}

/// One row of the server change log (Java table `ramus_qualifiers_log` as read by
/// `StorageLogExtension.EventMapper`): who changed what, when, old/new textual values.
public struct ServerLogEvent: Hashable, Codable {
    /// Java `logger.Event.DATA_*` change types.
    public static let dataCreated = 0
    public static let dataRemoved = 1
    public static let dataUpdated = 2

    public var id: Int
    public var time: Date
    /// Log extension type, normally `"engine"`.
    public var type: String
    public var user: String?
    public var changeType: Int
    public var oldValue: String?
    public var newValue: String?
    public var attributeId: Int?
    public var elementId: Int?
    public var qualifierId: Int?

    public init(id: Int, time: Date, type: String = "engine", user: String?, changeType: Int,
                oldValue: String?, newValue: String?, attributeId: Int?, elementId: Int?, qualifierId: Int?) {
        self.id = id
        self.time = time
        self.type = type
        self.user = user
        self.changeType = changeType
        self.oldValue = oldValue
        self.newValue = newValue
        self.attributeId = attributeId
        self.elementId = elementId
        self.qualifierId = qualifierId
    }

    /// Java `AbstractEventTableModel.getType` keys: "EventType.created" / ".removed" / ".changed".
    public var changeTypeKey: String {
        switch changeType {
        case ServerLogEvent.dataCreated: return "EventType.created"
        case ServerLogEvent.dataRemoved: return "EventType.removed"
        default: return "EventType.changed"
        }
    }

    /// Value of a filter key used by Java `getEventsWithParams` (`attribute_id`, `element_id`,
    /// `qualifier_id`).
    public func value(forKey key: String) -> Int? {
        switch key {
        case "attribute_id": return attributeId
        case "element_id": return elementId
        case "qualifier_id": return qualifierId
        default: return nil
        }
    }
}

/// A connected client session as shown in the server control UI (no Java counterpart; the Java
/// server only kept `Hashtable<Thread, String> logins`).
public struct SessionInfo: Hashable, Codable {
    public var sessionId: Int
    /// nil until the client logged in.
    public var login: String?
    public var userName: String?
    public var remoteAddress: String
    public var connectedAt: Date
    public var isAdmin: Bool

    public init(sessionId: Int, login: String?, userName: String?, remoteAddress: String, connectedAt: Date, isAdmin: Bool) {
        self.sessionId = sessionId
        self.login = login
        self.userName = userName
        self.remoteAddress = remoteAddress
        self.connectedAt = connectedAt
        self.isAdmin = isAdmin
    }
}
