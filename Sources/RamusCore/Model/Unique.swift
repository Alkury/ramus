// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.{Unique,Qualifier,Attribute,Element}.

import Foundation

/// Base of every object identified by a numeric id (Java `Unique`).
///
/// Equality and hashing follow Java exactly: two `Unique`s are equal when their ids are
/// equal, **regardless of their concrete class** (an `Attribute` with id 5 == a `Qualifier`
/// with id 5, as in Java). `Element` refines this to also compare `qualifierId`.
/// Instances are mutable reference objects, as in Java.
open class Unique: Hashable, CustomStringConvertible {
    /// Java `getId()/setId(long)`.
    public var id: Int

    public init(id: Int = 0) {
        self.id = id
    }

    /// Overridable equality hook (Java `equals(Object)`).
    open func isEqual(to other: Unique) -> Bool {
        other.id == id
    }

    /// Overridable hashing hook (Java `hashCode()`).
    open func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: Unique, rhs: Unique) -> Bool {
        lhs.isEqual(to: rhs)
    }

    open var description: String { "\(type(of: self))#\(id)" }
}

/// Java `com.ramussoft.common.Qualifier` — a "table" (classificator) of elements.
public final class Qualifier: Unique {
    public var name: String = ""
    /// Java `isSystem()/setSystem`.
    public var isSystem: Bool = false
    /// User-visible attributes, in column order.
    public var attributes: [Attribute] = []
    /// System attributes (hierarchy, icons, IDEF0 internals, ...).
    public var systemAttributes: [Attribute] = []
    /// Id of the attribute whose value is used as element name, `-1` if none.
    public var attributeForName: Int = -1

    public override init(id: Int = 0) {
        super.init(id: id)
    }

    public convenience init(id: Int, name: String, isSystem: Bool = false) {
        self.init(id: id)
        self.name = name
        self.isSystem = isSystem
    }

    /// Java `createSaveCopy()` (and package-private `createCopy()`): a new `Qualifier` object
    /// with the same field values and its own attribute arrays (the `Attribute` objects
    /// themselves are shared, exactly like Java's shallow `clone()` + new `ArrayList`s).
    public func createSaveCopy() -> Qualifier {
        let res = Qualifier(id: id)
        res.name = name
        res.isSystem = isSystem
        res.attributes = attributes
        res.systemAttributes = systemAttributes
        res.attributeForName = attributeForName
        return res
    }

    public override var description: String { name }
}

/// Java `com.ramussoft.common.Attribute` — a column definition (name + type).
///
/// `Comparable` compares names with the current locale (Java `Collator.getInstance()`),
/// while `==` compares ids (Java `Unique.equals`). Same inconsistency as Java — keep it.
public final class Attribute: Unique, Comparable {
    public var name: String = ""
    /// Java `getAttributeType()`. Java allows `null` before initialisation; Swift uses a
    /// placeholder empty type instead.
    public var attributeType: AttributeType = AttributeType(pluginName: "", typeName: "")
    public var isSystem: Bool = false

    public override init(id: Int = 0) {
        super.init(id: id)
    }

    public convenience init(id: Int, name: String = "", attributeType: AttributeType, isSystem: Bool = false) {
        self.init(id: id)
        self.name = name
        self.attributeType = attributeType
        self.isSystem = isSystem
    }

    /// Java `compareTo(Attribute)` using a locale-aware collator.
    public func compare(to other: Attribute) -> ComparisonResult {
        name.compare(other.name, options: [], range: nil, locale: Locale.current)
    }

    public static func < (lhs: Attribute, rhs: Attribute) -> Bool {
        lhs.compare(to: rhs) == .orderedAscending
    }

    /// Returns a field-by-field copy (new object identity).
    public func copy() -> Attribute {
        Attribute(id: id, name: name, attributeType: attributeType, isSystem: isSystem)
    }

    public override var description: String { name }
}

/// Java `com.ramussoft.common.Element` — a row of a qualifier.
///
/// Equality: same id **and** same qualifierId (Java override). `name` is never nil.
public final class Element: Unique {
    public var qualifierId: Int
    /// Setting `nil` in Java stored `""`; Swift's non-optional `String` keeps that invariant.
    public var name: String

    /// Java `Element(long elementId, long qualifierId, String name)`.
    public init(id: Int, qualifierId: Int, name: String?) {
        self.qualifierId = qualifierId
        self.name = name ?? ""
        super.init(id: id)
    }

    public override func isEqual(to other: Unique) -> Bool {
        if other === self { return true }
        guard super.isEqual(to: other), let o = other as? Element else { return false }
        return o.qualifierId == qualifierId
    }

    public override func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(qualifierId)
    }

    public func copy() -> Element {
        Element(id: id, qualifierId: qualifierId, name: name)
    }

    public override var description: String { name }
}
