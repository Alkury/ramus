// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{VariantPlugin,
// TablePlugin,TableCache}.

import Foundation
import RamusCore

/// Java `VariantPlugin` — "Core.Variant": a value chosen from a list.
///
/// * element value: `String` (the chosen variant's text; unknown ids give a warning text);
/// * attribute property: `[VariantPropertyPersistent]` sorted by position. Setting a text that is
///   not in the list appends a new variant.
open class VariantPlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if elementId < 0 {
                return (persistents.first ?? []).compactMap { $0 as? VariantPropertyPersistent }
                    .javaStableSorted { $0 < $1 }
            }
            let list = persistents.first ?? []
            if list.count != 1 { return nil }
            guard let vp = list[0] as? VariantPersistent else { return nil }
            let ps = engine.binaryAttribute(elementId: -1, attributeId: attributeId).first ?? []
            for p in ps {
                if let pp = p as? VariantPropertyPersistent, pp.variantId == vp.variantId {
                    return pp.value
                }
            }
            return "WARNING: Unknown variant with variant id: \(vp.variantId)"
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if elementId < 0 {
                let list = ((object as? [Persistent]) ?? []).compactMap { $0 as? VariantPropertyPersistent }
                for (i, p) in list.enumerated() { p.position = i }
                return [list]
            }
            guard let object = object else { return [[]] }
            let text = (object as? String) ?? String(describing: object)
            var ps = engine.binaryAttribute(elementId: -1, attributeId: attributeId).first ?? []
            let vp = VariantPersistent()
            var maxId = -1
            for p in ps {
                guard let pp = p as? VariantPropertyPersistent else { continue }
                if pp.value == text {
                    vp.variantId = pp.variantId
                    return [[vp]]
                }
                if maxId < pp.variantId { maxId = pp.variantId }
            }
            let pp = VariantPropertyPersistent()
            pp.value = text
            pp.variantId = maxId + 1
            pp.attribute = attributeId
            pp.position = ps.count
            vp.variantId = pp.variantId
            if let e = engine as? Engine, let attribute = e.attribute(withId: attributeId) {
                ps.append(pp)
                e.setAttributeValue(element: nil, attribute: attribute, value: ps)
            } else {
                let transaction = Transaction()
                transaction.save.append(pp)
                engine.setBinaryAttribute(elementId: -1, attributeId: attributeId, transaction: transaction)
            }
            return [[vp]]
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Variant" }
    open override var isComparable: Bool { true }
    open override var isSystem: Bool { false }
    open override var name: String { "Core" }
    open override var attributePersistents: [Persistent.Type] { [VariantPersistent.self] }
    open override var attributePropertyPersistents: [Persistent.Type] { [VariantPropertyPersistent.self] }
}

/// Java `TablePlugin` — "Core.Table": the rows of a table attribute are elements of the system
/// qualifier `TableQualifier_<attributeId>` (see `StandardAttributesPlugin`). The element value is
/// always nil; the attribute property is the column grouping `[TableGroupablePropertyPersistent]`.
open class TablePlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if elementId < 0 {
                return (persistents.first ?? []).compactMap { $0 as? TableGroupablePropertyPersistent }
            }
            return nil
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if elementId < 0, let list = object as? [Persistent] {
                return [list]
            }
            return []
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Table" }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { false }
    open override var name: String { "Core" }
    open override var isLight: Bool { false }
    open override var attributePropertyPersistents: [Persistent.Type] { [TableGroupablePropertyPersistent.self] }
}

/// Java `TableCache`: an editable snapshot of a table attribute's rows for one element;
/// `commit()` writes it back (deleting removed rows, creating new ones).
public final class TableCache {
    /// Java inner class `TableCache.Row`. `objects` holds one value per *light* column of the
    /// table qualifier, packed (non-light columns are skipped, as in Java).
    public final class Row {
        public var element: Element?
        public var objects: [Any?]

        public init(element: Element?, objects: [Any?]) {
            self.element = element
            self.objects = objects
        }
    }

    private var data: [Row] = []
    public let qualifier: Qualifier
    public let engine: Engine
    public let attribute: Attribute
    public let element: Element

    /// Java `TableCache(Engine, Attribute, Element)`. Traps if the table qualifier is missing
    /// (Java NPE).
    public init(engine: Engine, attribute: Attribute, element: Element) {
        self.engine = engine
        self.attribute = attribute
        self.element = element
        guard let q = engine.systemQualifier(named: StandardAttributesPlugin.tableQualifierName(attribute)) else {
            preconditionFailure("No table qualifier for attribute \(attribute.id)")
        }
        qualifier = q
        for e in StandardAttributesPlugin.tableElements(engine, attribute: attribute, element: element) {
            var objects = [Any?](repeating: nil, count: q.attributes.count)
            var i = 0
            for a in q.attributes where a.attributeType.isLight {
                objects[i] = engine.attributeValue(element: e, attribute: a)
                i += 1
            }
            data.append(Row(element: e, objects: objects))
        }
    }

    /// Java `commit()`.
    public func commit() {
        for e in StandardAttributesPlugin.tableElements(engine, attribute: attribute, element: element) {
            let keep = data.contains { $0.element != nil && $0.element! == e }
            if !keep { engine.deleteElement(id: e.id) }
        }
        for row in data {
            if row.element == nil {
                let e = engine.createElement(qualifierId: qualifier.id)
                row.element = e
                engine.setAttributeValue(element: e, attribute: StandardAttributesPlugin.tableElementIdAttribute(engine),
                                         value: element.id)
            }
            var i = 0
            for a in qualifier.attributes where a.attributeType.isLight {
                engine.setAttributeValue(element: row.element, attribute: a, value: row.objects[i])
                i += 1
            }
        }
    }

    /// Java `getRows()` (the live list; mutate rows in place or via `createRow` / `removeRow`).
    public var rows: [Row] { data }

    /// Removes a row (Java callers removed from the list returned by `getRows()`).
    public func removeRow(_ row: Row) {
        data.removeAll { $0 === row }
    }

    /// Java `createRow()`.
    @discardableResult
    public func createRow() -> Row {
        let row = Row(element: nil, objects: [Any?](repeating: nil, count: qualifier.attributes.count))
        data.append(row)
        return row
    }
}
