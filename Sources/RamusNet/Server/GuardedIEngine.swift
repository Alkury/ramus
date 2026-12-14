// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: the access checks of com.ramussoft.core.impl.IEngineImpl
// (`throwExaptionIfNotCan(getAccessor().canXxx(...), "Can not ...")`, stream path checks) and the
// per-user "/user/" stream paths of com.ramussoft.server.ServerIEngineImpl.
//
// Java enforced the rules inside the storage engine and threw RuntimeExceptions. The Swift
// `IEngine` protocol is non-throwing, so this decorator records the first denial in
// `violation` and returns a neutral value; the RPC dispatcher turns it into an
// `accessDenied` error and drops the events of the failed call.

import Foundation
import RamusCore

/// Storage decorator placed between a session's engine stack and the shared storage.
public final class GuardedIEngine: IEngine {
    public let base: IEngine
    /// Rules of the session (nil: no checks).
    public var rules: AccessRules?
    /// Login for per-user stream paths ("/user/..." -> "/user/<login>/..."); nil or "admin"
    /// see the raw paths (Java `ServerIEngineImpl.transformStreamName`).
    public var login: () -> String?
    /// First denial since the last `resetViolation()`.
    public private(set) var violation: RamusNetError?

    public init(base: IEngine, rules: AccessRules?, login: @escaping () -> String?) {
        self.base = base
        self.rules = rules
        self.login = login
    }

    public func resetViolation() { violation = nil }

    @discardableResult
    private func allow(_ ok: Bool, _ message: String) -> Bool {
        if !ok && violation == nil { violation = .accessDenied(message) }
        return ok
    }

    private func check(_ test: (AccessRules) -> Bool, _ message: String) -> Bool {
        guard let r = rules else { return true }
        return allow(test(r), message)
    }

    /// Java `transformStreamName`.
    public func transformStreamPath(_ path: String) -> String {
        guard path.hasPrefix("/user/"), let l = login(), l != "admin" else { return path }
        return "/user/" + l + String(path.dropFirst("/user".count))
    }

    /// `/elements/<elementId>/<attributeId>/...` -> (elementId, attributeId).
    static func elementPath(_ path: String) -> (Int, Int)? {
        let parts = path.split(separator: "/")
        guard parts.count >= 3, parts[0] == "elements", let e = Int(parts[1]), let a = Int(parts[2]) else { return nil }
        return (e, a)
    }

    // MARK: Qualifiers
    public func createQualifier() -> Qualifier { createQualifier(id: -1) }
    public func createQualifier(id: Int) -> Qualifier {
        guard check({ $0.canCreateQualifier() }, "Can not create qualifier.") else { return Qualifier(id: -1) }
        return base.createQualifier(id: id)
    }
    public func createSystemQualifier() -> Qualifier { base.createSystemQualifier() }
    public func createSystemQualifier(id: Int) -> Qualifier { base.createSystemQualifier(id: id) }
    public func qualifier(withId id: Int) -> Qualifier? {
        guard check({ $0.canReadQualifier(id) }, "Can not get qualifier.") else { return nil }
        return base.qualifier(withId: id)
    }
    public func qualifiers() -> [Qualifier] {
        guard let r = rules else { return base.qualifiers() }
        return base.qualifiers().filter { r.canReadQualifier($0.id) }
    }
    public func systemQualifiers() -> [Qualifier] { base.systemQualifiers() }
    public func systemQualifier(named name: String) -> Qualifier? { base.systemQualifier(named: name) }
    public func qualifier(named name: String) -> Qualifier? { base.qualifier(named: name) }
    public func updateQualifier(_ qualifier: Qualifier) {
        guard check({ $0.canUpdateQualifier(qualifier.id) }, "Can not update qualifier.") else { return }
        base.updateQualifier(qualifier)
    }
    public func deleteQualifier(id: Int) {
        guard check({ $0.canDeleteQualifier(id) }, "Can not delete qualifier.") else { return }
        base.deleteQualifier(id: id)
    }

    // MARK: Attributes
    public func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    public func createAttribute(id: Int, type: AttributeType) -> Attribute {
        guard check({ $0.canCreateAttribute() }, "Can not create attribute.") else { return Attribute(id: -1, attributeType: type) }
        return base.createAttribute(id: id, type: type)
    }
    public func createSystemAttribute(_ type: AttributeType) -> Attribute { base.createSystemAttribute(type) }
    public func attribute(withId id: Int) -> Attribute? { base.attribute(withId: id) }
    public func attributes() -> [Attribute] { base.attributes() }
    public func systemAttributes() -> [Attribute] { base.systemAttributes() }
    public func attribute(named name: String) -> Attribute? { base.attribute(named: name) }
    public func systemAttribute(named name: String) -> Attribute? { base.systemAttribute(named: name) }
    public func updateAttribute(_ attribute: Attribute) {
        guard check({ $0.canUpdateAttribute(attribute.id) }, "Can not update attribute.") else { return }
        base.updateAttribute(attribute)
    }
    public func deleteAttribute(id: Int) {
        guard check({ $0.canDeleteAttribute(id) }, "Can not delete attribute.") else { return }
        base.deleteAttribute(id: id)
    }
    public func attributeTypes() -> [AttributeType] { base.attributeTypes() }
    public func systemAttributeTypes() -> [AttributeType] { base.systemAttributeTypes() }

    // MARK: Elements
    public func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    public func createElement(qualifierId: Int, elementId: Int) -> Element {
        guard check({ $0.canCreateElement(qualifierId: qualifierId) }, "Can not create element.") else {
            return Element(id: -1, qualifierId: qualifierId, name: nil)
        }
        return base.createElement(qualifierId: qualifierId, elementId: elementId)
    }
    public func element(withId id: Int) -> Element? {
        let q = base.qualifierId(forElement: id)
        guard check({ $0.canReadQualifier(q) }, "Can not get element.") else { return nil }
        return base.element(withId: id)
    }
    public func element(named name: String, qualifierId: Int) -> Element? { base.element(named: name, qualifierId: qualifierId) }
    public func elements(qualifierId: Int) -> [Element] {
        guard check({ $0.canReadQualifier(qualifierId) }, "Can not get qualifier.") else { return [] }
        return base.elements(qualifierId: qualifierId)
    }
    public func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        guard check({ $0.canReadQualifier(qualifierId) }, "Can not get qualifier.") else { return [] }
        return base.elements(qualifierId: qualifierId, attribute: attribute, findObjects: findObjects)
    }
    public func elementCount(qualifierId: Int) -> Int { base.elementCount(qualifierId: qualifierId) }
    public func qualifierId(forElement elementId: Int) -> Int { base.qualifierId(forElement: elementId) }
    public func deleteElement(id: Int) {
        guard check({ $0.canDeleteElements([id]) }, "Can not delete element.") else { return }
        base.deleteElement(id: id)
    }
    public func setElementQualifier(elementId: Int, qualifierId: Int) {
        // Not checked by Java; RamusNet requires update rights on both qualifiers.
        let old = base.qualifierId(forElement: elementId)
        guard check({ $0.canUpdateQualifier(old) && $0.canUpdateQualifier(qualifierId) }, "Can not move element.") else { return }
        base.setElementQualifier(elementId: elementId, qualifierId: qualifierId)
    }

    // MARK: Raw attribute data
    public func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        for a in attributeIds {
            guard check({ $0.canReadAttribute(qualifierId: qualifierId, attributeId: a) }, "Can not get attribute for qualifier.") else {
                return [:]
            }
        }
        return base.binaryElements(qualifierId: qualifierId, attributeIds: attributeIds)
    }
    public func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        guard elementId < 0 || check({ $0.canReadElement(elementId, attributeId: attributeId) }, "Can not get attribute.") else { return [] }
        return base.binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    public func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        guard elementId < 0 || check({ $0.canReadElement(elementId, attributeId: attributeId) }, "Can not get attribute.") else { return [] }
        return base.binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branchId)
    }
    @discardableResult
    public func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        // Java: attribute properties of Core.Variant attributes are always writable.
        if elementId < 0, let a = base.attribute(withId: attributeId), a.attributeType.description == "Core.Variant" {
            return base.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
        }
        guard check({ $0.canUpdateElement(elementId, attributeId: attributeId) }, "Can not update element.") else { return false }
        return base.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }
    public func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] {
        guard check({ $0.canDeleteElements([elementId]) },
                    "Can not get attributes what will be deleted, as you can not delete element.") else { return [] }
        return base.attributeWhatWillBeDeleted(elementId: elementId)
    }
    public func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        guard check({ $0.canDeleteElements([elementId]) },
                    "Can not get attributes what will be deleted, as you can not delete element.") else { return [] }
        return base.attributesWhatWillBeDeleted(elementId: elementId, attributes: attributes)
    }
    public func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        guard check({ $0.canDeleteAttribute(attributeId) },
                    "Can not get attributes what will be deleted, as can not delete element.") else { return Transaction() }
        return base.attributePropertyWhatWillBeDeleted(attributeId: attributeId)
    }
    public func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        guard check({ $0.canUpdateQualifier(qualifierId) },
                    "Can not get attributes what will be deleted, as can not update qualifier.") else { return [:] }
        return base.attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: attributeId)
    }

    public var id: Int { base.id }

    // MARK: Streams
    public func streamNames() -> [String] { base.streamNames() }
    @discardableResult
    public func deleteStream(path: String) -> Bool {
        let p = transformStreamPath(path)
        if let (e, a) = GuardedIEngine.elementPath(p) {
            guard check({ $0.canUpdateElement(e, attributeId: a) }, "You can not update path \(p)") else { return false }
        }
        guard check({ $0.canUpdateStream(path: p) }, "Can not update stream.") else { return false }
        return base.deleteStream(path: p)
    }
    public func stream(path: String) -> Data? {
        let p = transformStreamPath(path)
        if let (e, a) = GuardedIEngine.elementPath(p) {
            guard check({ $0.canReadElement(e, attributeId: a) }, "You can not read path \(p)") else { return nil }
        }
        return base.stream(path: p)
    }
    public func setStream(path: String, data: Data?) {
        let p = transformStreamPath(path)
        guard allow(p.hasPrefix("/"), "Path should start with / symbol.") else { return }
        if let (e, a) = GuardedIEngine.elementPath(p) {
            guard check({ $0.canUpdateElement(e, attributeId: a) }, "You can not update path \(p)") else { return }
        }
        guard check({ $0.canUpdateStream(path: p) }, "Can not update stream.") else { return }
        base.setStream(path: p, data: data)
    }

    // MARK: Sequences / formulas
    public func nextValue(sequence: String) -> Int { base.nextValue(sequence: sequence) }
    public func setCalculateInfo(_ info: CalculateInfo) {
        guard check({ $0.canUpdateElement(info.elementId, attributeId: info.attributeId) }, "Can not update element.") else { return }
        base.setCalculateInfo(info)
    }
    public func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? { base.calculateInfo(elementId: elementId, attributeId: attributeId) }
    public func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        base.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculate)
    }
    public func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        base.findCalculateInfos(like: pattern, autoRecalculate: autoRecalculate)
    }

    // MARK: Branches (not checked by Java)
    @discardableResult
    public func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        base.createBranch(parent: parent, reason: reason, type: type, module: module)
    }
    public func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        base.createBranch(parent: parent, branchId: branchId, reason: reason, type: type, module: module)
    }
    public func deleteBranch(_ branchId: Int) { base.deleteBranch(branchId) }
    public var activeBranch: Int { base.activeBranch }
    public func setActiveBranch(_ branchId: Int) { base.setActiveBranch(branchId) }
    public func rootBranch() -> Branch { base.rootBranch() }
    public func updateBranch(_ branch: Branch) { base.updateBranch(branch) }
}
