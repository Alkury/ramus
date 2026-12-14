// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Test support: an in-memory engine on AbstractJournaledEngine (pattern of RamusCoreTests'
// DictEngine) with minimal Core.Text / Core.Double / Core.Long plugins, plus a fake of the
// StandardAttributesPlugin objects the charts module reads.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusCharts

// MARK: - Minimal simple attribute plugins

final class TTextPersistent: AbstractPersistent {
    var value: String?
    override class var schema: PersistentSchema {
        .define(TTextPersistent.self, javaClass: "test.charts.TextPersistent", table: "t_texts",
                fields: [.text("value", id: 2, \.value)])
    }
}

final class TDoublePersistent: AbstractPersistent {
    var value: Double = 0
    override class var schema: PersistentSchema {
        .define(TDoublePersistent.self, javaClass: "test.charts.DoublePersistent", table: "t_doubles",
                fields: [.double("value", id: 2, \.value)])
    }
}

final class TLongPersistent: AbstractPersistent {
    var value: Int = 0
    override class var schema: PersistentSchema {
        .define(TLongPersistent.self, javaClass: "test.charts.LongPersistent", table: "t_longs",
                fields: [.long("value", id: 2, \.value)])
    }
}

final class SimpleConverter<P: AbstractPersistent>: ChartSimpleAttributeConverter {
    let make: (Any) -> P?
    let read: (P) -> Any?
    init(make: @escaping (Any) -> P?, read: @escaping (P) -> Any?) { self.make = make; self.read = read }
    override func toPersistent(_ value: Any) -> Persistent? { make(value) }
    override func toObject(_ persistent: Persistent) -> Any? { read(persistent as! P) }
}

final class TTextPlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Text" }
    override var attributePersistents: [Persistent.Type] { [TTextPersistent.self] }
    override var attributeConverter: AttributeConverter {
        SimpleConverter<TTextPersistent>(make: { v in let p = TTextPersistent(); p.value = v as? String; return p },
                                         read: { $0.value })
    }
}

final class TDoublePlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Double" }
    override var attributePersistents: [Persistent.Type] { [TDoublePersistent.self] }
    override var attributeConverter: AttributeConverter {
        SimpleConverter<TDoublePersistent>(make: { v in let p = TDoublePersistent(); p.value = chartValueAsDouble(v) ?? 0; return p },
                                           read: { $0.value })
    }
}

final class TLongPlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Long" }
    override var attributePersistents: [Persistent.Type] { [TLongPersistent.self] }
    override var attributeConverter: AttributeConverter {
        SimpleConverter<TLongPersistent>(make: { v in let p = TLongPersistent(); p.value = chartValueAsInt(v) ?? 0; return p },
                                         read: { $0.value })
    }
}

/// Stands in for StandardAttributesPlugin: creates the "AttributeName" and
/// "TableElementIdAttribute" system attributes (the real HierarchicalPlugin is used).
final class FakeStandardPlugin: AbstractPlugin {
    override var name: String { "StandardAttributesPluginFake" }
    override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        if engine.systemAttribute(named: "AttributeName") == nil {
            let n = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
            n.name = "AttributeName"
            engine.updateAttribute(n)
            let t = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
            t.name = "TableElementIdAttribute"
            engine.updateAttribute(t)
        }
    }
}

final class TestCoreProvider: PluginProvider {
    func plugins() -> [Plugin] { [HierarchicalPlugin(), TTextPlugin(), TDoublePlugin(), TLongPlugin(), FakeStandardPlugin()] }
}

// MARK: - The engine

/// In-memory storage: qualifiers, attributes, elements, single-table values, streams.
final class MemoryEngine: AbstractJournaledEngine, Journaled {
    var qualifiersById: [Int: Qualifier] = [:]
    var attributesById: [Int: Attribute] = [:]
    var elementsById: [Int: Element] = [:]
    var values: [String: [Persistent]] = [:]
    var streams: [String: Data] = [:]
    var nextId = 1
    var transactions: [String] = []
    private var txDepth = 0

    private func key(_ e: Int, _ a: Int) -> String { "\(e)/\(a)" }
    private func newId() -> Int { defer { nextId += 1 }; return nextId }

    override var id: Int { 0 }
    override var activeBranch: Int { 0 }

    // Qualifiers
    override func createQualifier() -> Qualifier { createQualifier(id: -1) }
    override func createQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: id == -1 ? newId() : id); qualifiersById[q.id] = q; return q.createSaveCopy()
    }
    override func createSystemQualifier() -> Qualifier { createSystemQualifier(id: -1) }
    override func createSystemQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: id == -1 ? newId() : id); q.isSystem = true; qualifiersById[q.id] = q; return q.createSaveCopy()
    }
    override func qualifier(withId id: Int) -> Qualifier? { qualifiersById[id]?.createSaveCopy() }
    override func qualifiers() -> [Qualifier] { qualifiersById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() } }
    override func systemQualifiers() -> [Qualifier] { qualifiersById.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() } }
    override func systemQualifier(named name: String) -> Qualifier? { qualifiersById.values.first { $0.isSystem && $0.name == name }?.createSaveCopy() }
    override func qualifier(named name: String) -> Qualifier? { qualifiersById.values.first { !$0.isSystem && $0.name == name }?.createSaveCopy() }
    override func updateQualifier(_ qualifier: Qualifier) { qualifiersById[qualifier.id] = qualifier.createSaveCopy() }
    override func deleteQualifier(id: Int) { qualifiersById[id] = nil }

    // Attributes
    override func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    override func createAttribute(id: Int, type: AttributeType) -> Attribute {
        let a = Attribute(id: id == -1 ? newId() : id, attributeType: type); attributesById[a.id] = a; return a.copy()
    }
    override func createSystemAttribute(_ type: AttributeType) -> Attribute {
        let a = Attribute(id: newId(), attributeType: type, isSystem: true); attributesById[a.id] = a; return a.copy()
    }
    override func attribute(withId id: Int) -> Attribute? { attributesById[id]?.copy() }
    override func attributes() -> [Attribute] { attributesById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() } }
    override func systemAttributes() -> [Attribute] { attributesById.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() } }
    override func attribute(named name: String) -> Attribute? { attributesById.values.first { !$0.isSystem && $0.name == name }?.copy() }
    override func systemAttribute(named name: String) -> Attribute? { attributesById.values.first { $0.isSystem && $0.name == name }?.copy() }
    override func updateAttribute(_ attribute: Attribute) { attributesById[attribute.id] = attribute.copy() }

    // Elements
    override func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    override func createElement(qualifierId: Int, elementId: Int) -> Element {
        let e = Element(id: elementId == -1 ? newId() : elementId, qualifierId: qualifierId, name: "")
        elementsById[e.id] = e
        elementCreated(ElementEvent(engine: self, oldElement: nil, newElement: e.copy(), qualifierId: qualifierId))
        return e.copy()
    }
    override func element(withId id: Int) -> Element? { elementsById[id]?.copy() }
    override func elements(qualifierId: Int) -> [Element] {
        elementsById.values.filter { $0.qualifierId == qualifierId }.sorted { $0.id < $1.id }.map { $0.copy() }
    }
    override func qualifierId(forElement elementId: Int) -> Int { elementsById[elementId]?.qualifierId ?? -1 }
    override func deleteElement(id: Int) {
        guard let e = elementsById.removeValue(forKey: id) else { return }
        for k in values.keys where k.hasPrefix("\(id)/") { values[k] = nil }
        elementDeleted(ElementEvent(engine: self, oldElement: e.copy(), newElement: nil, qualifierId: e.qualifierId))
    }

    // Values
    override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        [values[key(elementId, attributeId)] ?? []]
    }
    override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        var res: [Element: [[[Persistent]]]] = [:]
        for e in elements(qualifierId: qualifierId) {
            res[e] = attributeIds.map { binaryAttribute(elementId: e.id, attributeId: $0) }
        }
        return res
    }
    override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        var list = values[key(elementId, attributeId)] ?? []
        list.removeAll { p in transaction.delete.contains { $0 === p } || transaction.oldUpdate.contains { $0 === p } }
        list += transaction.save + transaction.update
        values[key(elementId, attributeId)] = list
        if let e = elementsById[elementId], attributeId == elementsQualifierNameAttribute(e) {
            e.name = (list.first as? TTextPersistent)?.value ?? ""
        }
        return true
    }
    private func elementsQualifierNameAttribute(_ e: Element) -> Int? { qualifiersById[e.qualifierId]?.attributeForName }

    override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        elements(qualifierId: qualifierId).filter { e in
            let v = attributeValue(element: e, attribute: attribute)
            if let a = chartValueAsInt(v), let b = chartValueAsInt(value) { return a == b }
            if let a = v as? String, let b = value as? String { return a == b }
            return false
        }
    }

    // Streams
    override func streamNames() -> [String] { streams.keys.sorted() }
    override func stream(path: String) -> Data? { streams[path] }
    override func setStream(path: String, data: Data?) {
        streams[path] = data
        fireStreamUpdated(StreamEvent(engine: self, path: path, data: data, journaled: false))
    }
    override func setUndoableStream(path: String, data: Data?) { setStream(path: path, data: data) }
    override func deleteStream(path: String) -> Bool { streams.removeValue(forKey: path) != nil }

    // Journaled (records transaction boundaries only)
    func canUndo() -> Bool { false }
    func canRedo() -> Bool { false }
    func startUserTransaction() { txDepth += 1; transactions.append("start") }
    func commitUserTransaction() { txDepth -= 1; transactions.append("commit") }
    func rollbackUserTransaction() { txDepth -= 1; transactions.append("rollback") }
    func redoUserTransaction() {}
    func undoUserTransaction() {}
    func addJournalListener(_ listener: JournalListener) {}
    func removeJournalListener(_ listener: JournalListener) {}
    func journalListeners() -> [JournalListener] { [] }
    func isUserTransactionStarted() -> Bool { txDepth > 0 }
    func close() {}
    var isEnabled: Bool = true
    var branch: Int { 0 }
    func setNoUndoPoint() {}

    // MARK: Factory

    /// Builds an engine with the test core plugins + the chart plugins, initialized in order.
    static func make() -> MemoryEngine {
        let plugins = TestCoreProvider().plugins() + ChartPluginProvider().plugins()
        let factory = PluginFactory(plugins: plugins)
        let engine = MemoryEngine(pluginFactory: factory)
        for p in factory.plugins { p.initialize(engine: engine, accessRules: AllowAllAccessRules()) }
        return engine
    }

    /// Re-initializes a fresh set of plugins over the same storage (simulates reopening a file).
    func reopen() -> MemoryEngine {
        let plugins = TestCoreProvider().plugins() + ChartPluginProvider().plugins()
        let factory = PluginFactory(plugins: plugins)
        let engine = MemoryEngine(pluginFactory: factory)
        engine.qualifiersById = qualifiersById
        engine.attributesById = attributesById
        engine.elementsById = elementsById
        engine.values = values
        engine.streams = streams
        engine.nextId = nextId
        for p in factory.plugins { p.initialize(engine: engine, accessRules: AllowAllAccessRules()) }
        return engine
    }

    // MARK: Helpers for tests

    @discardableResult
    func userQualifier(_ name: String, attributes: [Attribute]) -> Qualifier {
        let q = createQualifier()
        q.name = name
        q.attributes = attributes
        q.attributeForName = attributes.first?.id ?? -1
        updateQualifier(q)
        return q
    }

    func userAttribute(_ name: String, _ type: String) -> Attribute {
        let a = createAttribute(AttributeType(pluginName: "Core", typeName: type))
        a.name = name
        updateAttribute(a)
        return a
    }

    func row(_ q: Qualifier, _ values: [Attribute: Any]) -> Element {
        let e = createElement(qualifierId: q.id)
        for (a, v) in values { setAttributeValue(element: e, attribute: a, value: v) }
        return element(withId: e.id)!
    }
}
