// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.{AccessRules,EngineAccassor,
// IntegrityAccessor,LocalAccessor,PlugableEngineAccessor} and
// com.ramussoft.core.impl.IntegrityAccessorSuit.

import Foundation

/// Java `AccessRules`: permission checks (UI asks before editing).
public protocol AccessRules: AnyObject {
    func canReadQualifier(_ qualifierId: Int) -> Bool
    func canReadElement(_ elementId: Int) -> Bool
    func canReadElement(_ elementId: Int, attributeId: Int) -> Bool
    func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool
    func canUpdateQualifier(_ qualifierId: Int) -> Bool
    func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool
    /// Java `canUpdateAttribute(long attribueId)`.
    func canUpdateAttribute(_ attributeId: Int) -> Bool
    func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool
    func canDeleteQualifier(_ qualifierId: Int) -> Bool
    func canDeleteElements(_ elementIds: [Int]) -> Bool
    func canDeleteAttribute(_ attributeId: Int) -> Bool
    func canCreateQualifier() -> Bool
    func canCreateElement(qualifierId: Int) -> Bool
    func canCreateAttribute() -> Bool
    /// Java `getElementsDeleteStatusList(long[])`.
    func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList
    func canUpdateStream(path: String) -> Bool
    /// Java `canCreateStript()` (sic).
    func canCreateScript() -> Bool
}

/// Java `EngineAccassor` (sic): access rules that also aggregate plugin delete statuses.
public protocol EngineAccessor: AccessRules {
    /// Java `getAttributeDeleteStatus(long qualifierId, long attributeId)`.
    func attributeDeleteStatus(qualifierId: Int, attributeId: Int) -> DeleteStatusList
    /// Java `getAttributeDeleteStatus(long attributeId)`.
    func attributeDeleteStatus(attributeId: Int) -> DeleteStatusList
    /// Java `getQualifierDeleteStatus(long)`.
    func qualifierDeleteStatus(qualifierId: Int) -> DeleteStatusList
}

/// Allows everything. Handy default for tests and tools.
open class AllowAllAccessRules: AccessRules {
    public init() {}
    open func canReadQualifier(_ qualifierId: Int) -> Bool { true }
    open func canReadElement(_ elementId: Int) -> Bool { true }
    open func canReadElement(_ elementId: Int, attributeId: Int) -> Bool { true }
    open func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool { true }
    open func canUpdateQualifier(_ qualifierId: Int) -> Bool { true }
    open func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool { true }
    open func canUpdateAttribute(_ attributeId: Int) -> Bool { true }
    open func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool { true }
    open func canDeleteQualifier(_ qualifierId: Int) -> Bool { true }
    open func canDeleteElements(_ elementIds: [Int]) -> Bool { true }
    open func canDeleteAttribute(_ attributeId: Int) -> Bool { true }
    open func canCreateQualifier() -> Bool { true }
    open func canCreateElement(qualifierId: Int) -> Bool { true }
    open func canCreateAttribute() -> Bool { true }
    open func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList { DeleteStatusList() }
    open func canUpdateStream(path: String) -> Bool { true }
    open func canCreateScript() -> Bool { true }
}

/// Java `IntegrityAccessor`: referential-integrity checks for attribute/qualifier deletion;
/// everything else allowed (Java left those abstract; `LocalAccessor` allowed them).
open class IntegrityAccessor: AllowAllAccessRules {
    public let engine: IEngine

    public init(engine: IEngine) {
        self.engine = engine
        super.init()
    }

    /// An attribute used by any qualifier (except "HistoryQualifier"; ElementList attributes
    /// in the user list are allowed) can't be deleted.
    open override func canDeleteAttribute(_ attributeId: Int) -> Bool {
        for q in engine.qualifiers() + engine.systemQualifiers() where q.name != "HistoryQualifier" {
            for a in q.attributes where !IntegrityAccessor.isElementList(a.attributeType) && a.id == attributeId {
                return false
            }
            if q.systemAttributes.contains(where: { $0.id == attributeId }) { return false }
        }
        return true
    }

    static func isElementList(_ t: AttributeType) -> Bool {
        t.pluginName == "Core" && t.typeName == "ElementList"
    }

    /// Only empty qualifiers can be deleted.
    open override func canDeleteQualifier(_ qualifierId: Int) -> Bool {
        engine.elements(qualifierId: qualifierId).isEmpty
    }
}

/// Java `LocalAccessor`: single-user rules; non-leaf branches are read-only for deletion/scripts.
open class LocalAccessor: IntegrityAccessor {
    /// Java abstract `isBranchLeaf()`.
    open var isBranchLeaf: Bool { preconditionFailure("\(type(of: self)).isBranchLeaf is abstract") }

    open override func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList {
        isBranchLeaf ? DeleteStatusList() : DeleteStatusList(alwaysDenied: true)
    }

    open override func canCreateScript() -> Bool { isBranchLeaf }
}

/// Java `PlugableEngineAccessor`: delegates to base rules and consults every plugin.
open class PlugableEngineAccessor: EngineAccessor {
    public let deligate: AccessRules
    public let pluginFactory: PluginFactory
    public unowned let engine: IEngine

    public init(engine: IEngine, delegate: AccessRules, pluginFactory: PluginFactory) {
        self.engine = engine
        self.deligate = delegate
        self.pluginFactory = pluginFactory
    }

    open func attributeDeleteStatus(qualifierId: Int, attributeId: Int) -> DeleteStatusList {
        var l = DeleteStatusList()
        for p in pluginFactory.plugins { l.add(p.elementDeleteStatus(qualifierId: qualifierId, attributeId: attributeId, engine: engine)) }
        return l
    }

    open func attributeDeleteStatus(attributeId: Int) -> DeleteStatusList {
        var l = DeleteStatusList()
        for p in pluginFactory.plugins { l.add(p.attributeDeleteStatus(attributeId: attributeId, engine: engine)) }
        return l
    }

    open func qualifierDeleteStatus(qualifierId: Int) -> DeleteStatusList {
        var l = DeleteStatusList()
        for p in pluginFactory.plugins { l.add(p.qualifierDeleteStatus(qualifierId: qualifierId, engine: engine)) }
        return l
    }

    open func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList {
        var l = DeleteStatusList()
        for p in pluginFactory.plugins { l.add(p.elementsDeleteStatus(elementIds: elementIds, engine: engine)) }
        return l
    }

    open func canDeleteAttribute(_ attributeId: Int) -> Bool {
        deligate.canDeleteAttribute(attributeId) && attributeDeleteStatus(attributeId: attributeId).canDelete
    }

    open func canDeleteElements(_ elementIds: [Int]) -> Bool {
        guard deligate.canDeleteElements(elementIds) else { return false }
        return pluginFactory.plugins.allSatisfy { $0.canDeleteElements(elementIds, engine: engine) }
    }

    open func canDeleteQualifier(_ qualifierId: Int) -> Bool {
        deligate.canDeleteQualifier(qualifierId) && qualifierDeleteStatus(qualifierId: qualifierId).canDelete
    }

    open func canCreateAttribute() -> Bool { deligate.canCreateAttribute() }
    open func canCreateElement(qualifierId: Int) -> Bool { deligate.canCreateElement(qualifierId: qualifierId) }
    open func canCreateQualifier() -> Bool { deligate.canCreateQualifier() }
    open func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        deligate.canReadAttribute(qualifierId: qualifierId, attributeId: attributeId)
    }
    open func canReadElement(_ elementId: Int) -> Bool { deligate.canReadElement(elementId) }
    open func canReadElement(_ elementId: Int, attributeId: Int) -> Bool { deligate.canReadElement(elementId, attributeId: attributeId) }
    open func canReadQualifier(_ qualifierId: Int) -> Bool { deligate.canReadQualifier(qualifierId) }
    open func canUpdateAttribute(_ attributeId: Int) -> Bool { deligate.canUpdateAttribute(attributeId) }
    open func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        deligate.canUpdateAttribute(qualifierId: qualifierId, attributeId: attributeId)
    }
    open func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool {
        deligate.canUpdateElement(elementId, attributeId: attributeId)
    }
    open func canUpdateQualifier(_ qualifierId: Int) -> Bool { deligate.canUpdateQualifier(qualifierId) }
    open func canUpdateStream(path: String) -> Bool { deligate.canUpdateStream(path: path) }
    open func canCreateScript() -> Bool { deligate.canCreateScript() }
}

/// Java `core.impl.IntegrityAccessorSuit`: AND of several `AccessRules`.
open class IntegrityAccessorSuit: AccessRules {
    public private(set) var accessors: [AccessRules] = []

    public init() {}

    public func addAccessRules(_ accessor: AccessRules) { accessors.append(accessor) }
    public func clearAccessors() { accessors.removeAll() }

    private func all(_ test: (AccessRules) -> Bool) -> Bool { accessors.allSatisfy(test) }

    open func canCreateAttribute() -> Bool { all { $0.canCreateAttribute() } }
    open func canCreateElement(qualifierId: Int) -> Bool { all { $0.canCreateElement(qualifierId: qualifierId) } }
    open func canCreateQualifier() -> Bool { all { $0.canCreateQualifier() } }
    open func canDeleteAttribute(_ attributeId: Int) -> Bool { all { $0.canDeleteAttribute(attributeId) } }
    open func canDeleteElements(_ elementIds: [Int]) -> Bool { all { $0.canDeleteElements(elementIds) } }
    open func canDeleteQualifier(_ qualifierId: Int) -> Bool { all { $0.canDeleteQualifier(qualifierId) } }
    open func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        all { $0.canReadAttribute(qualifierId: qualifierId, attributeId: attributeId) }
    }
    open func canReadElement(_ elementId: Int) -> Bool { all { $0.canReadElement(elementId) } }
    open func canReadElement(_ elementId: Int, attributeId: Int) -> Bool { all { $0.canReadElement(elementId, attributeId: attributeId) } }
    open func canReadQualifier(_ qualifierId: Int) -> Bool { all { $0.canReadQualifier(qualifierId) } }
    open func canUpdateAttribute(_ attributeId: Int) -> Bool { all { $0.canUpdateAttribute(attributeId) } }
    open func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        all { $0.canUpdateAttribute(qualifierId: qualifierId, attributeId: attributeId) }
    }
    open func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool { all { $0.canUpdateElement(elementId, attributeId: attributeId) } }
    open func canUpdateQualifier(_ qualifierId: Int) -> Bool { all { $0.canUpdateQualifier(qualifierId) } }
    open func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList {
        var l = DeleteStatusList()
        // Java `list.addAll(...)` copied only the statuses (an `alwaysDenied` sub-list is not
        // propagated) — kept as is.
        for a in accessors { l.addAll(a.elementsDeleteStatusList(elementIds)) }
        return l
    }
    open func canUpdateStream(path: String) -> Bool { all { $0.canUpdateStream(path: path) } }
    open func canCreateScript() -> Bool { all { $0.canCreateScript() } }
}
