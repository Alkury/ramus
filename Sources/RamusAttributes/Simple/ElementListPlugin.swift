// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.ElementListPlugin.

import Foundation
import RamusCore

/// Java `ElementListPlugin` — "Core.ElementList" (system type, not light): a many-to-many link
/// between the elements of two qualifiers.
///
/// * element value: `[ElementListPersistent]`, sorted (element1Id, element2Id);
/// * attribute property (`element == nil`): `ElementListPropertyPersistent` (an empty one when unset).
open class ElementListPlugin: AbstractAttributePlugin {
    private var elementListener: ElementAdapter?

    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        if !StandardAttributesPlugin.isDisableAutoupdate(engine) {
            let listener = ElementAdapter(beforeElementDeleted: { [weak self] event in
                guard let self = self, !event.isJournaled, let e = event.engine else { return }
                guard let q = e.qualifier(withId: event.qualifierId) else { return }
                self.cleanAttribute(q.attributes, event, e)
                self.cleanAttribute(q.systemAttributes, event, e)
            })
            elementListener = listener
            engine.addElementListener(listener, qualifier: nil)
        }
    }

    private func cleanAttribute(_ attributes: [Attribute], _ event: ElementEvent, _ engine: Engine) {
        for a in attributes where isMyType(a) {
            engine.setAttributeValue(element: event.oldElement, attribute: a, value: [ElementListPersistent]())
        }
    }

    private func isMyType(_ a: Attribute) -> Bool {
        a.attributeType.typeName == typeName && a.attributeType.pluginName == name
    }

    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if elementId < 0 {
                return ElementListPlugin.toPropertyObject(persistents)
            }
            let list = (persistents.first ?? []).compactMap { $0 as? ElementListPersistent }
            return list.javaStableSorted { $0 < $1 }
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if elementId < 0 {
                guard let p = object as? ElementListPropertyPersistent else { return [[]] }
                return [[p]]
            }
            return [check(object, elementId: elementId, attributeId: attributeId, engine: engine)]
        }

        private func check(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [Persistent] {
            var list = ((object as? [Persistent]) ?? []).compactMap { $0 as? ElementListPersistent }
            let p = ElementListPlugin.toPropertyObject(engine.binaryAttribute(elementId: -1, attributeId: attributeId))
            if p.qualifier1 == -1 || p.qualifier2 == -1 {
                // Java threw RuntimeException("Left or right qualifier not seted."), aborting the
                // write. Returning the stored rows makes the change a no-op, which is the closest
                // Swift equivalent (no unwinding through the engine).
                javaWarning("Left or right qualifier not seted.")
                return engine.binaryAttribute(elementId: elementId, attributeId: attributeId).first ?? []
            }
            let mq = engine.qualifierId(forElement: elementId)
            if mq == p.qualifier1 {
                for i in stride(from: list.count - 1, through: 0, by: -1) {
                    let e = list[i]
                    if e.element1Id != elementId || engine.qualifierId(forElement: e.element2Id) != p.qualifier2 {
                        javaWarning("Element id not correct.")
                        list.remove(at: i)
                    }
                }
            } else if mq == p.qualifier2 {
                for i in stride(from: list.count - 1, through: 0, by: -1) {
                    let e = list[i]
                    if e.element2Id != elementId || engine.qualifierId(forElement: e.element1Id) != p.qualifier1 {
                        javaWarning("Element id not correct.")
                        list.remove(at: i)
                    }
                }
            } else {
                javaWarning("Element not correct.")
                return []
            }
            return list
        }
    }

    /// Java `fillAttributeQuery`: element values are selected by `element1_id` or `element2_id`
    /// depending on which side's qualifier the element belongs to.
    open override func fillAttributeQuery(row: PersistentRow, attributeId: Int, elementId: Int,
                                          params: inout [Any], paramFields: inout [String], engine: IEngine) {
        super.fillAttributeQuery(row: row, attributeId: attributeId, elementId: elementId,
                                 params: &params, paramFields: &paramFields, engine: engine)
        if elementId >= 0 {
            let p = ElementListPlugin.toPropertyObject(engine.binaryAttribute(elementId: -1, attributeId: attributeId))
            let qualifierId = engine.qualifierId(forElement: elementId)
            if qualifierId == p.qualifier1 {
                params.append(elementId)
                paramFields.append("element1_id")
            } else if qualifierId == p.qualifier2 {
                params.append(elementId)
                paramFields.append("element2_id")
            } else {
                params.append(-1)
                paramFields.append("element1_id")
            }
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "ElementList" }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { true }
    open override var name: String { "Core" }
    open override var isLight: Bool { false }
    open override var attributePersistents: [Persistent.Type] { [ElementListPersistent.self] }
    open override var attributePropertyPersistents: [Persistent.Type] { [ElementListPropertyPersistent.self] }

    static func toPropertyObject(_ persistents: [[Persistent]]) -> ElementListPropertyPersistent {
        (persistents.first?.first as? ElementListPropertyPersistent) ?? ElementListPropertyPersistent()
    }

    /// Java `getQualifierDeleteStatus`: a qualifier linked by an ElementList can't be deleted.
    open override func qualifierDeleteStatus(qualifierId: Int, engine: IEngine) -> DeleteStatus? {
        for a in engine.attributes() where isMyType(a) {
            let lists = engine.binaryAttribute(elementId: -1, attributeId: a.id)
            if let p = lists.first?.first as? ElementListPropertyPersistent,
               qualifierId == p.qualifier1 || qualifierId == p.qualifier2 {
                return DeleteStatus(pluginName: name, delete: .canNot, pluginAnswer: "[ElementList.Using]")
            }
        }
        return super.qualifierDeleteStatus(qualifierId: qualifierId, engine: engine)
    }

    private static func id(_ unique: Unique?) -> Int { unique?.id ?? -1 }

    open override func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                                     sourceAttribute: Attribute, destinationAttribute: Attribute,
                                     sourceElement: Element?, destinationElement: Element?,
                                     paralleler: EngineParalleler?) {
        if sourceElement == nil {
            let p = (sourceEngine.attributeValue(element: nil, attribute: sourceAttribute) as? ElementListPropertyPersistent)
                ?? ElementListPropertyPersistent()
            let d = ElementListPropertyPersistent()
            d.qualifier1 = Self.id(paralleler?.qualifier(sourceQualifierId: p.qualifier1))
            d.qualifier2 = Self.id(paralleler?.qualifier(sourceQualifierId: p.qualifier2))
            destinationEngine.setAttributeValue(element: nil, attribute: destinationAttribute, value: d)
        } else {
            let list = (sourceEngine.attributeValue(element: sourceElement, attribute: sourceAttribute)
                        as? [ElementListPersistent]) ?? []
            var dest: [ElementListPersistent] = []
            for s in list {
                let d = ElementListPersistent()
                d.element1Id = Self.id(paralleler?.element(sourceElementId: s.element1Id))
                d.element2Id = Self.id(paralleler?.element(sourceElementId: s.element2Id))
                if !dest.contains(d) { dest.append(d) }
            }
            destinationEngine.setAttributeValue(element: destinationElement, attribute: destinationAttribute, value: dest)
        }
    }

    /// Java `getElementsDeleteStatus`: warns when elements are linked through a non-system
    /// ElementList attribute. Java ran two SQL queries on `attribute_element_lists` (links where
    /// the element is on the right side, then on the left side), each ordered by qualifier,
    /// attribute and element name of the *other* end; this port reads the same rows via `IEngine`.
    open override func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus? {
        let ids = Set(elementIds)
        var rightSide: [DeleteStatusRows.Row] = [] // Java query 1: element2_id IN ids -> element1 shown
        var leftSide: [DeleteStatusRows.Row] = []  // Java query 2: element1_id IN ids -> element2 shown
        var qualifierNames: [Int: String] = [:]
        func qualifierName(_ id: Int) -> String {
            if let n = qualifierNames[id] { return n }
            let n = engine.qualifier(withId: id)?.name ?? ""
            qualifierNames[id] = n
            return n
        }
        for a in engine.attributes() where !a.isSystem && isMyType(a) {
            var seen = Set<[Int]>()
            for id in elementIds {
                for p in engine.binaryAttribute(elementId: id, attributeId: a.id).first ?? [] {
                    guard let lp = p as? ElementListPersistent else { continue }
                    if !seen.insert([lp.element1Id, lp.element2Id]).inserted { continue }
                    if ids.contains(lp.element2Id), let other = engine.element(withId: lp.element1Id) {
                        let q = qualifierName(other.qualifierId)
                        rightSide.append(.init(element: other.name, qualifier: q, attribute: a.name, sortQualifier: q))
                    }
                    if ids.contains(lp.element1Id), let other = engine.element(withId: lp.element2Id) {
                        let q = qualifierName(other.qualifierId)
                        leftSide.append(.init(element: other.name, qualifier: q, attribute: a.name, sortQualifier: q))
                    }
                }
            }
        }
        let rows = DeleteStatusRows.sorted(rightSide) + DeleteStatusRows.sorted(leftSide)
        if rows.isEmpty { return nil }
        return DeleteStatusRows.status(rows)
    }

    open override func replaceElements(engine: Engine, oldElements: [Element], newElement: Element) {
        for qualifier in allNotSystemQualifiers(engine) where qualifier.id != newElement.qualifierId {
            var attributes1: [Attribute] = []
            var attributes2: [Attribute] = []
            for attribute in qualifier.attributes
                where attribute.attributeType.pluginName == name && attribute.attributeType.typeName == typeName {
                let p = (engine.attributeValue(element: nil, attribute: attribute) as? ElementListPropertyPersistent)
                    ?? ElementListPropertyPersistent()
                if p.qualifier1 == newElement.qualifierId { attributes1.append(attribute) }
                if p.qualifier2 == newElement.qualifierId { attributes2.append(attribute) }
            }
            let attributes = attributes1 + attributes2
            let elements = engine.elements(qualifierId: qualifier.id)
            var i = 0
            for attribute in attributes {
                for element in elements {
                    var value = (engine.attributeValue(element: element, attribute: attribute) as? [ElementListPersistent]) ?? []
                    var add = false
                    for p in value {
                        if i < attributes1.count {
                            if Self.isPresent(p.element1Id, oldElements) { add = true; break }
                        } else {
                            if Self.isPresent(p.element2Id, oldElements) { add = true; break }
                        }
                    }
                    if add {
                        var toAdd = true
                        // Java broke out of this loop after the first row (kept as is).
                        if let p = value.first {
                            if i < attributes1.count {
                                if p.element1Id == newElement.id { toAdd = false }
                            } else {
                                if p.element2Id == newElement.id { toAdd = false }
                            }
                        }
                        if toAdd {
                            let p = ElementListPersistent()
                            if i < attributes1.count {
                                p.element1Id = newElement.id
                                p.element2Id = element.id
                            } else {
                                p.element1Id = element.id
                                p.element2Id = newElement.id
                            }
                            if !value.contains(p) {
                                value.append(p)
                                engine.setAttributeValue(element: element, attribute: attribute, value: value)
                            }
                        }
                    }
                }
                i += 1
            }
        }
    }

    /// Java private `getAllNotSystemQualifiers`. Java's test compared the plugin name with both
    /// "Table" and "Core" (always false), so only user qualifiers are returned — kept as is.
    private func allNotSystemQualifiers(_ engine: Engine) -> [Qualifier] {
        engine.qualifiers()
    }

    private static func isPresent(_ elementId: Int, _ elements: [Element]) -> Bool {
        elements.contains { $0.id == elementId }
    }

    /// Java `getElements(Engine, Attribute, Element)`: ids of the elements linked to `element`.
    public static func elements(_ engine: Engine, attribute: Attribute, element: Element) -> [Int] {
        let list = (engine.attributeValue(element: element, attribute: attribute) as? [ElementListPersistent]) ?? []
        return list.map { $0.element1Id == element.id ? $0.element2Id : $0.element1Id }
    }
}
