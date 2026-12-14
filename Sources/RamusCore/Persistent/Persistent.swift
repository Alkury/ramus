// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.persistent.{Persistent,
// AbstractPersistent,BPersistent,TableType} and the field annotations (@Long, @Text, ...).
//
// Java mapped persistent classes to tables with reflection over annotated getters. Swift has
// no such reflection, so every persistent class declares a static `PersistentSchema` built
// from typed key paths (see PersistentSchema.swift and Docs/CoreAPI.md).

import Foundation

/// Java `TableType` (ordinal is what's stored in `persistents.TABLE_TYPE`).
public enum TableType: Int, Hashable {
    case oneToOne = 0
    case oneToMany = 1
    case manyToMany = 2
}

/// Java `PersistentField` type constants (`ELEMENT=0 ... VALUE_BRANCH_ID=10`). The raw value
/// is what's stored in `persistent_fields.FIELD_TYPE`; the order also equals the index into
/// Java's `PersistentWrapper.ANNOTATIONS`.
public enum PersistentFieldType: Int, Hashable, CaseIterable {
    case element = 0
    case attribute = 1
    case text = 2
    case long = 3
    case date = 4
    case double = 5
    case id = 6
    case qualifier = 7
    case binary = 8
    case integer = 9
    case valueBranchId = 10

    /// Java `PersistentField.DATABASE_TYPES`.
    public var databaseType: String {
        switch self {
        case .element, .attribute, .long, .id, .qualifier, .valueBranchId: return "BIGINT"
        case .text: return "TEXT"
        case .date: return "TIMESTAMP"
        case .double: return "DOUBLE PRECISION"
        case .binary: return "BYTEA"
        case .integer: return "INTEGER"
        }
    }
}

/// A single column value of a persistent row. `.int` holds all integer kinds (Java `long`,
/// `int`, ids); the field's `PersistentFieldType` says how it is serialized.
public enum PersistentValue: Hashable, CustomStringConvertible {
    case null
    case int(Int)
    case double(Double)
    case text(String)
    case date(Date)
    case binary(Data)

    public var isNull: Bool { if case .null = self { return true } else { return false } }

    public var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .double(let d): return Int(d)
        case .text(let s): return Int(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let v): return Double(v)
        case .text(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public var stringValue: String? {
        switch self {
        case .text(let s): return s
        case .int(let v): return String(v)
        case .double(let d): return String(d)
        default: return nil
        }
    }

    public var dateValue: Date? { if case .date(let d) = self { return d } else { return nil } }
    public var dataValue: Data? { if case .binary(let d) = self { return d } else { return nil } }

    public var description: String {
        switch self {
        case .null: return "null"
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        case .text(let v): return v
        case .date(let v): return v.description
        case .binary(let v): return "<\(v.count) bytes>"
        }
    }
}

/// Column values of one persistent object, keyed by **Java property name**
/// (`persistent_fields.FIELD_NAME`, e.g. `"attributeId"`, `"previousElementId"`).
/// Missing keys read as `.null`.
public struct PersistentRecord: Hashable {
    public var values: [String: PersistentValue]

    public init(_ values: [String: PersistentValue] = [:]) {
        self.values = values
    }

    public subscript(field: String) -> PersistentValue {
        get { values[field] ?? .null }
        set { values[field] = newValue }
    }
}

/// Java `com.ramussoft.common.persistent.Persistent` — base class of every stored row object.
///
/// Subclasses must:
///  1. have a `required init()` (the implicit one is fine if all properties have defaults);
///  2. override `class var schema` returning `PersistentSchema.define(Self.self, ...)`.
///
/// Identity semantics as in Java (reference type, mutable). For value comparison use
/// `hasSameFieldValues(as:)` / `hasSamePrimaryKey(as:)` (what the engine uses).
open class Persistent: CustomStringConvertible {
    /// Branch in which this value was written (Java `getValueBranchId`). Always the last
    /// column of a table (`value_branch_id`, field id -2, primary, autoset).
    public var valueBranchId: Int = 0

    /// Non-optional `String` fields whose stored value is SQL NULL (see `.text` field specs).
    public internal(set) var nullTextFields: Set<String> = []

    public required init() {}

    /// Builds an object of the dynamic type and fills it from `record` (Java: reflection
    /// `newInstance()` + `PersistentWrapper.setField` for each column).
    public required convenience init(record: PersistentRecord) {
        self.init()
        apply(record)
    }

    /// The table mapping. Base `Persistent` has no table and no fields.
    open class var schema: PersistentSchema {
        PersistentSchema.define(Persistent.self, javaClass: "com.ramussoft.common.persistent.Persistent",
                                table: nil, fields: [])
    }

    /// Shortcut for `type(of: self).schema`.
    public final var schema: PersistentSchema { type(of: self).schema }

    /// Encodes all declared fields plus `valueBranchId`.
    public final func record() -> PersistentRecord {
        var r = PersistentRecord()
        for f in schema.allFields { r[f.name] = f.get(self) }
        return r
    }

    /// Sets every field present in `record` (absent fields are left untouched).
    public final func apply(_ record: PersistentRecord) {
        for f in schema.allFields {
            if let v = record.values[f.name] { f.set(self, v) }
        }
    }

    /// Java `PersistentWrapper.getField(persistent, name)`.
    public final func value(forField name: String) -> PersistentValue {
        schema.field(named: name)?.get(self) ?? .null
    }

    /// Java `PersistentWrapper.setField(persistent, name, value)`. Unknown names are ignored.
    public final func setValue(_ value: PersistentValue, forField name: String) {
        schema.field(named: name)?.set(self, value)
    }

    /// Field-by-field copy into a new object of the same dynamic type.
    public final func copy() -> Self {
        Self(record: record())
    }

    /// Java `AbstractJournaledEngine.equalsPrimaryKeys`: all `primary` fields equal.
    public final func hasSamePrimaryKey(as other: Persistent) -> Bool {
        guard type(of: other) == type(of: self) else { return false }
        for f in schema.allFields where f.isPrimary {
            if f.get(self) != f.get(other) { return false }
        }
        return true
    }

    /// Java `AbstractJournaledEngine.equalsAllFields`: all non-autoset fields equal.
    public final func hasSameFieldValues(as other: Persistent) -> Bool {
        guard type(of: other) == type(of: self) else { return false }
        for f in schema.allFields where !f.isAutoset {
            if f.get(self) != f.get(other) { return false }
        }
        return true
    }

    open var description: String {
        let fields = schema.allFields.map { "\($0.name)=\($0.get(self))" }.joined(separator: ", ")
        return "\(schema.javaClassName)[\(fields)]"
    }
}

/// Java `BPersistent` (an empty concrete persistent).
open class BPersistent: Persistent {
    open override class var schema: PersistentSchema {
        PersistentSchema.define(BPersistent.self, javaClass: "com.ramussoft.common.persistent.BPersistent",
                                table: nil, fields: [])
    }
}

/// Java `AbstractPersistent`: adds the two autoset primary columns every attribute table has:
/// `attributeId` (`@Attribute(id=0, autoset=true, primary=true)`) and
/// `elementId` (`@Element(id=1, autoset=true, primary=true)`). Both default to `-1`.
/// Subclasses inherit these fields automatically — do not redeclare them.
open class AbstractPersistent: Persistent {
    public var attributeId: Int = -1
    public var elementId: Int = -1

    open override class var schema: PersistentSchema {
        PersistentSchema.define(AbstractPersistent.self,
                                javaClass: "com.ramussoft.common.persistent.AbstractPersistent",
                                table: nil,
                                fields: [
                                    .attribute("attributeId", id: 0, \.attributeId, autoset: true, primary: true),
                                    .element("elementId", id: 1, \.elementId, autoset: true, primary: true),
                                ])
    }
}
