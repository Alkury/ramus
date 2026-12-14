// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{SimpleAttributePlugin,
// SimpleAttributeConverter,TextPlugin,DoublePlugin,LongPlugin,DatePlugin,BooleanPlugin,
// CurrencyPlugin,PricePlugin,Price,IconPlugin,HierarchicalPlugin}.
//
// Value types handed to / returned by `Engine.attributeValue` (Java -> Swift):
//   Core.Text String, Core.Double Double, Core.Long Int, Core.Date Date, Core.Boolean Bool,
//   Core.Currency Double (attribute property: CurrencyPropertyPersistent), Core.Price Price,
//   Core.Icon IconPersistent, Core.Hierarchical HierarchicalPersistent.

import Foundation
import RamusCore

/// Java `SimpleAttributePlugin`: plugin name "Core", comparable, not system.
open class SimpleAttributePlugin: AbstractAttributePlugin {
    public override init() { super.init() }
    open override var name: String { "Core" }
    open override var isComparable: Bool { true }
    open override var isSystem: Bool { false }
}

/// Java `SimpleAttributeConverter`: one table, zero or one row.
open class SimpleAttributeConverter: AbstractAttributeConverter {
    public override init() { super.init() }

    open override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        let list = persistents.first ?? []
        if list.isEmpty { return nil }
        if list.count == 1 { return toObject(list[0]) }
        // Java threw RuntimeException("Size of list for simple persistent object must be 1 or 0").
        // Swift can't unwind through the engine, so the first row wins and a warning is logged.
        javaWarning("Size of list for simple persistent object must be 1 or 0 \(list)")
        return toObject(list[0])
    }

    open override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        var res: [Persistent] = []
        if let object = object, let p = toPersistent(object) {
            res.append(p)
        }
        return [res]
    }

    /// Java `toPersistent(Object)`; nil = store nothing.
    open func toPersistent(_ value: Any) -> Persistent? { preconditionFailure("abstract") }
    /// Java `toObject(Persistent)`.
    open func toObject(_ persistent: Persistent) -> Any? { preconditionFailure("abstract") }
}

/// A `SimpleAttributeConverter` built from closures (Java used anonymous subclasses).
final class ClosureSimpleConverter: SimpleAttributeConverter {
    private let read: (Persistent) -> Any?
    private let write: (Any) -> Persistent?
    private let find: ((Any?) -> [FindObject]?)?

    init(read: @escaping (Persistent) -> Any?, write: @escaping (Any) -> Persistent?,
         find: ((Any?) -> [FindObject]?)? = nil) {
        self.read = read
        self.write = write
        self.find = find
    }

    override func toObject(_ persistent: Persistent) -> Any? { read(persistent) }
    override func toPersistent(_ value: Any) -> Persistent? { write(value) }
    override func findObjects(for object: Any?) -> [FindObject]? { find?(object) ?? nil }
}

/// Java `getFindObjects` of Text/Long: `[FindObject("value", object)]`, nil for nil.
private func valueFindObjects(_ object: Any?) -> [FindObject]? {
    guard let object = object else { return nil }
    return [FindObject(field: "value", object: object)]
}

// MARK: - Text

/// Java `TextPlugin` — "Core.Text", value `String`.
open class TextPlugin: SimpleAttributePlugin {
    open override var attributePersistents: [Persistent.Type] { [TextPersistent.self] }
    open override var typeName: String { "Text" }
    open override var attributeConverter: AttributeConverter {
        ClosureSimpleConverter(
            read: { ($0 as? TextPersistent)?.value },
            write: { v in TextPersistent(value: (v as? String) ?? String(describing: v)) },
            find: valueFindObjects)
    }
}

// MARK: - Double

/// Java `DoublePlugin` — "Core.Double", value `Double`.
open class DoublePlugin: SimpleAttributePlugin {
    open override var attributePersistents: [Persistent.Type] { [DoublePersistent.self] }
    open override var typeName: String { "Double" }
    open override var attributeConverter: AttributeConverter {
        ClosureSimpleConverter(
            read: { ($0 as? DoublePersistent)?.value },
            write: { v in JavaValue.double(v).map { DoublePersistent(value: $0) } })
    }
}

// MARK: - Long

/// Java `LongPlugin` — "Core.Long", value `Int` (Java `Long`).
open class LongPlugin: SimpleAttributePlugin {
    open override var attributePersistents: [Persistent.Type] { [LongPersistent.self] }
    open override var typeName: String { "Long" }
    open override var attributeConverter: AttributeConverter {
        ClosureSimpleConverter(
            read: { ($0 as? LongPersistent)?.value },
            write: { v in JavaValue.long(v).map { LongPersistent(value: $0) } },
            find: valueFindObjects)
    }
}

// MARK: - Date

/// Java `DatePlugin` — "Core.Date", value `Date` (Java `Timestamp`/`Date`).
open class DatePlugin: SimpleAttributePlugin {
    open override var attributePersistents: [Persistent.Type] { [DatePersistent.self] }
    open override var typeName: String { "Date" }
    open override var attributeConverter: AttributeConverter {
        ClosureSimpleConverter(
            read: { ($0 as? DatePersistent)?.value },
            write: { v in (v as? Date).map { DatePersistent(value: $0) } })
    }
}

// MARK: - Boolean

/// Java `BooleanPlugin` — "Core.Boolean", value `Bool` (stored as integer 1/0).
open class BooleanPlugin: SimpleAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            guard let b = JavaValue.bool(object) else { return [[]] }
            return [[BooleanPersistent(value: b ? 1 : 0)]]
        }
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            guard let p = persistents.first?.first as? BooleanPersistent else { return nil }
            return p.value != 0
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Boolean" }
    open override var attributePersistents: [Persistent.Type] { [BooleanPersistent.self] }
}

// MARK: - Currency

/// Java `CurrencyPlugin` — "Core.Currency": element value `Double`; attribute property
/// (`element == nil`) is a `CurrencyPropertyPersistent` (currency code).
open class CurrencyPlugin: SimpleAttributePlugin {
    final class Converter: SimpleAttributeConverter {
        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if elementId < 0 {
                guard let p = object as? Persistent else { return [[]] }
                return [[p]]
            }
            return super.toPersistents(object, elementId: elementId, attributeId: attributeId, engine: engine)
        }

        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if elementId < 0 {
                return persistents.first?.first
            }
            return super.toObject(persistents, elementId: elementId, attributeId: attributeId, engine: engine)
        }

        override func toPersistent(_ value: Any) -> Persistent? {
            guard let d = JavaValue.double(value) else { return nil }
            let cp = CurrencyPersistent()
            cp.value = d
            return cp
        }

        override func toObject(_ persistent: Persistent) -> Any? {
            (persistent as? CurrencyPersistent)?.value
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Currency" }
    open override var attributePersistents: [Persistent.Type] { [CurrencyPersistent.self] }
    open override var attributePropertyPersistents: [Persistent.Type] { [CurrencyPropertyPersistent.self] }
}

// MARK: - Price

/// Java `Price`: the value of a "Core.Price" attribute — prices ordered by start date.
public final class Price: CustomStringConvertible {
    /// Java `getData()/setData(PricePersistent[])`.
    public var data: [PricePersistent]

    public init(data: [PricePersistent] = []) {
        self.data = data
    }

    /// Java `toString()` returns "".
    public var description: String { "" }
}

/// Java `PricePlugin` — "Core.Price", value `Price` (not comparable).
open class PricePlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            let price = (object as? Price) ?? Price(data: [])
            let list = price.data
            for (i, p) in list.enumerated() { p.position = i }
            return [list]
        }

        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            if persistents.isEmpty { return nil }
            let list = persistents[0].compactMap { $0 as? PricePersistent }.javaStableSorted { $0 < $1 }
            return Price(data: list)
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Price" }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { false }
    open override var name: String { "Core" }
    open override var attributePersistents: [Persistent.Type] { [PricePersistent.self] }
}

// MARK: - Icon

/// Java `IconPlugin` — "Core.Icon" (system), value `IconPersistent`.
open class IconPlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            persistents.first?.first
        }
        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            var res: [Persistent] = []
            if let p = object as? Persistent { res.append(p) }
            return [res]
        }
    }

    open override var attributeConverter: AttributeConverter { Converter() }
    open override var typeName: String { "Icon" }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { true }
    open override var name: String { "Core" }
    open override var attributePersistents: [Persistent.Type] { [IconPersistent.self] }
}

// MARK: - Hierarchical

/// Java `HierarchicalPlugin` — "Core.Hierarchical" (system): every user qualifier gets the
/// system attribute `HierarchicalAttribute` whose value (`HierarchicalPersistent`) orders the
/// elements as a tree.
open class HierarchicalPlugin: SimpleAttributePlugin {
    /// Java `HIERARHICAL_ATTRIBUTE` (sic) — name of the system attribute and plugin-property key.
    public static let HIERARHICAL_ATTRIBUTE = "HierarchicalAttribute"

    /// Java private `hierarhicalAttribute`.
    public private(set) var hierarchicalAttribute: Attribute?
    private var qualifierListener: QualifierAdapter?

    open override var attributePersistents: [Persistent.Type] { [HierarchicalPersistent.self] }
    open override var typeName: String { "Hierarchical" }
    open override var isSystem: Bool { true }

    open override var attributeConverter: AttributeConverter {
        ClosureSimpleConverter(read: { $0 }, write: { $0 as? Persistent })
    }

    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        var attribute = engine.systemAttribute(named: HierarchicalPlugin.HIERARHICAL_ATTRIBUTE)
        if attribute == nil {
            let a = engine.createSystemAttribute(AttributeType(pluginName: name, typeName: typeName, isComparable: true))
            a.name = HierarchicalPlugin.HIERARHICAL_ATTRIBUTE
            engine.updateAttribute(a)
            attribute = a
        }
        hierarchicalAttribute = attribute
        engine.setPluginProperty(pluginName: name, key: HierarchicalPlugin.HIERARHICAL_ATTRIBUTE, value: attribute)
        let listener = QualifierAdapter(qualifierCreated: { [weak self, unowned engine] event in
            guard let self = self, let h = self.hierarchicalAttribute else { return }
            if event.isJournaled { return }
            if StandardAttributesPlugin.isDisableAutoupdate(engine) { return }
            guard let qualifier = event.newQualifier, !qualifier.isSystem else { return }
            qualifier.systemAttributes.append(h)
            engine.updateQualifier(qualifier)
        })
        qualifierListener = listener
        engine.addQualifierListener(listener)
    }
}
