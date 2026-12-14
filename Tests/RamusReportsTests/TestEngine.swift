// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Test support: an in-memory Engine (on AbstractEngine) storing typed values directly, plus
// a builder for small models with hierarchy, matrix projections and reports.

import XCTest
import RamusCore
@testable import RamusReports

/// Stand-in of `HierarchicalPersistent` (same Java field names).
final class THierarchical: AbstractPersistent {
    var previousElementId: Int = -1
    var parentElementId: Int = -1
    override class var schema: PersistentSchema {
        .define(THierarchical.self, javaClass: "test.reports.HierarchicalPersistent", table: "t_h", type: .oneToMany,
                fields: [.long("previousElementId", id: 2, \.previousElementId),
                         .long("parentElementId", id: 3, \.parentElementId)])
    }
}

/// Stand-in of `ElementListPersistent`.
final class TElementList: AbstractPersistent {
    var element1Id: Int = 0
    var element2Id: Int = 0
    override class var schema: PersistentSchema {
        .define(TElementList.self, javaClass: "test.reports.ElementListPersistent", table: "t_el", type: .oneToMany,
                fields: [.long("element1Id", id: 2, \.element1Id), .long("element2Id", id: 3, \.element2Id)])
    }
}

/// Stand-in of `ElementListPropertyPersistent`.
final class TElementListProperty: AbstractPersistent {
    var qualifier1: Int = 0
    var qualifier2: Int = 0
    override class var schema: PersistentSchema {
        .define(TElementListProperty.self, javaClass: "test.reports.ElementListPropertyPersistent", table: "t_elp",
                type: .oneToMany, fields: [.long("qualifier1", id: 2, \.qualifier1), .long("qualifier2", id: 3, \.qualifier2)])
    }
}

final class ReportTestEngine: AbstractEngine, Journaled {
    var qualifiersById: [Int: Qualifier] = [:]
    var attributesById: [Int: Attribute] = [:]
    var elementsById: [Int: Element] = [:]
    var values: [String: Any] = [:]
    var streamsByPath: [String: Data] = [:]
    var nextId = 1
    private func key(_ e: Int?, _ a: Int) -> String { "\(e ?? -1)/\(a)" }
    private func newId() -> Int { defer { nextId += 1 }; return nextId }

    override var id: Int { 0 }
    override var activeBranch: Int { 0 }

    override func createQualifier() -> Qualifier { createQualifier(id: -1) }
    override func createQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: id == -1 ? newId() : id); qualifiersById[q.id] = q; return q
    }
    override func createSystemQualifier() -> Qualifier { createSystemQualifier(id: -1) }
    override func createSystemQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: id == -1 ? newId() : id); q.isSystem = true; qualifiersById[q.id] = q; return q
    }
    override func qualifier(withId id: Int) -> Qualifier? { qualifiersById[id] }
    override func qualifiers() -> [Qualifier] { qualifiersById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id } }
    override func systemQualifiers() -> [Qualifier] { qualifiersById.values.filter { $0.isSystem }.sorted { $0.id < $1.id } }
    override func systemQualifier(named name: String) -> Qualifier? { qualifiersById.values.first { $0.isSystem && $0.name == name } }
    override func qualifier(named name: String) -> Qualifier? { qualifiersById.values.first { !$0.isSystem && $0.name == name } }
    override func updateQualifier(_ qualifier: Qualifier) { qualifiersById[qualifier.id] = qualifier }

    override func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    override func createAttribute(id: Int, type: AttributeType) -> Attribute {
        let a = Attribute(id: id == -1 ? newId() : id, attributeType: type); attributesById[a.id] = a; return a
    }
    override func createSystemAttribute(_ type: AttributeType) -> Attribute {
        let a = Attribute(id: newId(), attributeType: type, isSystem: true); attributesById[a.id] = a; return a
    }
    override func attribute(withId id: Int) -> Attribute? { attributesById[id] }
    override func attributes() -> [Attribute] { attributesById.values.filter { !$0.isSystem }.sorted { $0.id < $1.id } }
    override func systemAttributes() -> [Attribute] { attributesById.values.filter { $0.isSystem }.sorted { $0.id < $1.id } }
    override func attribute(named name: String) -> Attribute? { attributesById.values.first { !$0.isSystem && $0.name == name } }
    override func systemAttribute(named name: String) -> Attribute? { attributesById.values.first { $0.isSystem && $0.name == name } }
    override func updateAttribute(_ attribute: Attribute) { attributesById[attribute.id] = attribute }

    override func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    override func createElement(qualifierId: Int, elementId: Int) -> Element {
        let e = Element(id: elementId == -1 ? newId() : elementId, qualifierId: qualifierId, name: ""); elementsById[e.id] = e; return e
    }
    override func element(withId id: Int) -> Element? { elementsById[id] }
    override func element(named name: String, qualifierId: Int) -> Element? {
        elementsById.values.first { $0.qualifierId == qualifierId && $0.name == name }
    }
    override func elements(qualifierId: Int) -> [Element] {
        elementsById.values.filter { $0.qualifierId == qualifierId }.sorted { $0.id < $1.id }
    }
    override func qualifierId(forElement elementId: Int) -> Int { elementsById[elementId]?.qualifierId ?? -1 }

    override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        var r: [Element: [Any?]] = [:]
        for e in elements(qualifierId: qualifier.id) { r[e] = attributes.map { attributeValue(element: e, attribute: $0) } }
        return r
    }
    override func attributeValue(element: Element?, attribute: Attribute) -> Any? { values[key(element?.id, attribute.id)] }
    override func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        values[key(element?.id, attribute.id)] = value
        if let element, let e = elementsById[element.id], qualifiersById[e.qualifierId]?.attributeForName == attribute.id {
            e.name = (value as? String) ?? ""
        }
    }

    override func streamNames() -> [String] { streamsByPath.keys.sorted() }
    override func stream(path: String) -> Data? { streamsByPath[path] }
    override func setStream(path: String, data: Data?) { streamsByPath[path] = data }
    override func setUndoableStream(path: String, data: Data?) { streamsByPath[path] = data }
    override func deleteStream(path: String) -> Bool { streamsByPath.removeValue(forKey: path) != nil }

    // Journaled (no-op)
    func canUndo() -> Bool { false }
    func canRedo() -> Bool { false }
    var transactions = 0
    func startUserTransaction() { transactions += 1 }
    func commitUserTransaction() {}
    func rollbackUserTransaction() {}
    func redoUserTransaction() {}
    func undoUserTransaction() {}
    func addJournalListener(_ listener: JournalListener) {}
    func removeJournalListener(_ listener: JournalListener) {}
    func journalListeners() -> [JournalListener] { [] }
    func isUserTransactionStarted() -> Bool { false }
    func close() {}
    var isEnabled: Bool = true
    func setNoUndoPoint() {}
    var branch: Int { 0 }
}

/// Small model builder.
final class ModelBuilder {
    let engine = ReportTestEngine()
    let hierarchy: Attribute
    let name: Attribute

    init() {
        hierarchy = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Hierarchical"))
        hierarchy.name = "HierarchicalAttribute"
        engine.setPluginProperty(pluginName: "Core", key: "HierarchicalAttribute", value: hierarchy)
        name = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        name.name = "Название"
        let plugin = ReportPlugin()
        plugin.initialize(engine: engine, accessRules: AllowAllAccessRules())
    }

    @discardableResult
    func qualifier(_ qname: String, extra: [Attribute] = []) -> Qualifier {
        let q = engine.createQualifier()
        q.name = qname
        q.attributes = [name] + extra
        q.attributeForName = name.id
        q.systemAttributes = [hierarchy]
        return q
    }

    func attribute(_ aname: String, _ type: String) -> Attribute {
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: type))
        a.name = aname
        return a
    }

    private var lastChild: [Int: Int] = [:]

    /// Adds an element as the last child of `parent` (nil = top level).
    @discardableResult
    func element(_ q: Qualifier, _ ename: String, parent: Element? = nil) -> Element {
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: name, value: ename)
        let h = THierarchical()
        let pkey = parent?.id ?? -(q.id + 1000)
        h.parentElementId = parent?.id ?? -1
        h.previousElementId = lastChild[pkey] ?? -1
        lastChild[pkey] = e.id
        engine.setAttributeValue(element: e, attribute: hierarchy, value: h)
        return e
    }

    /// A matrix projection (Core.ElementList) between two qualifiers.
    func projection(_ pname: String, _ q1: Qualifier, _ q2: Qualifier, _ pairs: [(Element, Element)]) {
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "ElementList"))
        a.name = pname
        let p = TElementListProperty(); p.qualifier1 = q1.id; p.qualifier2 = q2.id
        engine.setAttributeValue(element: nil, attribute: a, value: p)
        var byElement: [Int: [TElementList]] = [:]
        for (e1, e2) in pairs {
            let l = TElementList(); l.element1Id = e1.id; l.element2Id = e2.id
            byElement[e1.id, default: []].append(l)
            byElement[e2.id, default: []].append(l)
        }
        for (id, list) in byElement { engine.setAttributeValue(element: engine.element(withId: id), attribute: a, value: list) }
    }

    @discardableResult
    func report(_ rname: String, _ type: ReportType, _ source: String) throws -> Element {
        let e = try ReportStore.createReport(engine, name: rname, type: type) { prev in
            let h = THierarchical(); h.previousElementId = prev; return h
        }
        try ReportStore.setSource(engine, e, Data(source.utf8))
        return e
    }
}
