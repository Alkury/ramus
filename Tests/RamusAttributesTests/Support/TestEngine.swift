// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
//
// An in-memory engine for unit tests: storage like Java IEngineImpl (rows selected through
// `AttributePlugin.fillAttributeQuery`, fresh copies on every read) and the event behaviour of
// Java JournaledEngine (created/updated/deleted events with old/new copies). It also conforms to
// `Journaled` with simple transaction bookkeeping (no undo).

import Foundation
import XCTest
import RamusCore
@testable import RamusAttributes

final class TestEngine: AbstractJournaledEngine, Journaled {
    private var qualifierStore: [Int: Qualifier] = [:]
    private var attributeStore: [Int: Attribute] = [:]
    private var elementStore: [Int: Int] = [:] // element id -> qualifier id
    private var tables: [ObjectIdentifier: [Persistent]] = [:]
    private var streamStore: [String: Data] = [:]
    private var sequenceStore: [String: Int] = [:]
    private var calculateInfos: [CalculateInfo] = []
    private var nextQualifierId = 1
    private var nextAttributeId = 1
    private var nextElementId = 1

    // Journaled bookkeeping
    var transactionDepth = 0
    var commits = 0

    override init(pluginFactory: PluginFactory) {
        super.init(pluginFactory: pluginFactory)
    }

    // MARK: Qualifiers

    private func storeQualifier(_ q: Qualifier) { qualifierStore[q.id] = q.createSaveCopy() }

    private func newQualifier(_ id: Int, system: Bool) -> Qualifier {
        let qid = id >= 0 ? id : nextQualifierId
        nextQualifierId = max(nextQualifierId, qid + 1)
        let q = Qualifier(id: qid, name: "", isSystem: system)
        storeQualifier(q)
        let res = q.createSaveCopy()
        fireQualifierCreated(QualifierEvent(engine: self, oldQualifier: nil, newQualifier: res))
        return res
    }

    override func createQualifier() -> Qualifier { newQualifier(-1, system: false) }
    override func createQualifier(id: Int) -> Qualifier { newQualifier(id, system: false) }
    override func createSystemQualifier() -> Qualifier { newQualifier(-1, system: true) }
    override func createSystemQualifier(id: Int) -> Qualifier { newQualifier(id, system: true) }
    override func qualifier(withId id: Int) -> Qualifier? { qualifierStore[id]?.createSaveCopy() }
    override func qualifiers() -> [Qualifier] {
        qualifierStore.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() }
    }
    override func systemQualifiers() -> [Qualifier] {
        qualifierStore.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() }
    }
    override func systemQualifier(named name: String) -> Qualifier? { systemQualifiers().first { $0.name == name } }
    override func qualifier(named name: String) -> Qualifier? { qualifiers().first { $0.name == name } }

    override func updateQualifier(_ qualifier: Qualifier) {
        let old = qualifierStore[qualifier.id]?.createSaveCopy()
        fireBeforeQualifierUpdated(QualifierEvent(engine: self, oldQualifier: old, newQualifier: qualifier))
        storeQualifier(qualifier)
        fireQualifierUpdated(QualifierEvent(engine: self, oldQualifier: old, newQualifier: qualifier))
    }

    override func deleteQualifier(id: Int) {
        guard let q = qualifierStore[id] else { return }
        qualifierStore[id] = nil
        fireQualifierDeleted(QualifierEvent(engine: self, oldQualifier: q.createSaveCopy(), newQualifier: nil))
    }

    // MARK: Attributes

    private func newAttribute(_ id: Int, _ type: AttributeType, system: Bool) -> Attribute {
        let aid = id >= 0 ? id : nextAttributeId
        nextAttributeId = max(nextAttributeId, aid + 1)
        // Like IEngineImpl.findType: the type's flags (isLight, ...) come from the plugin.
        let resolved = pluginFactory.attributePlugin(for: type)?.attributeType ?? type
        let a = Attribute(id: aid, name: "", attributeType: resolved, isSystem: system)
        attributeStore[aid] = a.copy()
        fireAttributeCreated(AttributeEvent(engine: self, element: nil, attribute: a, oldValue: nil, newValue: a))
        return a
    }

    override func createAttribute(_ type: AttributeType) -> Attribute { newAttribute(-1, type, system: false) }
    override func createAttribute(id: Int, type: AttributeType) -> Attribute { newAttribute(id, type, system: false) }
    override func createSystemAttribute(_ type: AttributeType) -> Attribute { newAttribute(-1, type, system: true) }
    override func attribute(withId id: Int) -> Attribute? { attributeStore[id]?.copy() }
    override func attributes() -> [Attribute] {
        attributeStore.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() }
    }
    override func systemAttributes() -> [Attribute] {
        attributeStore.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() }
    }
    override func attribute(named name: String) -> Attribute? { attributes().first { $0.name == name } }
    override func systemAttribute(named name: String) -> Attribute? { systemAttributes().first { $0.name == name } }

    override func updateAttribute(_ attribute: Attribute) {
        let old = attributeStore[attribute.id]?.copy()
        attributeStore[attribute.id] = attribute.copy()
        fireAttributeUpdated(AttributeEvent(engine: self, element: nil, attribute: attribute, oldValue: old, newValue: attribute))
    }

    override func deleteAttribute(id: Int) {
        guard let a = attributeStore[id]?.copy() else { return }
        let event = AttributeEvent(engine: self, element: nil, attribute: a, oldValue: a, newValue: nil)
        fireBeforeAttributeDeleted(event)
        attributeStore[id] = nil
        for (k, q) in qualifierStore {
            q.attributes.removeAll { $0.id == id }
            q.systemAttributes.removeAll { $0.id == id }
            qualifierStore[k] = q
        }
        fireAttributeDeleted(event)
    }

    override func attributeTypes() -> [AttributeType] { pluginFactory.attributeTypes() }
    override func systemAttributeTypes() -> [AttributeType] { pluginFactory.systemAttributeTypes() }

    // MARK: Elements

    private func makeElement(_ id: Int, _ qualifierId: Int) -> Element {
        Element(id: id, qualifierId: qualifierId, name: elementName(id, qualifierId))
    }

    private func elementName(_ id: Int, _ qualifierId: Int) -> String {
        guard let q = qualifierStore[qualifierId], let a = attributeStore[q.attributeForName],
              a.attributeType.typeName == "Text" else { return "" }
        return (binaryAttribute(elementId: id, attributeId: a.id).first?.first as? TextPersistent)?.value ?? ""
    }

    override func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    override func createElement(qualifierId: Int, elementId: Int) -> Element {
        let id = elementId >= 0 ? elementId : nextElementId
        nextElementId = max(nextElementId, id + 1)
        elementStore[id] = qualifierId
        let e = makeElement(id, qualifierId)
        elementCreated(ElementEvent(engine: self, oldElement: nil, newElement: e, qualifierId: qualifierId))
        return e
    }

    override func element(withId id: Int) -> Element? {
        guard let q = elementStore[id] else { return nil }
        return makeElement(id, q)
    }

    override func element(named name: String, qualifierId: Int) -> Element? {
        elements(qualifierId: qualifierId).first { $0.name == name }
    }

    override func elements(qualifierId: Int) -> [Element] {
        elementStore.filter { $0.value == qualifierId }.keys.sorted().map { makeElement($0, qualifierId) }
    }

    override func elementCount(qualifierId: Int) -> Int { elementStore.values.filter { $0 == qualifierId }.count }
    override func qualifierId(forElement elementId: Int) -> Int { elementStore[elementId] ?? -1 }

    override func deleteElement(id: Int) {
        guard let e = element(withId: id) else { return }
        let event = ElementEvent(engine: self, oldElement: e, newElement: nil, qualifierId: e.qualifierId)
        beforeElementDeleted(event)
        elementStore[id] = nil
        for (k, rows) in tables {
            tables[k] = rows.filter { p in
                !p.schema.allFields.contains { $0.isAutoset && $0.type == .element && $0.get(p) == .int(id) }
            }
        }
        elementDeleted(event)
    }

    override func setElementQualifier(elementId: Int, qualifierId: Int) {
        elementStore[elementId] = qualifierId
    }

    // MARK: Raw data

    private func plugin(_ attributeId: Int) -> AttributePlugin? {
        guard let a = attributeStore[attributeId] else { return nil }
        return pluginFactory.attributePlugin(for: a.attributeType)
    }

    private static func persistentValue(_ v: Any) -> PersistentValue {
        switch v {
        case let i as Int: return .int(i)
        case let d as Double: return .double(d)
        case let s as String: return .text(s)
        case let d as Date: return .date(d)
        default: return .text("\(v)")
        }
    }

    override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        guard let plugin = plugin(attributeId) else { return [] }
        let classes = elementId >= 0 ? plugin.attributePersistents : plugin.attributePropertyPersistents
        return classes.map { cls in
            let row = PersistentRow(schema: cls.schema, pluginName: plugin.name, typeName: plugin.typeName,
                                    tablePrefix: "ramus_attribute_")
            var params: [Any] = []
            var fields: [String] = []
            plugin.fillAttributeQuery(row: row, attributeId: attributeId, elementId: elementId,
                                      params: &params, paramFields: &fields, engine: self)
            return (tables[ObjectIdentifier(cls)] ?? []).filter { p in
                for (i, f) in fields.enumerated() {
                    guard let d = cls.schema.field(databaseName: f) else { return false }
                    if d.get(p) != TestEngine.persistentValue(params[i]) { return false }
                }
                return true
            }.map { $0.copy() }
        }
    }

    override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        binaryAttribute(elementId: elementId, attributeId: attributeId)
    }

    override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        var res: [Element: [[[Persistent]]]] = [:]
        for e in elements(qualifierId: qualifierId) {
            res[e] = attributeIds.map { binaryAttribute(elementId: e.id, attributeId: $0) }
        }
        return res
    }

    @discardableResult
    override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        func remove(_ p: Persistent) {
            let k = ObjectIdentifier(type(of: p))
            if let i = tables[k]?.firstIndex(where: { $0.hasSamePrimaryKey(as: p) }) { tables[k]!.remove(at: i) }
        }
        for p in transaction.delete { remove(p) }
        for (i, p) in transaction.update.enumerated() {
            remove(i < transaction.oldUpdate.count ? transaction.oldUpdate[i] : p)
            tables[ObjectIdentifier(type(of: p)), default: []].append(p.copy())
        }
        for p in transaction.save {
            remove(p)
            tables[ObjectIdentifier(type(of: p)), default: []].append(p.copy())
        }
        return true
    }

    override func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { [] }
    override func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] { [] }
    override func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction { Transaction() }
    override func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] { [:] }

    override func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        elements(qualifierId: qualifierId).filter { e in
            let data = binaryAttribute(elementId: e.id, attributeId: attribute.id).first ?? []
            return data.contains { p in
                findObjects.allSatisfy { fo in
                    guard let f = fo.field, let o = fo.object, let d = p.schema.field(databaseName: f) else { return false }
                    return d.get(p) == TestEngine.persistentValue(o)
                }
            }
        }
    }

    override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        let converter = pluginFactory.attributeConverter(for: attribute.attributeType)
        if let finds = converter.findObjects(for: value) {
            return elements(qualifierId: qualifierId, attribute: attribute, findObjects: finds)
        }
        return elements(qualifierId: qualifierId).filter {
            String(describing: attributeValue(element: $0, attribute: attribute)) == String(describing: value)
        }
    }

    override func replaceElements(_ oldElements: [Element], with newElement: Element) {
        for p in pluginFactory.plugins { p.replaceElements(engine: self, oldElements: oldElements, newElement: newElement) }
    }

    // MARK: Misc

    override var id: Int { 0 }
    override func streamNames() -> [String] { streamStore.keys.sorted() }
    override func deleteStream(path: String) -> Bool {
        let existed = streamStore.removeValue(forKey: path) != nil
        fireStreamDeleted(StreamEvent(engine: self, path: path, data: nil, journaled: false))
        return existed
    }
    override func stream(path: String) -> Data? { streamStore[path] }
    override func setStream(path: String, data: Data?) {
        streamStore[path] = data
        fireStreamUpdated(StreamEvent(engine: self, path: path, data: data, journaled: false))
    }
    override func setUndoableStream(path: String, data: Data?) { setStream(path: path, data: data) }
    override func nextValue(sequence: String) -> Int {
        let v = (sequenceStore[sequence] ?? 0) + 1
        sequenceStore[sequence] = v
        return v
    }
    override func setCalculateInfo(_ info: CalculateInfo) {
        calculateInfos.removeAll { $0.elementId == info.elementId && $0.attributeId == info.attributeId }
        if info.formula != nil { calculateInfos.append(info) }
    }
    override func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        calculateInfos.first { $0.elementId == elementId && $0.attributeId == attributeId }
    }
    override func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] { [] }
    override func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] { [] }
    override func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int { 0 }
    override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {}
    override func deleteBranch(_ branchId: Int) {}
    override var activeBranch: Int { 0 }
    override func setActiveBranch(_ branchId: Int) {}
    override func rootBranch() -> Branch { Branch() }
    override func updateBranch(_ branch: Branch) {}

    // MARK: Journaled

    func canUndo() -> Bool { false }
    func canRedo() -> Bool { false }
    func startUserTransaction() { transactionDepth += 1 }
    func commitUserTransaction() { transactionDepth -= 1; commits += 1 }
    func rollbackUserTransaction() { transactionDepth -= 1 }
    func redoUserTransaction() {}
    func undoUserTransaction() {}
    func addJournalListener(_ listener: JournalListener) {}
    func removeJournalListener(_ listener: JournalListener) {}
    func journalListeners() -> [JournalListener] { [] }
    func isUserTransactionStarted() -> Bool { transactionDepth > 0 }
    func close() {}
    var isEnabled: Bool = true
    func setNoUndoPoint() {}
    var branch: Int { 0 }

    /// Raw rows of a persistent class (for assertions).
    func rows<T: Persistent>(_ type: T.Type) -> [T] {
        (tables[ObjectIdentifier(type)] ?? []).compactMap { $0 as? T }
    }
}

/// Builds a `TestEngine` with the real `SimpleAttributePluginSuit` plugins initialized on it
/// (what Java `JournaledEngine.initPlugins` + `MemoryDatabase` do).
func makeTestEngine(extraPlugins: [Plugin] = []) -> (TestEngine, PluginFactory) {
    let factory = PluginFactory(plugins: SimpleAttributePluginSuit().plugins() + extraPlugins)
    let engine = TestEngine(pluginFactory: factory)
    for p in factory.plugins { p.initialize(engine: engine, accessRules: AllowAllAccessRules()) }
    engine.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: factory)
    return (engine, factory)
}

/// Creates a user qualifier with one Core.Text name attribute.
func makeQualifier(_ engine: Engine, name: String, nameAttribute: Attribute) -> Qualifier {
    let q = engine.createQualifier()
    q.name = name
    q.attributes.append(nameAttribute)
    q.attributeForName = nameAttribute.id
    engine.updateQualifier(q)
    return engine.qualifier(withId: q.id)!
}
