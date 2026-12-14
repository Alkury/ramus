// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// In-memory FormulaEngine used by the tests (stands in for RamusCore until phase 2). It fires
// the recalculator synchronously on writes, like Java's engine listeners did.

import Foundation
import RamusCore
@testable import RamusEval

struct MElement: FormulaElement {
    var id: Int
    var name: String
    var qualifierId: Int
}

struct MAttribute: FormulaAttribute {
    var id: Int
    var name: String
    var typePluginName: String = "Core"
    var typeName: String
}

struct MQualifier: FormulaQualifier {
    var id: Int
    var name: String
    var attrs: [MAttribute]
    var formulaAttributes: [FormulaAttribute] { attrs }
}

class MockEngine: FormulaEngine {
    var qualifierList: [MQualifier] = []
    var systemQualifiers: [String: MQualifier] = [:]
    var elementList: [MElement] = []
    var attributeList: [MAttribute] = []
    var values: [MetaValue: Any] = [:]
    let index = FormulaDependencyIndex()
    var functions: [Int: [FunctionPersistent]] = [:]
    var userQualifiers: Set<Int> = []
    var tableQualifierIds: Set<Int> = []
    /// table row element id -> (parent element id)
    var tableParents: [Int: Int] = [:]
    var deps: [FunctionDependence] = []
    private var nextDepId: Int = 1000
    var properties: [String: Any] = [:]
    var tableIdAttribute: MAttribute?
    /// Log of writes (element id, attribute id, value) in order.
    var writes: [(Int, Int, Any?)] = []

    weak var recalculator: FormulaRecalculator?

    @discardableResult
    func addQualifier(_ id: Int, _ name: String, _ attrs: [MAttribute], user: Bool = true) -> MQualifier {
        let q = MQualifier(id: id, name: name, attrs: attrs)
        qualifierList.append(q)
        for a in attrs where !attributeList.contains(where: { $0.id == a.id }) { attributeList.append(a) }
        if user { userQualifiers.insert(id) }
        return q
    }

    @discardableResult
    func addElement(_ id: Int, _ name: String, _ qualifierId: Int) -> MElement {
        let e = MElement(id: id, name: name, qualifierId: qualifierId)
        elementList.append(e)
        return e
    }

    func value(_ e: Int, _ a: Int) -> Any? { values[MetaValue(elementId: e, attributeId: a)] }

    /// User edit: store and fire attribute-changed.
    func userSet(_ e: Int, _ a: Int, _ v: Any?) throws {
        try setAttributeValue(element: element(id: e)!, attribute: attribute(id: a)!, value: v)
    }

    // MARK: FormulaModel

    func attribute(id: Int) -> FormulaAttribute? { attributeList.first { $0.id == id } }
    func element(id: Int) -> FormulaElement? { elementList.first { $0.id == id } }
    func element(named name: String, qualifierId: Int) -> FormulaElement? {
        elementList.first { $0.name == name && $0.qualifierId == qualifierId }
    }
    func qualifier(id: Int) -> FormulaQualifier? {
        qualifierList.first { $0.id == id } ?? systemQualifiers.values.first { $0.id == id }
    }
    func qualifier(named name: String) -> FormulaQualifier? { qualifierList.first { $0.name == name } }
    func systemQualifier(named name: String) -> FormulaQualifier? { systemQualifiers[name] }
    func attributeValue(element: FormulaElement, attribute: FormulaAttribute) -> Any? {
        values[MetaValue(elementId: element.id, attributeId: attribute.id)]
    }
    func setAttributeValue(element: FormulaElement, attribute: FormulaAttribute, value: Any?) throws {
        values[MetaValue(elementId: element.id, attributeId: attribute.id)] = value
        writes.append((element.id, attribute.id, value))
        try recalculator?.attributeChanged(element: element, attribute: attribute)
    }
    func pluginProperty(plugin: String, key: String) -> Any? { properties[plugin + "." + key] }
    func toUserValue(attribute: FormulaAttribute, element: FormulaElement, value: Any?) -> Any? { value }

    // MARK: FormulaEngine

    func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        index.calculateInfo(elementId: elementId, attributeId: attributeId)
    }
    func setCalculateInfo(_ info: CalculateInfo) throws {
        try index.setCalculateInfo(info)
        if info.formula != nil { try recalculator?.formulaChanged(info) }
    }
    func dependences(elementId: Int, attributeId: Int, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        index.dependences(elementId: elementId, attributeId: attributeId, autoRecalculateOnly: autoRecalculateOnly)
    }
    func findCalculateInfos(containing text: String, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        index.findCalculateInfos(containing: text, autoRecalculateOnly: autoRecalculateOnly)
    }
    func qualifiers() -> [FormulaQualifier] { qualifierList }
    func elements(qualifierId: Int) -> [FormulaElement] { elementList.filter { $0.qualifierId == qualifierId } }
    func hasQualifierElement(qualifierId: Int) -> Bool { userQualifiers.contains(qualifierId) }
    func qualifierFunctions(qualifierId: Int) -> [FunctionPersistent] { functions[qualifierId] ?? [] }
    func setQualifierFunctions(qualifierId: Int, _ list: [FunctionPersistent]) throws {
        functions[qualifierId] = list
        try recalculator?.qualifierFunctionsChanged(qualifierId: qualifierId, newFunctions: list)
    }
    func isTableQualifier(_ qualifier: FormulaQualifier) -> Bool { tableQualifierIds.contains(qualifier.id) }
    func tableQualifier(forAttributeId attributeId: Int) -> FormulaQualifier? { systemQualifiers["TableQualifier_\(attributeId)"] }
    func tableElements(tableAttribute: FormulaAttribute, element: FormulaElement) -> [FormulaElement] {
        guard let tq = tableQualifier(forAttributeId: tableAttribute.id) else { return [] }
        return elementList.filter { $0.qualifierId == tq.id && tableParents[$0.id] == element.id }
    }
    func parentElement(ofTableElement element: FormulaElement) -> FormulaElement? {
        tableParents[element.id].flatMap { self.element(id: $0) }
    }
    func tableElementIdAttribute() -> FormulaAttribute? { tableIdAttribute }
    func functionDependences() -> [FunctionDependence] { deps }
    func addFunctionDependence(sourceElementId: Int, sourceAttributeId: Int, qualifierId: Int, attributeId: Int) {
        nextDepId += 1
        deps.append(FunctionDependence(recordId: nextDepId, sourceElementId: sourceElementId,
                                       sourceAttributeId: sourceAttributeId, qualifierId: qualifierId, attributeId: attributeId))
    }
    func deleteFunctionDependence(recordId: Int) { deps.removeAll { $0.recordId == recordId } }
}
