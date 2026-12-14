// Part of Ramus for macOS, GPL-3.0.
// RamusNet protocol v1 — RPC method table. Names follow the Java method names the Java client
// sent in `CallParameters.methodName` (com.ramussoft.client.TcpClientEngine / TcpLightClient),
// prefixed by facet. Arguments are positional (`args` array of the REQUEST frame).
//
// Notation: q = Qualifier record, a = Attribute record, e = Element record, t = AttributeType
// record, tx = Transaction record, ci = CalculateInfo record, v = attribute value (see
// WireCoder.encodeAttributeValue), rows = [[persistent]].

import Foundation

/// Every method of protocol v1.
public enum RemoteMethod: String, CaseIterable {
    // MARK: session (Java Logable / UserProvider) — "public" ones need no login
    /// `[] -> bool` (Java `canLogin`). public
    case canLogin = "session.canLogin"
    /// `[login, password] -> user` or error authenticationFailed/serverBusy (Java `login`). public
    case login = "session.login"
    /// `[] -> bool` (Java `canUndoRedo`). public
    case canUndoRedo = "session.canUndoRedo"
    /// `[] -> bool` (Java `isAdmin`).
    case isAdmin = "session.isAdmin"
    /// `[] -> user` (Java `UserProvider.me`).
    case me = "session.me"
    /// `[oldPassword, newPassword] -> null` (Java `UserProvider.changePassword`, old password
    /// now verified by the server).
    case changePassword = "session.changePassword"
    /// `[] -> null`; server closes the connection (Java `closeConnection`). public
    case closeConnection = "session.close"

    // MARK: IEngine
    case createQualifier = "engine.createQualifier"              // [id] -> q
    case createSystemQualifier = "engine.createSystemQualifier"  // [id] -> q
    case getQualifier = "engine.getQualifier"                    // [id] -> q|null
    case getQualifiers = "engine.getQualifiers"                  // [] -> [q]
    case getSystemQualifiers = "engine.getSystemQualifiers"      // [] -> [q]
    case getSystemQualifier = "engine.getSystemQualifier"        // [name] -> q|null
    case getQualifierByName = "engine.getQualifierByName"        // [name] -> q|null
    case updateQualifier = "engine.updateQualifier"              // [q] -> null
    case deleteQualifier = "engine.deleteQualifier"              // [id] -> null
    case createAttribute = "engine.createAttribute"              // [id, t] -> a
    case createSystemAttribute = "engine.createSystemAttribute"  // [t] -> a
    case getAttribute = "engine.getAttribute"                    // [id] -> a|null
    case getAttributes = "engine.getAttributes"                  // [] -> [a]
    case getSystemAttributes = "engine.getSystemAttributes"      // [] -> [a]
    case getAttributeByName = "engine.getAttributeByName"        // [name] -> a|null
    case getSystemAttribute = "engine.getSystemAttribute"        // [name] -> a|null
    case updateAttribute = "engine.updateAttribute"              // [a] -> null
    case deleteAttribute = "engine.deleteAttribute"              // [id] -> null
    case getAttributeTypes = "engine.getAttributeTypes"          // [] -> [t]
    case getSystemAttributeTypes = "engine.getSystemAttributeTypes" // [] -> [t]
    case createElement = "engine.createElement"                  // [qualifierId, elementId] -> e
    case getElement = "engine.getElement"                        // [id] -> e|null
    case getElementByName = "engine.getElementByName"            // [name, qualifierId] -> e|null
    case getElements = "engine.getElements"                      // [qualifierId] -> [e]
    case getElementsByFind = "engine.getElementsByFind"          // [qualifierId, a, [findObject]] -> [e]
    case getElementCount = "engine.getElementCountForQualifier"  // [qualifierId] -> int
    case getQualifierIdForElement = "engine.getQualifierIdForElement" // [elementId] -> int
    case deleteElement = "engine.deleteElement"                  // [id] -> null
    case setElementQualifier = "engine.setElementQualifier"      // [elementId, qualifierId] -> null
    case getBinaryElements = "engine.getBinaryElements"          // [qualifierId, [attrId]] -> [[e, [rows]]]
    case getBinaryAttribute = "engine.getBinaryAttribute"        // [elementId, attributeId] -> rows
    case getBinaryBranchAttribute = "engine.getBinaryBranchAttribute" // [e, a, branch] -> rows
    case setBinaryAttribute = "engine.setBinaryAttribute"        // [e, a, tx] -> bool
    case getAttributeWhatWillBeDeleted = "engine.getAttributeWhatWillBeDeleted"       // [elementId] -> [tx]
    case getAttributesWhatWillBeDeleted = "engine.getAttributesWhatWillBeDeleted"     // [elementId, [a]] -> [tx]
    case getAttributePropertyWhatWillBeDeleted = "engine.getAttributePropertyWhatWillBeDeleted" // [attributeId] -> tx
    case getQualifierAttributeWhatWillBeDeleted = "engine.getQualifierAttributeWhatWillBeDeleted" // [q, a] -> [[e, tx]]
    case getId = "engine.getId"                                  // [] -> int
    case getStreamNames = "engine.getStreamNames"                // [] -> [string]
    case deleteStream = "engine.deleteStream"                    // [path] -> bool
    case getStream = "engine.getStream"                          // [path] -> data|null
    case setStream = "engine.setStream"                          // [path, data|null] -> null
    case nextValue = "engine.nextValue"                          // [sequence] -> int
    case setCalculateInfo = "engine.setCalculateInfo"            // [ci] -> null
    case getCalculateInfo = "engine.getCalculateInfo"            // [e, a] -> ci|null
    case getDependences = "engine.getDependences"                // [e, a, auto] -> [ci]
    case findCalculateInfos = "engine.findCalculateInfos"        // [likePattern, auto] -> [ci]
    case createBranch = "engine.createBranch"                    // [parent, reason, type, module] -> int
    case createBranchWithId = "engine.createBranchWithId"        // [parent, branchId, reason, type, module] -> null
    case deleteBranch = "engine.deleteBranch"                    // [branchId] -> null
    case getActiveBranch = "engine.getActiveBranch"              // [] -> int
    case setActiveBranch = "engine.setActiveBranch"              // [branchId] -> null
    case getRootBranch = "engine.getRootBranch"                  // [] -> branch
    case updateBranch = "engine.updateBranch"                    // [branch] -> null

    // MARK: Engine (typed values)
    case getElementsValues = "engine.getElementsValues"          // [q, [a]] -> [[e, [v]]]
    case getAttributeValue = "engine.getAttributeValue"          // [e|null, a] -> v
    case setAttributeValue = "engine.setAttributeValue"          // [e|null, a, v] -> null
    case toUserValue = "engine.toUserValue"                      // [a, e|null, v] -> any
    case findElements = "engine.findElements"                    // [qualifierId, a, v] -> [e]
    case replaceElements = "engine.replaceElements"              // [[e], e] -> null
    case setUndoableStream = "engine.setUndoableStream"          // [path, data|null] -> null

    // MARK: Journaled
    case canUndo = "journal.canUndo"
    case canRedo = "journal.canRedo"
    case startUserTransaction = "journal.startUserTransaction"
    case commitUserTransaction = "journal.commitUserTransaction"
    case rollbackUserTransaction = "journal.rollbackUserTransaction"
    case undoUserTransaction = "journal.undoUserTransaction"
    case redoUserTransaction = "journal.redoUserTransaction"
    case isUserTransactionStarted = "journal.isUserTransactionStarted"
    case setNoUndoPoint = "journal.setNoUndoPoint"
    case getJournalBranch = "journal.getBranch"
    case isJournalEnabled = "journal.isEnabled"

    // MARK: AccessRules (Java AccessRules proxy) — all `-> bool` unless noted
    case canReadQualifier = "rules.canReadQualifier"             // [qualifierId]
    case canReadElement = "rules.canReadElement"                 // [elementId]
    case canReadElementAttribute = "rules.canReadElementAttribute" // [elementId, attributeId]
    case canReadAttribute = "rules.canReadAttribute"             // [qualifierId, attributeId]
    case canUpdateQualifier = "rules.canUpdateQualifier"         // [qualifierId]
    case canUpdateElement = "rules.canUpdateElement"             // [elementId, attributeId]
    case canUpdateAttribute = "rules.canUpdateAttribute"         // [attributeId]
    case canUpdateQualifierAttribute = "rules.canUpdateQualifierAttribute" // [qualifierId, attributeId]
    case canDeleteQualifier = "rules.canDeleteQualifier"         // [qualifierId]
    case canDeleteElements = "rules.canDeleteElements"           // [[elementId]]
    case canDeleteAttribute = "rules.canDeleteAttribute"         // [attributeId]
    case canCreateQualifier = "rules.canCreateQualifier"         // []
    case canCreateElement = "rules.canCreateElement"             // [qualifierId]
    case canCreateAttribute = "rules.canCreateAttribute"         // []
    case elementsDeleteStatusList = "rules.getElementsDeleteStatusList" // [[elementId]] -> deleteStatusList
    case canUpdateStream = "rules.canUpdateStream"               // [path]
    case canCreateScript = "rules.canCreateScript"               // []

    // MARK: admin (Java UserFactory via CheckableUserFactory) — admin only
    case getUsers = "admin.getUsers"                             // [] -> [user]
    case getUser = "admin.getUser"                               // [login] -> user|null
    case createUser = "admin.createUser"                         // [user, password] -> null
    case updateUser = "admin.updateUser"                         // [user, password|null] -> null
    case deleteUser = "admin.deleteUser"                         // [login] -> null
    case getGroups = "admin.getGroups"                           // [] -> [group]
    case getGroup = "admin.getGroup"                             // [name] -> group|null
    case createGroup = "admin.createGroup"                       // [group] -> null
    case updateGroup = "admin.updateGroup"                       // [group] -> null
    case deleteGroup = "admin.deleteGroup"                       // [name] -> null
    case getSessions = "admin.getSessions"                       // [] -> [sessionInfo]

    // MARK: log (Java ILog.getEvents / getEventsWithParams) — any logged-in user
    case getLogEvents = "log.getEvents"                          // [limit] -> [logEvent]
    case getLogEventsWithParams = "log.getEventsWithParams"      // [[key], [value], limit] -> [logEvent]

    // MARK: extension point
    /// `[functionName, args(array)] -> any` — plugin-registered server functions
    /// (replaces Java's forwarding of plugin functional-interface methods by name).
    case callExtension = "ext.call"

    /// Access level needed to call the method.
    public enum Level { case anonymous, user, admin }

    public var level: Level {
        switch self {
        case .canLogin, .login, .canUndoRedo, .closeConnection: return .anonymous
        case .getUsers, .getUser, .createUser, .updateUser, .deleteUser, .getGroups, .getGroup,
             .createGroup, .updateGroup, .deleteGroup, .getSessions: return .admin
        default: return .user
        }
    }
}
