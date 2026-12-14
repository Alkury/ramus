// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.persistent.{PersistentFactory,
// PersistentsPlugin,PersistentsPluginProvider}.
//
// JDBC is gone: the factory only builds/merges table metadata (`PersistentRow`s). Storage of
// rows is the engine's job (phase B).

import Foundation

/// Java `PersistentFactory`: builds `PersistentRow` metadata for every persistent class of
/// the attribute plugins and merges it with metadata loaded from a file (keeping file ids).
open class PersistentFactory {
    /// Table prefix, `"ramus_"` everywhere in practice.
    public var prefix: String
    public let plugins: [AttributePlugin]
    public internal(set) var rows: [PersistentRow] = []

    public init(prefix: String = "ramus_", plugins: [AttributePlugin]) {
        self.prefix = prefix
        self.plugins = plugins
    }

    /// Java table naming: `prefix + "attribute_" + @Table.name`.
    open var tablePrefix: String { prefix + "attribute_" }

    /// Java `reinit()`: (re)derive metadata from the plugins' schemas. Rows/fields already
    /// present (e.g. loaded from `persistents.xml`) keep their ids and status; new ones are
    /// appended with status `.created`.
    open func reinit() {
        for plugin in plugins {
            for type in plugin.persistents {
                check(type.schema, pluginName: plugin.name, typeName: plugin.typeName)
            }
        }
    }

    /// Java `checkClass(...)`.
    open func check(_ schema: PersistentSchema, pluginName: String, typeName: String) {
        let row: PersistentRow
        if let r = self.row(forClassName: schema.javaClassName) {
            row = r
        } else {
            row = PersistentRow()
            rows.append(row)
        }
        row.className = schema.javaClassName
        row.exists = true
        row.pluginName = pluginName
        row.tableName = tablePrefix + (schema.tableName ?? "")
        row.tableType = schema.tableType
        row.typeName = typeName
        row.persistentType = schema.persistentType
        for d in schema.allFields {
            let field: PersistentField
            if let f = row.field(databaseName: d.databaseName) {
                field = f
            } else {
                field = PersistentField()
                row.fields.append(field)
            }
            field.isAutoset = d.isAutoset
            field.fieldId = d.fieldId
            field.isPrimary = d.isPrimary
            if d.defaultValue != nil { field.defaultValue = d.defaultValue }
            field.databaseName = d.databaseName
            field.type = d.type
            field.name = d.name
        }
    }

    /// Replaces the current rows with metadata read from a file (phase-B reader calls this
    /// before `reinit()`), mirroring Java `load()`.
    open func load(_ loaded: [PersistentRow]) {
        rows = loaded
    }

    /// Assigns ids to rows/fields with status `.created` (Java `store()` without SQL).
    open func assignIds() {
        var nextRow = (rows.map { $0.id }.max() ?? 0) + 1
        var nextField = (rows.flatMap { $0.fields }.map { $0.id }.max() ?? 0) + 1
        for row in rows {
            if row.status == .created { row.id = nextRow; nextRow += 1; row.status = .loaded }
            for f in row.fields where f.status == .created {
                f.id = nextField; nextField += 1; f.status = .loaded
            }
        }
    }

    /// Java `rebuild()` == load (done by caller) + reinit + store.
    open func rebuild() {
        reinit()
        assignIds()
    }

    public func row(forClassName name: String) -> PersistentRow? { rows.first { $0.className == name } }

    /// Java `getRowByAttributeType(AttributeType)`.
    public func row(for attributeType: AttributeType) -> PersistentRow? {
        rows.first { $0.pluginName == attributeType.pluginName && $0.typeName == attributeType.typeName }
    }
}

/// Java `PersistentsPlugin`: contributes persistent classes that are not attribute tables
/// (stored through `UniversalPersistentFactory` in Java).
public protocol PersistentsPlugin: AnyObject {
    /// Java `addPersistents(List<Class>, UniversalPersistentFactory)`.
    func persistentTypes() -> [Persistent.Type]
}

/// Java `PersistentsPluginProvider`.
public protocol PersistentsPluginProvider: AnyObject {
    func persistentsPlugins() -> [PersistentsPlugin]
}
