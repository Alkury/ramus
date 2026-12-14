// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Binds the formula engine's protocol seams (FormulaModel / FormulaEngine) to the real RamusCore
// engine and the StandardAttributesPlugin helpers of RamusAttributes.

import Foundation
import RamusCore
import RamusAttributes

extension Element: FormulaElement {}

extension Attribute: FormulaAttribute {
    public var typePluginName: String { attributeType.pluginName }
    public var typeName: String { attributeType.typeName }
}

extension Qualifier: FormulaQualifier {
    public var formulaAttributes: [FormulaAttribute] { attributes }
}

/// `FormulaEngine` over a RamusCore `Engine` (the `Engine`/`StandardAttributesPlugin`/`EvalPlugin`
/// calls Java's EvalPlugin and Util made).
public final class CoreFormulaEngine: FormulaEngine {
    public unowned let engine: Engine
    /// EvalPlugin's system objects (FunctionAttribute and the function-dependence qualifier).
    let objects: EvalSystemObjects

    init(engine: Engine, objects: EvalSystemObjects) {
        self.engine = engine
        self.objects = objects
    }

    // MARK: conversions back to core types

    private func coreElement(_ e: FormulaElement) -> Element? {
        if let e = e as? Element { return e }
        return engine.element(withId: e.id)
    }

    private func coreAttribute(_ a: FormulaAttribute) -> Attribute? {
        if let a = a as? Attribute { return a }
        return engine.attribute(withId: a.id)
    }

    // MARK: FormulaModel

    public func attribute(id: Int) -> FormulaAttribute? { engine.attribute(withId: id) }
    public func element(id: Int) -> FormulaElement? { engine.element(withId: id) }
    public func element(named name: String, qualifierId: Int) -> FormulaElement? {
        engine.element(named: name, qualifierId: qualifierId)
    }
    public func qualifier(id: Int) -> FormulaQualifier? { engine.qualifier(withId: id) }
    public func qualifier(named name: String) -> FormulaQualifier? { engine.qualifier(named: name) }
    public func systemQualifier(named name: String) -> FormulaQualifier? { engine.systemQualifier(named: name) }

    public func attributeValue(element: FormulaElement, attribute: FormulaAttribute) -> Any? {
        guard let e = coreElement(element), let a = coreAttribute(attribute) else { return nil }
        return engine.attributeValue(element: e, attribute: a)
    }

    public func setAttributeValue(element: FormulaElement, attribute: FormulaAttribute, value: Any?) throws {
        guard let e = coreElement(element), let a = coreAttribute(attribute) else { throw EvalError(.nullPointer, nil) }
        // A nested EObject (EvalPlugin.calculate feeding results forward) is never stored.
        var v = value
        if let o = v as? EObject { v = o.anyValue }
        engine.setAttributeValue(element: e, attribute: a, value: v)
    }

    public func toUserValue(attribute: FormulaAttribute, element: FormulaElement, value: Any?) -> Any? {
        guard let a = coreAttribute(attribute) else { return value }
        // Values carried forward by `calculate` are EObjects; Java passed them to the attribute
        // plugin unchanged (Core plugins return them as is).
        if value is EObject { return value }
        return engine.toUserValue(attribute: a, element: coreElement(element), value: value)
    }

    public func pluginProperty(plugin: String, key: String) -> Any? {
        engine.pluginProperty(pluginName: plugin, key: key)
    }

    // MARK: formulas

    public func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        engine.calculateInfo(elementId: elementId, attributeId: attributeId)
    }

    public func setCalculateInfo(_ info: CalculateInfo) throws { engine.setCalculateInfo(info) }

    public func dependences(elementId: Int, attributeId: Int, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        engine.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculateOnly)
    }

    public func findCalculateInfos(containing text: String, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        engine.findCalculateInfos(like: "%" + text + "%", autoRecalculate: autoRecalculateOnly)
    }

    // MARK: model

    public func qualifiers() -> [FormulaQualifier] { engine.qualifiers() }
    public func elements(qualifierId: Int) -> [FormulaElement] { engine.elements(qualifierId: qualifierId) }

    // MARK: StandardAttributesPlugin

    public func hasQualifierElement(qualifierId: Int) -> Bool {
        StandardAttributesPlugin.element(engine, qualifierId: qualifierId) != nil
    }

    public func qualifierFunctions(qualifierId: Int) -> [FunctionPersistent] {
        guard let e = StandardAttributesPlugin.element(engine, qualifierId: qualifierId) else { return [] }
        return EvalPlugin.functionAttributeValue(engine, element: e, attribute: objects.function)
    }

    public func setQualifierFunctions(qualifierId: Int, _ functions: [FunctionPersistent]) throws {
        guard let e = StandardAttributesPlugin.element(engine, qualifierId: qualifierId) else { return }
        engine.setAttributeValue(element: e, attribute: objects.function, value: functions)
    }

    public func isTableQualifier(_ qualifier: FormulaQualifier) -> Bool {
        guard let q = (qualifier as? Qualifier) ?? engine.qualifier(withId: qualifier.id)
                ?? engine.systemQualifiers().first(where: { $0.id == qualifier.id }) else { return false }
        return StandardAttributesPlugin.isTableQualifier(q)
    }

    public func tableQualifier(forAttributeId attributeId: Int) -> FormulaQualifier? {
        StandardAttributesPlugin.tableQualifier(engine, forAttributeId: attributeId)
    }

    public func tableElements(tableAttribute: FormulaAttribute, element: FormulaElement) -> [FormulaElement] {
        guard let a = coreAttribute(tableAttribute), let e = coreElement(element) else { return [] }
        return StandardAttributesPlugin.tableElements(engine, attribute: a, element: e)
    }

    public func parentElement(ofTableElement element: FormulaElement) -> FormulaElement? {
        guard let e = coreElement(element) else { return nil }
        return StandardAttributesPlugin.element(engine, forTableElement: e)
    }

    public func tableElementIdAttribute() -> FormulaAttribute? {
        StandardAttributesPlugin.tableElementIdAttribute(engine)
    }

    // MARK: QUALIFIER_EVAL_FUNCTION_DEPENDENCES

    public func functionDependences() -> [FunctionDependence] {
        let o = objects
        let attrs = [o.functionDependence, o.functionDependenceSourceAttribute, o.functionDependenceQualifier,
                     o.functionDependenceAttribute]
        let rows = engine.elements(qualifier: o.functionDependences, attributes: attrs)
        return rows.keys.sorted { $0.id < $1.id }.map { e in
            let v = rows[e] ?? []
            func n(_ i: Int) -> Int { i < v.count ? (JavaValue.long(v[i]) ?? -1) : -1 }
            return FunctionDependence(recordId: e.id, sourceElementId: n(0), sourceAttributeId: n(1),
                                      qualifierId: n(2), attributeId: n(3))
        }
    }

    public func addFunctionDependence(sourceElementId: Int, sourceAttributeId: Int, qualifierId: Int, attributeId: Int) {
        let o = objects
        let element = engine.createElement(qualifierId: o.functionDependences.id)
        engine.setAttributeValue(element: element, attribute: o.functionDependence, value: sourceElementId)
        engine.setAttributeValue(element: element, attribute: o.functionDependenceSourceAttribute, value: sourceAttributeId)
        engine.setAttributeValue(element: element, attribute: o.functionDependenceAttribute, value: attributeId)
        engine.setAttributeValue(element: element, attribute: o.functionDependenceQualifier, value: qualifierId)
    }

    public func deleteFunctionDependence(recordId: Int) {
        engine.deleteElement(id: recordId)
    }
}
