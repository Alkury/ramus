// Part of Ramus for macOS, GPL-3.0.
// Test doubles for RamusNet: an in-memory IEngine, an event-firing session engine built on
// AbstractJournaledEngine (stand-in for the PHASE-B JournaledEngine), test attribute plugins
// and a ServerModelStore over them.

import Foundation
import XCTest
@testable import RamusCore
@testable import RamusNet

// MARK: - Test plugins

final class NetTextPersistent: AbstractPersistent {
    var value: String?
    override class var schema: PersistentSchema {
        .define(NetTextPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.TextPersistent",
                table: "texts", fields: [.text("value", id: 2, \.value)])
    }
}

final class NetTextConverter: AbstractAttributeConverter {
    override func toObject(_ p: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        (p.first?.first as? NetTextPersistent)?.value
    }
    override func toPersistents(_ o: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let s = o as? String else { return [[]] }
        let t = NetTextPersistent()
        t.value = s
        return [[t]]
    }
}

final class NetTextPlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Text" }
    override var attributePersistents: [Persistent.Type] { [NetTextPersistent.self] }
    override var attributeConverter: AttributeConverter { NetTextConverter() }
}

/// A value type the generic coder can't encode (exercises codecs / converter fallback).
struct NetPoint: Equatable {
    var x: Double
    var y: Double
}

final class NetPointPersistent: AbstractPersistent {
    var x: Double = 0
    var y: Double = 0
    override class var schema: PersistentSchema {
        .define(NetPointPersistent.self, javaClass: "test.ramus.PointPersistent", table: "points",
                fields: [.double("x", id: 2, \.x), .double("y", id: 3, \.y)])
    }
}

final class NetPointConverter: AbstractAttributeConverter {
    override func toObject(_ p: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        (p.first?.first as? NetPointPersistent).map { NetPoint(x: $0.x, y: $0.y) }
    }
    override func toPersistents(_ o: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let pt = o as? NetPoint else { return [[]] }
        let p = NetPointPersistent()
        p.x = pt.x
        p.y = pt.y
        return [[p]]
    }
}

final class NetPointPlugin: AbstractAttributePlugin {
    override var name: String { "Test" }
    override var typeName: String { "Point" }
    override var attributePersistents: [Persistent.Type] { [NetPointPersistent.self] }
    override var attributeConverter: AttributeConverter { NetPointConverter() }
    override var groups: [String] { ["designers"] }
}

final class NetTestProvider: AttributePluginProvider {
    override func attributePlugins() -> [AttributePlugin] { [NetTextPlugin(), NetPointPlugin()] }
}

let textType = AttributeType(pluginName: "Core", typeName: "Text")
let pointType = AttributeType(pluginName: "Test", typeName: "Point")

// MARK: - In-memory storage

/// A complete (single-branch) in-memory `IEngine`.
final class MemoryStorage: IEngine {
    var qualifiersById: [Int: Qualifier] = [:]
    var attributesById: [Int: Attribute] = [:]
    var elementsById: [Int: Element] = [:]
    var data: [String: [[Persistent]]] = [:]
    var streams: [String: Data] = [:]
    var sequences: [String: Int] = [:]
    var formulas: [String: CalculateInfo] = [:]
    let pluginFactory: PluginFactory
    var nextId = 100

    init(pluginFactory: PluginFactory) { self.pluginFactory = pluginFactory }

    private func key(_ e: Int, _ a: Int) -> String { "\(e)/\(a)" }
    private func newId(_ id: Int) -> Int {
        if id != -1 { nextId = max(nextId, id + 1); return id }
        nextId += 1
        return nextId
    }

    func createQualifier() -> Qualifier { createQualifier(id: -1) }
    func createQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: newId(id), name: "", isSystem: false)
        qualifiersById[q.id] = q
        return q.createSaveCopy()
    }
    func createSystemQualifier() -> Qualifier { createSystemQualifier(id: -1) }
    func createSystemQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: newId(id), name: "", isSystem: true)
        qualifiersById[q.id] = q
        return q.createSaveCopy()
    }
    func qualifier(withId id: Int) -> Qualifier? { qualifiersById[id]?.createSaveCopy() }
    func qualifiers() -> [Qualifier] { qualifiersById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() } }
    func systemQualifiers() -> [Qualifier] { qualifiersById.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.createSaveCopy() } }
    func systemQualifier(named name: String) -> Qualifier? { systemQualifiers().first { $0.name == name } }
    func qualifier(named name: String) -> Qualifier? { qualifiers().first { $0.name == name } }
    func updateQualifier(_ qualifier: Qualifier) { qualifiersById[qualifier.id] = qualifier.createSaveCopy() }
    func deleteQualifier(id: Int) {
        qualifiersById[id] = nil
        for e in elementsById.values where e.qualifierId == id { deleteElement(id: e.id) }
    }

    func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    func createAttribute(id: Int, type: AttributeType) -> Attribute {
        let a = Attribute(id: newId(id), name: "", attributeType: type)
        attributesById[a.id] = a
        return a.copy()
    }
    func createSystemAttribute(_ type: AttributeType) -> Attribute {
        let a = Attribute(id: newId(-1), name: "", attributeType: type, isSystem: true)
        attributesById[a.id] = a
        return a.copy()
    }
    func attribute(withId id: Int) -> Attribute? { attributesById[id]?.copy() }
    func attributes() -> [Attribute] { attributesById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() } }
    func systemAttributes() -> [Attribute] { attributesById.values.filter { $0.isSystem }.sorted { $0.id < $1.id }.map { $0.copy() } }
    func attribute(named name: String) -> Attribute? { attributes().first { $0.name == name } }
    func systemAttribute(named name: String) -> Attribute? { systemAttributes().first { $0.name == name } }
    func updateAttribute(_ attribute: Attribute) { attributesById[attribute.id] = attribute.copy() }
    func deleteAttribute(id: Int) { attributesById[id] = nil }
    func attributeTypes() -> [AttributeType] { pluginFactory.attributeTypes() }
    func systemAttributeTypes() -> [AttributeType] { pluginFactory.systemAttributeTypes() }

    private func named(_ e: Element) -> Element {
        let c = e.copy()
        if let q = qualifiersById[e.qualifierId], q.attributeForName >= 0,
           let t = data[key(e.id, q.attributeForName)]?.first?.first as? NetTextPersistent {
            c.name = t.value ?? ""
        }
        return c
    }

    func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    func createElement(qualifierId: Int, elementId: Int) -> Element {
        let e = Element(id: newId(elementId), qualifierId: qualifierId, name: "")
        elementsById[e.id] = e
        return e.copy()
    }
    func element(withId id: Int) -> Element? { elementsById[id].map(named) }
    func element(named name: String, qualifierId: Int) -> Element? { elements(qualifierId: qualifierId).first { $0.name == name } }
    func elements(qualifierId: Int) -> [Element] {
        elementsById.values.filter { $0.qualifierId == qualifierId }.sorted { $0.id < $1.id }.map(named)
    }
    func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] { elements(qualifierId: qualifierId) }
    func elementCount(qualifierId: Int) -> Int { elementsById.values.filter { $0.qualifierId == qualifierId }.count }
    func qualifierId(forElement elementId: Int) -> Int { elementsById[elementId]?.qualifierId ?? -1 }
    func deleteElement(id: Int) {
        elementsById[id] = nil
        for k in data.keys where k.hasPrefix("\(id)/") { data[k] = nil }
    }
    func setElementQualifier(elementId: Int, qualifierId: Int) { elementsById[elementId]?.qualifierId = qualifierId }

    func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        var out: [Element: [[[Persistent]]]] = [:]
        for e in elements(qualifierId: qualifierId) {
            out[e] = attributeIds.map { binaryAttribute(elementId: e.id, attributeId: $0) }
        }
        return out
    }
    func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        (data[key(elementId, attributeId)] ?? [[]]).map { $0.map { $0.copy() } }
    }
    func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    @discardableResult
    func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        var list = data[key(elementId, attributeId)]?.first ?? []
        let removed = transaction.delete + transaction.oldUpdate
        list.removeAll { p in removed.contains { $0.hasSamePrimaryKey(as: p) } }
        list += transaction.save.map { $0.copy() } + transaction.update.map { $0.copy() }
        data[key(elementId, attributeId)] = [list]
        return true
    }
    func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { [] }
    func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] { [] }
    func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction { Transaction() }
    func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] { [:] }
    var id: Int { 0 }
    func streamNames() -> [String] { streams.keys.sorted() }
    @discardableResult
    func deleteStream(path: String) -> Bool { streams.removeValue(forKey: path) != nil }
    func stream(path: String) -> Data? { streams[path] }
    func setStream(path: String, data: Data?) { streams[path] = data }
    func nextValue(sequence: String) -> Int {
        let v = (sequences[sequence] ?? 0) + 1
        sequences[sequence] = v
        return v
    }
    func setCalculateInfo(_ info: CalculateInfo) { formulas[key(info.elementId, info.attributeId)] = info }
    func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? { formulas[key(elementId, attributeId)] }
    func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] { [] }
    func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] { Array(formulas.values) }
    @discardableResult
    func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int { 0 }
    func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {}
    func deleteBranch(_ branchId: Int) {}
    var activeBranch: Int { 0 }
    func setActiveBranch(_ branchId: Int) {}
    func rootBranch() -> Branch { Branch() }
    func updateBranch(_ branch: Branch) {}
}

/// Session engine: value layer of AbstractJournaledEngine + storage forwarding + events and a
/// minimal journal (user transaction markers only). Stands in for the PHASE-B JournaledEngine.
final class EventingSessionEngine: AbstractJournaledEngine, Journaled {
    let storage: IEngine
    private var listeners: [JournalListener] = []
    private var inTransaction = false
    private var index = 0

    init(pluginFactory: PluginFactory, storage: IEngine) {
        self.storage = storage
        super.init(pluginFactory: pluginFactory)
    }

    override var delegate: IEngine? { storage }

    override func setAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        storage.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }

    override func createQualifier() -> Qualifier { createQualifier(id: -1) }
    override func createQualifier(id: Int) -> Qualifier {
        let q = storage.createQualifier(id: id)
        if q.id >= 0 { fireQualifierCreated(QualifierEvent(engine: self, oldQualifier: nil, newQualifier: q)) }
        return q
    }
    override func createSystemQualifier() -> Qualifier { createSystemQualifier(id: -1) }
    override func createSystemQualifier(id: Int) -> Qualifier {
        let q = storage.createSystemQualifier(id: id)
        fireQualifierCreated(QualifierEvent(engine: self, oldQualifier: nil, newQualifier: q))
        return q
    }
    override func qualifier(withId id: Int) -> Qualifier? { storage.qualifier(withId: id) }
    override func qualifiers() -> [Qualifier] { storage.qualifiers() }
    override func systemQualifiers() -> [Qualifier] { storage.systemQualifiers() }
    override func systemQualifier(named name: String) -> Qualifier? { storage.systemQualifier(named: name) }
    override func qualifier(named name: String) -> Qualifier? { storage.qualifier(named: name) }
    override func updateQualifier(_ qualifier: Qualifier) {
        let old = storage.qualifier(withId: qualifier.id)
        storage.updateQualifier(qualifier)
        fireQualifierUpdated(QualifierEvent(engine: self, oldQualifier: old, newQualifier: qualifier))
    }
    override func deleteQualifier(id: Int) {
        let old = storage.qualifier(withId: id)
        storage.deleteQualifier(id: id)
        fireQualifierDeleted(QualifierEvent(engine: self, oldQualifier: old, newQualifier: nil))
    }
    override func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    override func createAttribute(id: Int, type: AttributeType) -> Attribute {
        let a = storage.createAttribute(id: id, type: type)
        fireAttributeCreated(AttributeEvent(engine: self, element: nil, attribute: a, oldValue: nil, newValue: a))
        return a
    }
    override func createSystemAttribute(_ type: AttributeType) -> Attribute { storage.createSystemAttribute(type) }
    override func attribute(withId id: Int) -> Attribute? { storage.attribute(withId: id) }
    override func attributes() -> [Attribute] { storage.attributes() }
    override func systemAttributes() -> [Attribute] { storage.systemAttributes() }
    override func attribute(named name: String) -> Attribute? { storage.attribute(named: name) }
    override func systemAttribute(named name: String) -> Attribute? { storage.systemAttribute(named: name) }
    override func updateAttribute(_ attribute: Attribute) {
        let old = storage.attribute(withId: attribute.id)
        storage.updateAttribute(attribute)
        fireAttributeUpdated(AttributeEvent(engine: self, element: nil, attribute: attribute, oldValue: old, newValue: attribute))
    }
    override func deleteAttribute(id: Int) {
        let old = storage.attribute(withId: id)
        storage.deleteAttribute(id: id)
        fireAttributeDeleted(AttributeEvent(engine: self, element: nil, attribute: old, oldValue: old, newValue: nil))
    }
    override func attributeTypes() -> [AttributeType] { storage.attributeTypes() }
    override func systemAttributeTypes() -> [AttributeType] { storage.systemAttributeTypes() }
    override func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    override func createElement(qualifierId: Int, elementId: Int) -> Element {
        let e = storage.createElement(qualifierId: qualifierId, elementId: elementId)
        if e.id >= 0 { elementCreated(ElementEvent(engine: self, oldElement: nil, newElement: e, qualifierId: qualifierId)) }
        return e
    }
    override func element(withId id: Int) -> Element? { storage.element(withId: id) }
    override func element(named name: String, qualifierId: Int) -> Element? { storage.element(named: name, qualifierId: qualifierId) }
    override func elements(qualifierId: Int) -> [Element] { storage.elements(qualifierId: qualifierId) }
    override func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        storage.elements(qualifierId: qualifierId, attribute: attribute, findObjects: findObjects)
    }
    override func elementCount(qualifierId: Int) -> Int { storage.elementCount(qualifierId: qualifierId) }
    override func qualifierId(forElement elementId: Int) -> Int { storage.qualifierId(forElement: elementId) }
    override func deleteElement(id: Int) {
        guard let e = storage.element(withId: id) else { return }
        let ev = ElementEvent(engine: self, oldElement: e, newElement: nil, qualifierId: e.qualifierId)
        beforeElementDeleted(ev)
        storage.deleteElement(id: id)
        if storage.element(withId: id) == nil { elementDeleted(ev) }
    }
    override func setElementQualifier(elementId: Int, qualifierId: Int) { storage.setElementQualifier(elementId: elementId, qualifierId: qualifierId) }
    override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        storage.binaryElements(qualifierId: qualifierId, attributeIds: attributeIds)
    }
    override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        storage.binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        storage.binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branchId)
    }
    override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        storage.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }
    override func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { storage.attributeWhatWillBeDeleted(elementId: elementId) }
    override func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        storage.attributesWhatWillBeDeleted(elementId: elementId, attributes: attributes)
    }
    override func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction { storage.attributePropertyWhatWillBeDeleted(attributeId: attributeId) }
    override func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        storage.attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: attributeId)
    }
    override var id: Int { storage.id }
    override func streamNames() -> [String] { storage.streamNames() }
    override func deleteStream(path: String) -> Bool {
        let r = storage.deleteStream(path: path)
        if r { fireStreamDeleted(StreamEvent(engine: self, path: path, data: nil, journaled: false)) }
        return r
    }
    override func stream(path: String) -> Data? { storage.stream(path: path) }
    override func setStream(path: String, data: Data?) {
        storage.setStream(path: path, data: data)
        fireStreamUpdated(StreamEvent(engine: self, path: path, data: data, journaled: false))
    }
    override func setUndoableStream(path: String, data: Data?) { setStream(path: path, data: data) }
    override func nextValue(sequence: String) -> Int { storage.nextValue(sequence: sequence) }
    override func setCalculateInfo(_ info: CalculateInfo) {
        let old = storage.calculateInfo(elementId: info.elementId, attributeId: info.attributeId)
        storage.setCalculateInfo(info)
        formulaChanged(FormulaEvent(engine: self, journaled: false, oldFormula: old, newFormula: info))
    }
    override func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? { storage.calculateInfo(elementId: elementId, attributeId: attributeId) }
    override func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        storage.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculate)
    }
    override func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        storage.findCalculateInfos(like: pattern, autoRecalculate: autoRecalculate)
    }
    override func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int { 0 }
    override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {}
    override func deleteBranch(_ branchId: Int) {}
    override var activeBranch: Int { 0 }
    override func setActiveBranch(_ branchId: Int) {}
    override func rootBranch() -> Branch { Branch() }
    override func updateBranch(_ branch: Branch) {}
    override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        elements(qualifierId: qualifierId).filter { wireValuesEqual(attributeValue(element: $0, attribute: attribute), value) }
    }
    override func replaceElements(_ oldElements: [Element], with newElement: Element) {}

    // Journaled (markers only)
    func canUndo() -> Bool { false }
    func canRedo() -> Bool { false }
    func startUserTransaction() {
        inTransaction = true
        index += 1
        let ev = JournalEvent(journal: self, command: StartUserTransactionCommand(engine: nil), index: index)
        for l in listeners { l.beforeStore(ev); l.afterStore(ev) }
    }
    func commitUserTransaction() {
        inTransaction = false
        index += 1
        let ev = JournalEvent(journal: self, command: EndUserTransactionCommand(engine: nil), index: index)
        for l in listeners { l.beforeStore(ev); l.afterStore(ev) }
    }
    func rollbackUserTransaction() { inTransaction = false }
    func redoUserTransaction() {}
    func undoUserTransaction() {}
    func addJournalListener(_ listener: JournalListener) { listeners.append(listener) }
    func removeJournalListener(_ listener: JournalListener) { listeners = ListenerList.removing(listeners, listener) }
    func journalListeners() -> [JournalListener] { listeners }
    func isUserTransactionStarted() -> Bool { inTransaction }
    func close() {}
    var isEnabled: Bool { get { true } set {} }
    func setNoUndoPoint() {}
    var branch: Int { 0 }
}

/// In-memory `ServerModelStore`.
final class MemoryModelStore: ServerModelStore {
    let providers: [PluginProvider]
    let pluginFactory: PluginFactory
    let memory: MemoryStorage
    var storage: IEngine { memory }
    var saveCount = 0
    var closed = false

    init(providers: [PluginProvider] = [NetTestProvider()]) {
        self.providers = providers
        pluginFactory = PluginFactory(providers: providers)
        memory = MemoryStorage(pluginFactory: pluginFactory)
    }

    func baseAccessRules() -> AccessRules {
        PlugableEngineAccessor(engine: memory, delegate: IntegrityAccessor(engine: memory), pluginFactory: pluginFactory)
    }

    func makeSessionEngine(storage: IEngine, accessRules: AccessRules, sessionDirectory: URL) throws -> SessionEngine {
        let f = PluginFactory(providers: providers)
        let e = EventingSessionEngine(pluginFactory: f, storage: storage)
        for p in f.plugins { p.initialize(engine: e, accessRules: accessRules) }
        return SessionEngine(engine: e, journal: e, pluginFactory: f, isUserTransactionStarted: { e.isUserTransactionStarted() },
                             close: { f.clear() })
    }

    func save() throws { saveCount += 1 }
    func exportModel() throws -> Data { Data("RSF:\(memory.qualifiersById.count)".utf8) }
    func close() throws { closed = true }
}

// MARK: - Fixture

/// A running server on 127.0.0.1:<ephemeral> with an in-memory model and fast hashing.
final class ServerFixture {
    let store: MemoryModelStore
    let server: RamusServer
    let base: URL
    static let adminPassword = "admin-secret"

    init(configure: (inout RamusServerConfiguration) -> Void = { _ in }) throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("ramusnet-tests-\(UUID().uuidString)")
        var cfg = RamusServerConfiguration()
        cfg.host = "127.0.0.1"
        cfg.port = 0
        cfg.baseDirectory = base
        cfg.initialAdminPassword = ServerFixture.adminPassword
        cfg.passwordIterations = 1_000
        cfg.autosaveInterval = nil
        configure(&cfg)
        store = MemoryModelStore()
        server = try RamusServer(configuration: cfg, store: store)
        try server.start()
    }

    var port: UInt16 { server.port! }

    func options() -> RamusClient.Options {
        var o = RamusClient.Options(host: "127.0.0.1", port: port)
        o.eventDelivery = .manual
        o.autoReconnect = false
        o.callTimeout = 10
        return o
    }

    func connect(_ login: String = "admin", _ password: String = ServerFixture.adminPassword) throws -> RamusClient {
        try RamusClient.connect(options(), login: login, password: password,
                                pluginFactory: PluginFactory(providers: [NetTestProvider()]))
    }

    func shutdown() {
        server.stop()
        try? FileManager.default.removeItem(at: base)
    }
}

/// Builds a small model directly in storage: qualifier "Processes" with a name attribute.
@discardableResult
func seedModel(_ store: MemoryModelStore) -> (q: Qualifier, name: Attribute, point: Attribute) {
    let s = store.memory
    let name = s.createAttribute(textType)
    name.name = "Name"
    s.updateAttribute(name)
    let point = s.createAttribute(pointType)
    point.name = "Location"
    s.updateAttribute(point)
    let q = s.createQualifier()
    q.name = "Processes"
    q.attributes = [name, point]
    q.attributeForName = name.id
    s.updateQualifier(q)
    return (q, name, point)
}
