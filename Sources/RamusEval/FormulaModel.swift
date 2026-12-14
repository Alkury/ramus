// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Protocol seams standing in for com.ramussoft.common.{Engine, Element, Attribute, Qualifier}
// until RamusCore's engine API is wired in (phase 2). Only what the formula engine needs.

import Foundation

/// Stand-in for com.ramussoft.common.Element.
public protocol FormulaElement {
    var id: Int { get }
    var name: String { get }
    var qualifierId: Int { get }
}

/// Stand-in for com.ramussoft.common.Attribute (+ its AttributeType).
public protocol FormulaAttribute {
    var id: Int { get }
    var name: String { get }
    /// AttributeType.getPluginName(), e.g. "Core".
    var typePluginName: String { get }
    /// AttributeType.getTypeName(), e.g. "Text", "Long", "Double", "Boolean", "Date", "Table".
    var typeName: String { get }
}

extension FormulaAttribute {
    /// AttributeType.toString() = plugin + "." + type.
    public var attributeTypeString: String { typePluginName + "." + typeName }
}

/// Stand-in for com.ramussoft.common.Qualifier.
public protocol FormulaQualifier {
    var id: Int { get }
    var name: String { get }
    var formulaAttributes: [FormulaAttribute] { get }
}

/// Read/write access to the model used by com.ramussoft.eval.Util
/// (stand-in for the subset of com.ramussoft.common.Engine it calls).
public protocol FormulaModel: AnyObject {
    func attribute(id: Int) -> FormulaAttribute?
    func element(id: Int) -> FormulaElement?
    /// Engine.getElement(name, qualifierId)
    func element(named name: String, qualifierId: Int) -> FormulaElement?
    func qualifier(id: Int) -> FormulaQualifier?
    /// Engine.getQualifierByName(name)
    func qualifier(named name: String) -> FormulaQualifier?
    /// Engine.getSystemQualifier(name), e.g. "TableQualifier_<attributeId>".
    func systemQualifier(named name: String) -> FormulaQualifier?
    /// Engine.getAttribute(element, attribute)
    func attributeValue(element: FormulaElement, attribute: FormulaAttribute) -> Any?
    /// Engine.setAttribute(element, attribute, value). The engine is expected to fire its
    /// attribute-changed notification (and the wiring to call `FormulaRecalculator.attributeChanged`);
    /// errors thrown by listeners propagate to the caller, as RuntimeExceptions did in Java.
    func setAttributeValue(element: FormulaElement, attribute: FormulaAttribute, value: Any?) throws
    /// Engine.toUserValue(attribute, element, value): converts a stored value to the value seen
    /// by formulas (e.g. an "OtherElement" id to the element's displayed value).
    func toUserValue(attribute: FormulaAttribute, element: FormulaElement, value: Any?) -> Any?
    /// Engine.getPluginProperty(plugin, key) — used for ("Scripting", "Disable").
    func pluginProperty(plugin: String, key: String) -> Any?
}

extension FormulaModel {
    public func toUserValue(attribute: FormulaAttribute, element: FormulaElement, value: Any?) -> Any? { value }
    public func pluginProperty(plugin: String, key: String) -> Any? { nil }
}
