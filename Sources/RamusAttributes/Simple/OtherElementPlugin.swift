// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.OtherElementPlugin.

import Foundation
import RamusCore

/// Java `OtherElementPlugin` — "Core.OtherElement": element value `Int` (id of an element of
/// another qualifier); attribute property is an `OtherElementPropertyPersistent` (never nil when
/// read: an empty one is returned when unset).
open class OtherElementPlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if elementId < 0 {
                return OtherElementPlugin.toPropertyObject(persistents)
            }
            guard let p = persistents.first?.first as? OtherElementPersistent else { return nil }
            return p.otherElement
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if elementId < 0 {
                // Java added `(OtherElementPropertyPersistent) object` even when null.
                guard let p = object as? OtherElementPropertyPersistent else { return [[]] }
                return [[p]]
            }
            var list: [Persistent] = []
            if let id = JavaValue.long(object) {
                list.append(OtherElementPersistent(otherElement: id))
            }
            return [list]
        }

        override func findObjects(for object: Any?) -> [FindObject]? {
            guard let object = object else { return nil }
            return [FindObject(field: "other_element", object: object)]
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "OtherElement" }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { false }
    open override var name: String { "Core" }
    open override var attributePersistents: [Persistent.Type] { [OtherElementPersistent.self] }
    open override var attributePropertyPersistents: [Persistent.Type] { [OtherElementPropertyPersistent.self] }

    static func toPropertyObject(_ persistents: [[Persistent]]) -> OtherElementPropertyPersistent {
        (persistents.first?.first as? OtherElementPropertyPersistent) ?? OtherElementPropertyPersistent()
    }

    private static func id(_ unique: Unique?) -> Int { unique?.id ?? -1 }

    open override func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                                     sourceAttribute: Attribute, destinationAttribute: Attribute,
                                     sourceElement: Element?, destinationElement: Element?,
                                     paralleler: EngineParalleler?) {
        if sourceElement == nil {
            if let s = sourceEngine.attributeValue(element: nil, attribute: sourceAttribute) as? OtherElementPropertyPersistent {
                let p = OtherElementPropertyPersistent()
                p.qualifier = Self.id(paralleler?.qualifier(sourceQualifierId: s.qualifier))
                p.qualifierAttribute = Self.id(paralleler?.attribute(sourceAttributeId: s.qualifierAttribute))
                destinationEngine.setAttributeValue(element: nil, attribute: destinationAttribute, value: p)
            }
        } else if let l = JavaValue.long(sourceEngine.attributeValue(element: sourceElement, attribute: sourceAttribute)) {
            destinationEngine.setAttributeValue(element: destinationElement, attribute: destinationAttribute,
                                                value: Self.id(paralleler?.element(sourceElementId: l)))
        }
    }

    /// Java `getElementsDeleteStatus`: warns when elements are referenced by a non-system
    /// OtherElement attribute. Java ran SQL over `attribute_other_elements` (only when the engine
    /// was an `IEngineImpl`); this port runs the same query through the `IEngine` API, ordered by
    /// qualifier name, attribute name, element name.
    open override func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus? {
        let ids = Set(elementIds)
        let attributes = engine.attributes().filter {
            !$0.isSystem && $0.attributeType.pluginName == name && $0.attributeType.typeName == typeName
        }
        if attributes.isEmpty || ids.isEmpty { return nil }
        var rows: [DeleteStatusRows.Row] = []
        let attributeIds = attributes.map { $0.id }
        for q in engine.qualifiers() + engine.systemQualifiers() {
            let data = engine.binaryElements(qualifierId: q.id, attributeIds: attributeIds)
            for (element, perAttribute) in data {
                for (i, lists) in perAttribute.enumerated() where i < attributes.count {
                    for p in lists.first ?? [] {
                        guard let op = p as? OtherElementPersistent, ids.contains(op.otherElement) else { continue }
                        var qName = q.name
                        if qName.hasPrefix("TableQualifier_") { qName = "{AttributeType.Core.Table}" }
                        rows.append(.init(element: element.name, qualifier: qName, attribute: attributes[i].name,
                                          sortQualifier: q.name))
                    }
                }
            }
        }
        if rows.isEmpty { return nil }
        return DeleteStatusRows.status(DeleteStatusRows.sorted(rows))
    }

    open override func replaceElements(engine: Engine, oldElements: [Element], newElement: Element) {
        for qualifier in allNotSystemQualifiers(engine) {
            var attributes: [Attribute] = []
            for attribute in qualifier.attributes
                where attribute.attributeType.pluginName == name && attribute.attributeType.typeName == typeName {
                if let p = engine.attributeValue(element: nil, attribute: attribute) as? OtherElementPropertyPersistent,
                   p.qualifier == newElement.qualifierId {
                    attributes.append(attribute)
                }
            }
            let hash = engine.elements(qualifier: qualifier, attributes: attributes)
            for (key, objects) in hash {
                var aIndex = 0
                for object in objects {
                    // Java incremented aIndex only for non-null values (kept as is).
                    guard let l = JavaValue.long(object) else { continue }
                    for element in oldElements where element.id == l {
                        engine.setAttributeValue(element: key, attribute: attributes[aIndex], value: newElement.id)
                        break
                    }
                    aIndex += 1
                }
            }
        }
    }

    /// Java private `getAllNotSystemQualifiers`: user qualifiers plus the table qualifiers of
    /// every Core.Table attribute.
    private func allNotSystemQualifiers(_ engine: Engine) -> [Qualifier] {
        var res = engine.qualifiers()
        for a in engine.attributes() where a.attributeType.typeName == "Table" && a.attributeType.pluginName == "Core" {
            if let q = StandardAttributesPlugin.tableQualifier(engine, forAttribute: a) {
                res.append(q)
            }
        }
        return res
    }

    /// Java `toUserValue`: the value of the configured display attribute of the referenced element.
    open override func toUserValue(engine: Engine, attribute: Attribute, element: Element?, value: Any?) -> Any? {
        guard let pp = engine.attributeValue(element: nil, attribute: attribute) as? OtherElementPropertyPersistent else {
            return super.toUserValue(engine: engine, attribute: attribute, element: element, value: value)
        }
        guard let attr2 = engine.attribute(withId: pp.qualifierAttribute) else {
            return super.toUserValue(engine: engine, attribute: attribute, element: element, value: value)
        }
        guard let id = JavaValue.long(value), let element2 = engine.element(withId: id) else { return nil }
        return engine.attributeValue(element: element2, attribute: attr2)
    }
}

/// Builds the HTML delete warnings of OtherElement / ElementList (Java built them from SQL rows).
enum DeleteStatusRows {
    struct Row {
        var element: String
        var qualifier: String
        var attribute: String
        /// Java sorted by the raw `qualifier_name` column (before the Table rename).
        var sortQualifier: String
    }

    /// `ORDER BY qualifier_name, attribute_name, element_name` (Java string order).
    static func sorted(_ rows: [Row]) -> [Row] {
        rows.javaStableSorted { a, b in
            let q = JavaString.compare(a.sortQualifier, b.sortQualifier)
            if q != 0 { return q < 0 }
            let at = JavaString.compare(a.attribute, b.attribute)
            if at != 0 { return at < 0 }
            return JavaString.compare(a.element, b.element) < 0
        }
    }

    static func html(_ r: Row) -> String {
        "<tr><td>" + r.element + "</td><td> " + r.qualifier + "</td><td> " + r.attribute + "</td></tr>"
    }

    static func status(_ rows: [Row]) -> DeleteStatus {
        var sb = "<br>"
        sb += "<table>"
        sb += "<tr><td><b>{AttributeType.Core.OtherElement}</b></td><td><b>{OtherElement.Qualifier}</b></td><td><b>{OtherElement.Attribute}</b></td></tr>"
        for r in rows { sb += html(r) }
        sb += "</table>"
        // Java `new DeleteStatus()` keeps the default WARNING.
        return DeleteStatus(pluginName: "Core", delete: .warning, pluginAnswer: "{Warning.ElementsUsedAtOtherElements}" + sb)
    }
}
