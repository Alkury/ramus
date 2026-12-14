// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Replaces the reflection/annotation machinery of
// com.ramussoft.common.persistent (@Table, @Id, @Long, @Text, @Binary, ...) and the metadata
// building in com.ramussoft.core.persistent.PersistentFactory.checkClass.

import Foundation
import ObjectiveC

/// Type-erased description of one persisted property (one column). Built through the typed
/// factory methods of `PersistentFieldSpec`; you never create it directly.
public struct PersistentFieldDescriptor {
    /// Java property name (`FIELD_NAME`), e.g. `"parentElementId"`.
    public let name: String
    /// Column name (`FIELD_DATABASE_NAME`): camelCase -> snake_case, e.g. `"parent_element_id"`.
    public let databaseName: String
    public let type: PersistentFieldType
    /// The annotation `id` (`FIELD_ID`). `valueBranchId` uses -2.
    public let fieldId: Int
    public let isPrimary: Bool
    public let isAutoset: Bool
    /// SQL default (`@Long(setDefaultValue=true, defaultValue=...)`), as text; nil if none.
    public let defaultValue: String?
    let getter: (Persistent) -> PersistentValue
    let setter: (Persistent, PersistentValue) -> Void

    public func get(_ p: Persistent) -> PersistentValue { getter(p) }
    public func set(_ p: Persistent, _ v: PersistentValue) { setter(p, v) }

    /// Java `PersistentWrapper.toDatabaseField`: every uppercase letter becomes `_` + lowercase.
    public static func databaseName(for property: String) -> String {
        var s = ""
        for c in property {
            if c.isUppercase {
                s.append("_")
                s.append(contentsOf: c.lowercased())
            } else {
                s.append(c)
            }
        }
        return s
    }
}

/// Typed builder for one field of persistent class `Root`. Use it with leading-dot syntax
/// inside `PersistentSchema.define(Root.self, ..., fields: [...])`, e.g.
/// `.long("parentElementId", id: 3, \.parentElementId)`.
///
/// Method name = Java annotation (`@Long` -> `.long`, `@Text` -> `.text`, ...).
/// Overloads accept both optional (Java boxed `Long`, `String`, ...) and non-optional
/// (Java primitive `long`, `int`, `double`) Swift properties. Writing `.null` into a
/// non-optional property stores 0 / 0.0 / "" (Java would have thrown).
public struct PersistentFieldSpec<Root: Persistent> {
    let descriptor: PersistentFieldDescriptor

    init(_ name: String, _ type: PersistentFieldType, id: Int, primary: Bool, autoset: Bool,
         defaultValue: String? = nil,
         get: @escaping (Root) -> PersistentValue, set: @escaping (Root, PersistentValue) -> Void) {
        descriptor = PersistentFieldDescriptor(
            name: name, databaseName: PersistentFieldDescriptor.databaseName(for: name), type: type,
            fieldId: id, isPrimary: primary, isAutoset: autoset, defaultValue: defaultValue,
            getter: { p in get(p as! Root) },
            setter: { p, v in set(p as! Root, v) })
    }

    // MARK: integer-valued kinds (Java long / Long)

    private static func intField(_ name: String, _ type: PersistentFieldType, _ id: Int,
                                 _ kp: ReferenceWritableKeyPath<Root, Int>, primary: Bool, autoset: Bool,
                                 defaultValue: String? = nil) -> Self {
        Self(name, type, id: id, primary: primary, autoset: autoset, defaultValue: defaultValue,
             get: { .int($0[keyPath: kp]) },
             set: { $0[keyPath: kp] = $1.intValue ?? 0 })
    }

    private static func optIntField(_ name: String, _ type: PersistentFieldType, _ id: Int,
                                    _ kp: ReferenceWritableKeyPath<Root, Int?>, primary: Bool, autoset: Bool,
                                    defaultValue: String? = nil) -> Self {
        Self(name, type, id: id, primary: primary, autoset: autoset, defaultValue: defaultValue,
             get: { $0[keyPath: kp].map { .int($0) } ?? .null },
             set: { $0[keyPath: kp] = $1.intValue })
    }

    /// `@Element(id:, autoset:, primary:)` — an element id column.
    public static func element(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>,
                               autoset: Bool = false, primary: Bool = false) -> Self {
        intField(name, .element, id, kp, primary: primary, autoset: autoset)
    }
    public static func element(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int?>,
                               autoset: Bool = false, primary: Bool = false) -> Self {
        optIntField(name, .element, id, kp, primary: primary, autoset: autoset)
    }

    /// `@com.ramussoft.common.attribute.Attribute(id:, autoset:, primary:)` — an attribute id column.
    public static func attribute(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>,
                                 autoset: Bool = false, primary: Bool = false) -> Self {
        intField(name, .attribute, id, kp, primary: primary, autoset: autoset)
    }
    public static func attribute(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int?>,
                                 autoset: Bool = false, primary: Bool = false) -> Self {
        optIntField(name, .attribute, id, kp, primary: primary, autoset: autoset)
    }

    /// `@Qualifier(id:, primary:)` — a qualifier id column.
    public static func qualifier(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>,
                                 primary: Bool = false) -> Self {
        intField(name, .qualifier, id, kp, primary: primary, autoset: false)
    }
    public static func qualifier(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int?>,
                                 primary: Bool = false) -> Self {
        optIntField(name, .qualifier, id, kp, primary: primary, autoset: false)
    }

    /// `@Id(id:)` — sequence-generated id; always primary + autoset (Java PersistentFactory).
    public static func id(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>) -> Self {
        intField(name, .id, id, kp, primary: true, autoset: true)
    }

    /// `@Long(id:, primary:, setDefaultValue:, defaultValue:)`. Pass `defaultValue` only where
    /// Java had `setDefaultValue = true`.
    public static func long(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>,
                            primary: Bool = false, defaultValue: Int? = nil) -> Self {
        intField(name, .long, id, kp, primary: primary, autoset: false, defaultValue: defaultValue.map(String.init))
    }
    public static func long(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int?>,
                            primary: Bool = false, defaultValue: Int? = nil) -> Self {
        optIntField(name, .long, id, kp, primary: primary, autoset: false, defaultValue: defaultValue.map(String.init))
    }

    /// `@Integer(id:, primary:)` — Java `int`/`Integer` column.
    public static func integer(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int>,
                               primary: Bool = false) -> Self {
        intField(name, .integer, id, kp, primary: primary, autoset: false)
    }
    public static func integer(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Int?>,
                               primary: Bool = false) -> Self {
        optIntField(name, .integer, id, kp, primary: primary, autoset: false)
    }

    // MARK: other kinds

    /// `@Double(id:, primary:)`.
    public static func double(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Double>,
                              primary: Bool = false) -> Self {
        Self(name, .double, id: id, primary: primary, autoset: false,
             get: { .double($0[keyPath: kp]) },
             set: { $0[keyPath: kp] = $1.doubleValue ?? 0 })
    }
    public static func double(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Double?>,
                              primary: Bool = false) -> Self {
        Self(name, .double, id: id, primary: primary, autoset: false,
             get: { $0[keyPath: kp].map { .double($0) } ?? .null },
             set: { $0[keyPath: kp] = $1.doubleValue })
    }

    /// `@Text(id:, primary:)`.
    public static func text(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, String?>,
                            primary: Bool = false) -> Self {
        Self(name, .text, id: id, primary: primary, autoset: false,
             get: { $0[keyPath: kp].map { .text($0) } ?? .null },
             set: { $0[keyPath: kp] = $1.stringValue })
    }
    public static func text(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, String>,
                            primary: Bool = false) -> Self {
        // A non-optional property still round-trips SQL NULL (Java `String` fields are
        // nullable): NULL is stored as "" plus a per-object null marker.
        Self(name, .text, id: id, primary: primary, autoset: false,
             get: { p in
                 let v = p[keyPath: kp]
                 if v.isEmpty && p.nullTextFields.contains(name) { return .null }
                 if !v.isEmpty { p.nullTextFields.remove(name) }
                 return .text(v)
             },
             set: { p, v in
                 if v.isNull {
                     p[keyPath: kp] = ""
                     p.nullTextFields.insert(name)
                 } else {
                     p[keyPath: kp] = v.stringValue ?? ""
                     p.nullTextFields.remove(name)
                 }
             })
    }

    /// `@Date(id:, primary:)`.
    public static func date(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Date?>,
                            primary: Bool = false) -> Self {
        Self(name, .date, id: id, primary: primary, autoset: false,
             get: { $0[keyPath: kp].map { .date($0) } ?? .null },
             set: { $0[keyPath: kp] = $1.dateValue })
    }

    /// `@Binary(id:)` (never primary).
    public static func binary(_ name: String, id: Int, _ kp: ReferenceWritableKeyPath<Root, Data?>) -> Self {
        Self(name, .binary, id: id, primary: false, autoset: false,
             get: { $0[keyPath: kp].map { .binary($0) } ?? .null },
             set: { $0[keyPath: kp] = $1.dataValue })
    }
}

/// Everything Java derived from `@Table` + annotated getters of one persistent class:
/// exactly the information stored in an `.rsf`'s `data/persistents.xml` and
/// `data/persistent_fields.xml`.
public final class PersistentSchema {
    /// The Swift class this schema describes.
    public let persistentType: Persistent.Type
    /// Fully qualified Java class name (`persistents.CLASS_NAME`), the key used to match
    /// file metadata to Swift types. Must be the original Java name for file compatibility.
    public let javaClassName: String
    /// `@Table(name:)` without prefix, e.g. `"texts"`; nil for abstract bases.
    public let tableName: String?
    public let tableType: TableType
    /// Declared fields (including inherited ones) **sorted by Java property name**, the same
    /// order Java produced (`Arrays.sort` in `PersistentWrapper`). Excludes `valueBranchId`.
    public let fields: [PersistentFieldDescriptor]
    /// `fields` + the synthetic trailing `valueBranchId` column (Java `PersistentFactory`).
    public let allFields: [PersistentFieldDescriptor]
    private let byName: [String: PersistentFieldDescriptor]

    /// The synthetic `valueBranchId` column appended to every table.
    public static let valueBranchIdField = PersistentFieldDescriptor(
        name: "valueBranchId", databaseName: "value_branch_id", type: .valueBranchId, fieldId: -2,
        isPrimary: true, isAutoset: true, defaultValue: "0",
        getter: { .int($0.valueBranchId) }, setter: { $0.valueBranchId = $1.intValue ?? 0 })

    init(persistentType: Persistent.Type, javaClassName: String, tableName: String?, tableType: TableType,
         fields: [PersistentFieldDescriptor]) {
        self.persistentType = persistentType
        self.javaClassName = javaClassName
        self.tableName = tableName
        self.tableType = tableType
        self.fields = fields.sorted { $0.name < $1.name }
        self.allFields = self.fields + [PersistentSchema.valueBranchIdField]
        var m: [String: PersistentFieldDescriptor] = [:]
        for f in allFields where m[f.name] == nil { m[f.name] = f }
        self.byName = m
    }

    public func field(named name: String) -> PersistentFieldDescriptor? { byName[name] }

    public func field(databaseName: String) -> PersistentFieldDescriptor? {
        allFields.first { $0.databaseName == databaseName }
    }

    /// Java `PersistentRow.getKeyFields()` / `getDataFields()` (over `allFields`).
    public var keyFields: [PersistentFieldDescriptor] { allFields.filter { $0.isPrimary } }
    public var dataFields: [PersistentFieldDescriptor] { allFields.filter { !$0.isPrimary } }

    /// Problems that would make the mapping invalid (empty == OK). Checked by
    /// `PersistentRegistry.register`; call it in your module's unit tests.
    public var validationErrors: [String] {
        var errors: [String] = []
        let cls = String(describing: persistentType)
        if tableName == nil || tableName?.isEmpty == true { errors.append("\(cls): missing table name") }
        if javaClassName.isEmpty { errors.append("\(cls): missing Java class name") }
        var seen = Set<String>()
        for f in fields {
            if !seen.insert(f.name).inserted { errors.append("\(cls): duplicate field \(f.name)") }
            if f.name == "valueBranchId" { errors.append("\(cls): valueBranchId is implicit, don't declare it") }
            if f.name.isEmpty || f.name.first!.isUppercase {
                errors.append("\(cls): field name '\(f.name)' must be a Java property name (lowerCamelCase)")
            }
        }
        return errors
    }

    // MARK: - Declaration

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: [ObjectIdentifier: PersistentSchema] = [:]

    /// Declares (and caches) the schema of persistent class `T`. Call it from
    /// `override class var schema`. Fields of persistent superclasses (e.g. the
    /// `attributeId`/`elementId` of `AbstractPersistent`) are inherited automatically.
    ///
    /// - Parameters:
    ///   - javaClass: original fully-qualified Java class name (file compatibility key).
    ///   - table: `@Table(name:)` (no `attribute_` / `ramus_` prefix); nil only for abstract bases.
    ///   - type: `@Table(type:)`, default `.oneToOne`.
    ///   - fields: the annotated getters of *this* class only.
    public static func define<T: Persistent>(_ cls: T.Type, javaClass: String, table: String?,
                                             type: TableType = .oneToOne,
                                             fields: @autoclosure () -> [PersistentFieldSpec<T>]) -> PersistentSchema {
        let key = ObjectIdentifier(cls)
        cacheLock.lock()
        if let s = cache[key] { cacheLock.unlock(); return s }
        cacheLock.unlock()

        var inherited: [PersistentFieldDescriptor] = []
        if let superCls = class_getSuperclass(cls) as? Persistent.Type {
            inherited = superCls.schema.fields
        }
        let own = fields().map { $0.descriptor }
        let ownNames = Set(own.map { $0.name })
        let merged = inherited.filter { !ownNames.contains($0.name) } + own
        let schema = PersistentSchema(persistentType: cls, javaClassName: javaClass, tableName: table,
                                      tableType: type, fields: merged)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let s = cache[key] { return s }
        cache[key] = schema
        return schema
    }
}
