// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.ServerAccessRules (permission semantics kept exactly).
//
// Java looked the user up by thread (TcpServer `logins` / Spring SecurityContext) and cached
// users for 5 s; here every session owns its rules object and re-reads the user (and the
// groups' qualifier lists) from the `UserStore` on each check, so rights edits apply at once.

import Foundation
import RamusCore

/// Java `StandardAttributesPlugin.QUALIFIERS_QUALIFIER`: the system qualifier listing the user
/// catalogs; only admins may change it.
public let qualifiersQualifierName = "QualifiersQualifier"

/// Multi-user rules:
/// * read anything;
/// * admins (group "admin") may do everything;
/// * create/delete attributes, create qualifiers, update attribute definitions, edit
///   `/script/` streams, create scripts: admin only;
/// * create elements in / update / delete elements of / update a qualifier: when one of the
///   user's groups lists the qualifier, or the qualifier is a system qualifier other than
///   "QualifiersQualifier";
/// * delete a qualifier: admin, or any system qualifier;
/// * attribute *property* values (element id -1) and unknown qualifiers: admin only.
public final class ServerAccessRules: AccessRules {
    /// Storage used for qualifier lookups (Java passed the shared `ServerIEngineImpl`).
    public let engine: IEngine
    public let userStore: UserStore
    private let loginProvider: () -> String?

    public init(engine: IEngine, userStore: UserStore, login: @escaping () -> String?) {
        self.engine = engine
        self.userStore = userStore
        self.loginProvider = login
    }

    /// Java `getUser()`.
    public var user: RamusUser? { loginProvider().flatMap { userStore.user(login: $0) } }

    /// Java private `isAdmin()`.
    public var isAdmin: Bool { user?.isAdmin ?? false }

    /// Java private `isHasAccess(long qualifierId)`.
    public func hasAccess(qualifierId: Int) -> Bool {
        guard let user = user else { return false }
        if user.isAdmin { return true }
        if qualifierId == -1 { return false }
        for g in userStore.groups(of: user) {
            if g.name == RamusGroup.adminGroupName { return true }
            if g.qualifierIds.contains(qualifierId) { return true }
        }
        guard let q = engine.qualifier(withId: qualifierId) else { return false }
        if q.isSystem {
            if q.name == qualifiersQualifierName { return false }
            return true
        }
        return false
    }

    public func canCreateAttribute() -> Bool { isAdmin }
    public func canCreateElement(qualifierId: Int) -> Bool { hasAccess(qualifierId: qualifierId) }
    public func canCreateQualifier() -> Bool { isAdmin }
    public func canDeleteAttribute(_ attributeId: Int) -> Bool { isAdmin }

    public func canDeleteElements(_ elementIds: [Int]) -> Bool {
        var checked = Set<Int>()
        for id in elementIds {
            let q = engine.qualifierId(forElement: id)
            if checked.insert(q).inserted, !hasAccess(qualifierId: q) { return false }
        }
        return true
    }

    public func canDeleteQualifier(_ qualifierId: Int) -> Bool {
        if isAdmin { return true }
        guard let q = engine.qualifier(withId: qualifierId) else { return false }
        return q.isSystem
    }

    public func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool { true }
    public func canReadElement(_ elementId: Int) -> Bool { true }
    public func canReadElement(_ elementId: Int, attributeId: Int) -> Bool { true }
    public func canReadQualifier(_ qualifierId: Int) -> Bool { true }
    public func canUpdateAttribute(_ attributeId: Int) -> Bool { isAdmin }
    public func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool { hasAccess(qualifierId: qualifierId) }

    public func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool {
        hasAccess(qualifierId: elementId < 0 ? -1 : engine.qualifierId(forElement: elementId))
    }

    public func canUpdateQualifier(_ qualifierId: Int) -> Bool { hasAccess(qualifierId: qualifierId) }
    public func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList { DeleteStatusList() }

    public func canUpdateStream(path: String) -> Bool {
        if path.hasPrefix("/script/") { return isAdmin }
        return true
    }

    public func canCreateScript() -> Bool { isAdmin }
}
