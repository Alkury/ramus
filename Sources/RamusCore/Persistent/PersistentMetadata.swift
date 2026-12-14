// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.persistent.{PersistentStatus,
// PersistentRow,PersistentField,PersistentWrapper,Transaction}.

import Foundation

/// Java `PersistentStatus` constants.
public enum PersistentStatus: Int, Hashable {
    case created = 0
    case loaded = 1
}

/// Java `PersistentField`: one row of `persistent_fields.xml` (column metadata as stored in a
/// file/database). Mutable because ids/status are assigned when rows are stored.
public final class PersistentField {
    public var status: PersistentStatus = .created
    /// `PERSISTENT_FIELD_ID`.
    public var id: Int = 0
    /// `FIELD_DATABASE_NAME`.
    public var databaseName: String = ""
    /// `FIELD_ID` (annotation id).
    public var fieldId: Int = 0
    /// `FIELD_EXISTS`.
    public var exists: Bool = true
    /// `FIELD_TYPE`.
    public var type: PersistentFieldType = .long
    /// `FIELD_AUTOSET`.
    public var isAutoset: Bool = false
    /// `FIELD_PRIMARY`.
    public var isPrimary: Bool = false
    public var defaultValue: String?
    /// `FIELD_NAME` — Java property name (Java `getName()`; it called it className).
    public var name: String = ""

    public init() {}

    public init(_ d: PersistentFieldDescriptor) {
        databaseName = d.databaseName
        fieldId = d.fieldId
        type = d.type
        isAutoset = d.isAutoset
        isPrimary = d.isPrimary
        defaultValue = d.defaultValue
        name = d.name
    }

    public var databaseType: String { type.databaseType }

    /// Java `getSequenceName(tableName)`.
    public func sequenceName(tableName: String) -> String { tableName + "_" + databaseName }
}

/// Java `PersistentRow`: one row of `persistents.xml` (table metadata) with its fields.
public final class PersistentRow {
    public var status: PersistentStatus = .created
    /// `PERSISTENT_ID`.
    public var id: Int = 0
    /// `TABLE_NAME`, with prefix, e.g. `"ramus_attribute_texts"`.
    public var tableName: String = ""
    /// `TABLE_TYPE`.
    public var tableType: TableType = .oneToOne
    /// `CLASS_NAME` — Java class name.
    public var className: String = ""
    /// `PERSISTENT_EXISTS`.
    public var exists: Bool = true
    public var pluginName: String = ""
    public var typeName: String = ""
    public var fields: [PersistentField] = []
    /// The Swift class, when registered (replaces Java's ClassLoader lookup).
    public var persistentType: Persistent.Type?

    public init() {}

    /// Builds metadata from a schema exactly like Java `PersistentFactory.checkClass`.
    /// - Parameter tablePrefix: e.g. `"ramus_attribute_"` for attribute tables.
    public init(schema: PersistentSchema, pluginName: String, typeName: String, tablePrefix: String) {
        className = schema.javaClassName
        tableName = tablePrefix + (schema.tableName ?? "")
        tableType = schema.tableType
        self.pluginName = pluginName
        self.typeName = typeName
        fields = schema.allFields.map(PersistentField.init)
        persistentType = schema.persistentType
    }

    /// Java `getKeyFields()`.
    public var keyFields: [PersistentField] { fields.filter { $0.isPrimary } }
    /// Java `getDataFields()`.
    public var dataFields: [PersistentField] { fields.filter { !$0.isPrimary } }

    /// Java `getFieldById(int)`; nil instead of RuntimeException.
    public func field(byId fieldId: Int) -> PersistentField? { fields.first { $0.fieldId == fieldId } }
    public func field(databaseName: String) -> PersistentField? { fields.first { $0.databaseName == databaseName } }
}

/// Java `PersistentWrapper`: name-based field access for a persistent class. In Swift it is a
/// thin view over `PersistentSchema` (no reflection).
public struct PersistentWrapper {
    public let persistentType: Persistent.Type
    public var schema: PersistentSchema { persistentType.schema }

    public init(_ type: Persistent.Type) { persistentType = type }

    /// Java `getFields()`: declared field names, sorted (no `valueBranchId`).
    public var fields: [String] { schema.fields.map { $0.name } }
    /// Java `getDatabaseFields()`.
    public var databaseFields: [String] { schema.fields.map { $0.databaseName } }

    public func getField(_ p: Persistent, _ name: String) -> PersistentValue { p.value(forField: name) }
    public func setField(_ p: Persistent, _ name: String, _ value: PersistentValue) { p.setValue(value, forField: name) }

    /// Java `getAnnotationType(field)`; nil == Java -1.
    public func annotationType(of field: String) -> PersistentFieldType? { schema.field(named: field)?.type }

    public static func toDatabaseField(_ name: String) -> String { PersistentFieldDescriptor.databaseName(for: name) }

    /// Creates a new instance (Java `clazz.newInstance()`).
    public func newInstance() -> Persistent { persistentType.init() }
}

/// Java `Transaction`: a batch of persistent changes for one (element, attribute) cell.
/// Reference type because Java code fills the lists in place.
public final class Transaction {
    public var save: [Persistent] = []
    public var update: [Persistent] = []
    public var delete: [Persistent] = []
    /// Old values matching `update` index-by-index (Java transient `oldUpdate`).
    public var oldUpdate: [Persistent] = []
    /// Java `isRemoveBranchInfo/setRemoveBranchInfo`.
    public var removeBranchInfo: Bool = false

    public init(save: [Persistent] = [], update: [Persistent] = [], delete: [Persistent] = []) {
        self.save = save
        self.update = update
        self.delete = delete
    }

    public var isEmpty: Bool { save.isEmpty && update.isEmpty && delete.isEmpty }
}

/// Maps Java class names / table names to Swift persistent classes. Replaces Java's
/// `Class.forName(row.getClassName())`. One registry per `PluginFactory`
/// (`pluginFactory.persistentRegistry`), filled from every `AttributePlugin.persistents`.
public final class PersistentRegistry {
    public private(set) var types: [Persistent.Type] = []
    private var byJavaClass: [String: Persistent.Type] = [:]

    public init(_ types: [Persistent.Type] = []) {
        for t in types { register(t) }
    }

    /// Registers a persistent class. Traps (precondition) when its schema is invalid or a
    /// *different* Swift class already claimed the same Java class name — both are
    /// programming errors you should see in unit tests.
    public func register(_ type: Persistent.Type) {
        let schema = type.schema
        precondition(schema.persistentType == type,
                     "\(type) does not override `class var schema` (got schema of \(schema.persistentType))")
        let errors = schema.validationErrors
        precondition(errors.isEmpty, errors.joined(separator: "; "))
        if let existing = byJavaClass[schema.javaClassName] {
            precondition(existing == type, "Java class \(schema.javaClassName) registered by both \(existing) and \(type)")
            return
        }
        byJavaClass[schema.javaClassName] = type
        types.append(type)
    }

    /// Lookup by `persistents.CLASS_NAME`.
    public func type(forJavaClass name: String) -> Persistent.Type? { byJavaClass[name] }

    /// Lookup by unprefixed `@Table(name:)`.
    public func type(forTable name: String) -> Persistent.Type? {
        types.first { $0.schema.tableName == name }
    }
}
