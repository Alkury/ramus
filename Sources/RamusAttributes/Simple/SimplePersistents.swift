// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{TextPersistent,
// DoublePersistent,LongPersistent,DatePersistent,BooleanPersistent,CurrencyPersistent,
// CurrencyPropertyPersistent,VariantPersistent,VariantPropertyPersistent}.
//
// Table/field names and annotation ids are the .rsf compatibility contract: they were checked
// against data/persistents.xml + data/persistent_fields.xml of Fixtures/*.rsf (see
// Tests/RamusAttributesTests/SchemaTests.swift).

import Foundation
import RamusCore

/// Java `TextPersistent` — `@Table(name = "texts", type = ONE_TO_ONE)`.
public final class TextPersistent: AbstractPersistent {
    /// `@Text(id = 2)`.
    public var value: String?

    public required init() { super.init() }

    /// Java `TextPersistent(String)`.
    public convenience init(value: String?) {
        self.init()
        self.value = value
    }

    public override class var schema: PersistentSchema {
        .define(TextPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.TextPersistent",
                table: "texts", type: .oneToOne, fields: [
                    .text("value", id: 2, \.value),
                ])
    }
}

/// Java `DoublePersistent` — `@Table(name = "doubles", type = ONE_TO_ONE)`.
public final class DoublePersistent: AbstractPersistent {
    /// `@Double(id = 2)` (Java primitive `double`).
    public var value: Double = 0

    public required init() { super.init() }

    /// Java `DoublePersistent(double)`.
    public convenience init(value: Double) {
        self.init()
        self.value = value
    }

    public override class var schema: PersistentSchema {
        .define(DoublePersistent.self, javaClass: "com.ramussoft.core.attribute.simple.DoublePersistent",
                table: "doubles", type: .oneToOne, fields: [
                    .double("value", id: 2, \.value),
                ])
    }
}

/// Java `LongPersistent` — `@Table(name = "longs", type = ONE_TO_ONE)`.
public final class LongPersistent: AbstractPersistent {
    /// `@Long(id = 2)` (Java primitive `long`).
    public var value: Int = 0

    public required init() { super.init() }

    /// Java `LongPersistent(Long)`.
    public convenience init(value: Int) {
        self.init()
        self.value = value
    }

    public override class var schema: PersistentSchema {
        .define(LongPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.LongPersistent",
                table: "longs", type: .oneToOne, fields: [
                    .long("value", id: 2, \.value),
                ])
    }
}

/// Java `DatePersistent` — `@Table(name = "dates", type = ONE_TO_ONE)` (Java `Timestamp` -> `Date`).
public final class DatePersistent: AbstractPersistent {
    /// `@Date(id = 2)`.
    public var value: Date?

    public required init() { super.init() }

    /// Java `DatePersistent(Timestamp)`.
    public convenience init(value: Date?) {
        self.init()
        self.value = value
    }

    public override class var schema: PersistentSchema {
        .define(DatePersistent.self, javaClass: "com.ramussoft.core.attribute.simple.DatePersistent",
                table: "dates", type: .oneToOne, fields: [
                    .date("value", id: 2, \.value),
                ])
    }
}

/// Java `BooleanPersistent` — `@Table(name = "booleans", type = ONE_TO_ONE)`; `1` = true, `0` = false.
public final class BooleanPersistent: AbstractPersistent {
    /// `@Integer(id = 2)` (Java primitive `int`).
    public var value: Int = 0

    public required init() { super.init() }

    /// Java `BooleanPersistent(int)`.
    public convenience init(value: Int) {
        self.init()
        self.value = value
    }

    public override class var schema: PersistentSchema {
        .define(BooleanPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.BooleanPersistent",
                table: "booleans", type: .oneToOne, fields: [
                    .integer("value", id: 2, \.value),
                ])
    }
}

/// Java `CurrencyPersistent` — `@Table(name = "currencies")` (ONE_TO_ONE).
public final class CurrencyPersistent: AbstractPersistent {
    /// `@Double(id = 2)`.
    public var value: Double = 0

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(CurrencyPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.CurrencyPersistent",
                table: "currencies", type: .oneToOne, fields: [
                    .double("value", id: 2, \.value),
                ])
    }
}

/// Java `CurrencyPropertyPersistent` — `@Table(name = "currency_properties")` (ONE_TO_ONE):
/// the currency code of a Currency attribute (attribute property, element == nil).
public final class CurrencyPropertyPersistent: Persistent {
    /// `@Attribute(id = 0, autoset = true, primary = true)`.
    public var attribute: Int = 0
    /// `@Text(id = 1)`.
    public var code: String?

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(CurrencyPropertyPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.CurrencyPropertyPersistent",
                table: "currency_properties", type: .oneToOne, fields: [
                    .attribute("attribute", id: 0, \.attribute, autoset: true, primary: true),
                    .text("code", id: 1, \.code),
                ])
    }
}

/// Java `VariantPersistent` — `@Table(name = "variants", type = ONE_TO_ONE)`: the chosen
/// variant id of an element.
public final class VariantPersistent: AbstractPersistent {
    /// `@Long(id = 2)`.
    public var variantId: Int = 0

    public required init() { super.init() }

    /// Java `VariantPersistent(Long)`.
    public convenience init(variantId: Int) {
        self.init()
        self.variantId = variantId
    }

    public override class var schema: PersistentSchema {
        .define(VariantPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.VariantPersistent",
                table: "variants", type: .oneToOne, fields: [
                    .long("variantId", id: 2, \.variantId),
                ])
    }
}

/// Java `VariantPropertyPersistent` — `@Table(name = "variant_properties", type = ONE_TO_MANY)`:
/// one allowed value of a Variant attribute. `Comparable` by `position` (Java `compareTo`).
public final class VariantPropertyPersistent: Persistent, Comparable {
    /// `@Attribute(id = 0, autoset = true, primary = true)`.
    public var attribute: Int = 0
    /// `@Long(id = 1, primary = true)`.
    public var variantId: Int = 0
    /// `@Text(id = 2)`.
    public var value: String?
    /// `@Integer(id = 3)`. Java stored a primitive `int` behind an `Integer` getter (`null` -> 0),
    /// which is exactly what a non-optional property does here.
    public var position: Int = 0

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(VariantPropertyPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.VariantPropertyPersistent",
                table: "variant_properties", type: .oneToMany, fields: [
                    .attribute("attribute", id: 0, \.attribute, autoset: true, primary: true),
                    .long("variantId", id: 1, \.variantId, primary: true),
                    .text("value", id: 2, \.value),
                    .integer("position", id: 3, \.position),
                ])
    }

    /// Java `compareTo`: by position. (Identity equality is kept: Java did not override `equals`.)
    public static func < (lhs: VariantPropertyPersistent, rhs: VariantPropertyPersistent) -> Bool {
        lhs.position < rhs.position
    }

    public static func == (lhs: VariantPropertyPersistent, rhs: VariantPropertyPersistent) -> Bool {
        lhs === rhs
    }
}
