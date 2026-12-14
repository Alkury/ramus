// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.impl.{AbstractIEngine,IEngineImpl}.
//
// Every method ports the SQL that Java's IEngineImpl issued against H2 onto `SQLDatabase`
// (same tables, same columns, same branch/valueBranchId rules, same ordering).

import Foundation

/// Java `AbstractIEngine` + `IEngineImpl`: in-memory storage of qualifiers, attributes,
/// elements, persistent rows, streams, sequences, formulas and branches.
open class IEngineImpl: IEngine {
    public let id: Int
    public let pluginFactory: PluginFactory
    /// Java `getAccessor()`: an `IntegrityAccessorSuit` holding a `PlugableEngineAccessor`
    /// over a `LocalAccessor` (as Java builds it).
    public let accessor: IntegrityAccessorSuit
    public let prefix: String
    /// The table store (Java: the H2 connection behind `JDBCTemplate`).
    public let database = SQLDatabase()
    /// Java `getPersistentFactory()`.
    public let persistentFactory: PersistentFactory
    private var metadata: [ObjectIdentifier: PersistentRow] = [:]
    private var activeBranchIdStorage = -1
    /// Streams of an engine without a backing file (FileIEngineImpl overrides).
    private var memoryStreams: [String: Data] = [:]

    /// Hook for formula dependency extraction (Java used `com.ramussoft.eval.Eval` inside
    /// `setCalculateInfo`). RamusEval installs it; returns the `(elementId, attributeId)` cells a
    /// formula reads. Without it formulas are stored without dependences.
    nonisolated(unsafe) public static var formulaDependencyResolver: ((String) -> [(elementId: Int, attributeId: Int)])?

    /// Java `IEngineImpl(int id, JDBCTemplate, String prefix, PluginFactory)` (no JDBC).
    public init(id: Int, prefix: String = "ramus_", pluginFactory: PluginFactory) {
        self.id = id
        self.prefix = prefix
        self.pluginFactory = pluginFactory
        self.accessor = IntegrityAccessorSuit()
        self.persistentFactory = PersistentFactory(prefix: prefix, plugins: pluginFactory.attributePlugins)
        createCoreTables()
        let local = EngineLocalAccessor(engine: self)
        accessor.addAccessRules(PlugableEngineAccessor(engine: self, delegate: local, pluginFactory: pluginFactory))
        persistentFactory.rebuild()
        for row in persistentFactory.rows { createPersistentTable(row) }
        applyElementListFix()
        initStartBranch()
        for p in pluginFactory.plugins {
            for s in p.sequences where !database.hasSequence(prefix + s) { database.createSequence(prefix + s, start: 1) }
        }
    }

    // MARK: - schema

    private func t(_ name: String) -> SQLTable { database.table(prefix + name)! }

    private func createCoreTables() {
        let maxInt = SQLValue.int(Int(Int32.max))
        func c(_ n: String, _ t: SQLType, _ d: SQLValue = .null) -> SQLColumn { SQLColumn(n, t, default: d) }
        database.createTable(prefix + "persistents", [
            c("PERSISTENT_ID", .bigint), c("TABLE_NAME", .char), c("TABLE_TYPE", .integer), c("CLASS_NAME", .char),
            c("PLUGIN_NAME", .char), c("TYPE_NAME", .char), c("PERSISTENT_EXISTS", .boolean, .bool(true)),
        ], primaryKey: ["PERSISTENT_ID"])
        database.createTable(prefix + "persistent_fields", [
            c("PERSISTENT_FIELD_ID", .bigint), c("PERSISTENT_ID", .bigint), c("FIELD_NAME", .char),
            c("FIELD_DATABASE_NAME", .char), c("FIELD_ID", .integer), c("FIELD_EXISTS", .boolean, .bool(true)),
            c("FIELD_TYPE", .integer), c("FIELD_AUTOSET", .boolean), c("FIELD_PRIMARY", .boolean),
        ], primaryKey: ["PERSISTENT_FIELD_ID"])
        database.createTable(prefix + "application_preferencies", [c("OPTION_KEY", .char), c("OPTION_VALUE", .char)],
                             primaryKey: ["OPTION_KEY"])
        database.createTable(prefix + "qualifiers", [
            c("QUALIFIER_ID", .bigint), c("QUALIFIER_NAME", .clob), c("QUALIFIER_SYSTEM", .boolean, .bool(false)),
            c("ATTRIBUTE_FOR_NAME", .bigint), c("CREATED_BRANCH_ID", .bigint, .int(0)), c("REMOVED_BRANCH_ID", .bigint, maxInt),
        ], primaryKey: ["QUALIFIER_ID"])
        database.createTable(prefix + "elements", [
            c("ELEMENT_ID", .bigint), c("ELEMENT_NAME", .clob), c("QUALIFIER_ID", .bigint),
            c("CREATED_BRANCH_ID", .bigint, .int(0)), c("REMOVED_BRANCH_ID", .bigint, maxInt),
        ], primaryKey: ["ELEMENT_ID"])
        database.createTable(prefix + "attributes", [
            c("ATTRIBUTE_ID", .bigint), c("ATTRIBUTE_NAME", .clob), c("ATTRIBUTE_TYPE_PLUGIN_NAME", .char),
            c("ATTRIBUTE_TYPE_NAME", .char), c("ATTRIBUTE_TYPE_COMPARABLE", .boolean), c("ATTRIBUTE_SYSTEM", .boolean),
            c("CREATED_BRANCH_ID", .bigint, .int(0)), c("REMOVED_BRANCH_ID", .bigint, maxInt),
        ], primaryKey: ["ATTRIBUTE_ID"])
        database.createTable(prefix + "qualifiers_attributes", [
            c("QUALIFIER_ID", .bigint), c("ATTRIBUTE_ID", .bigint), c("ATTRIBUTE_SYSTEM", .boolean),
            c("ATTRIBUTE_POSITION", .bigint), c("CREATED_BRANCH_ID", .bigint, .int(0)),
        ])
        database.createTable(prefix + "streams", [
            c("STREAM_ID", .clob), c("CREATED_BRANCH_ID", .bigint, .int(0)), c("REMOVED_BRANCH_ID", .bigint, maxInt),
        ])
        database.createTable(prefix + "formulas", [
            c("ELEMENT_ID", .bigint), c("ATTRIBUTE_ID", .bigint), c("AUTORECALCULATE", .boolean), c("FORMULA", .clob),
        ], primaryKey: ["ELEMENT_ID", "ATTRIBUTE_ID"])
        database.createTable(prefix + "formula_dependences", [
            c("SOURCE_ELEMENT_ID", .bigint), c("SOURCE_ATTRIBUTE_ID", .bigint), c("ELEMENT_ID", .bigint), c("ATTRIBUTE_ID", .bigint),
        ], primaryKey: ["SOURCE_ELEMENT_ID", "SOURCE_ATTRIBUTE_ID", "ELEMENT_ID", "ATTRIBUTE_ID"])
        database.createTable(prefix + "branches", [
            c("BRANCH_ID", .bigint), c("CREATION_USER", .clob), c("REASON", .clob), c("BRANCH_TYPE", .integer, .int(0)),
            c("MODULE_NAME", .clob), c("CREATION_TIME", .timestamp),
        ], primaryKey: ["BRANCH_ID"])
        for n in ["attributes_data_metadata", "formulas_data_metadata", "formula_dependences_data_metadata"] {
            database.createTable(prefix + n, [c("ELEMENT_ID", .bigint), c("ATTRIBUTE_ID", .bigint), c("BRANCH_ID", .bigint)],
                                 primaryKey: ["ELEMENT_ID", "ATTRIBUTE_ID", "BRANCH_ID"])
        }
        database.createTable(prefix + "attributes_history", [
            c("ATTRIBUTE_ID", .bigint), c("ATTRIBUTE_NAME", .clob), c("CREATED_BRANCH_ID", .bigint), c("REMOVED_BRANCH_ID", .bigint, maxInt),
        ])
        database.createTable(prefix + "qualifiers_history", [
            c("QUALIFIER_ID", .bigint), c("QUALIFIER_NAME", .clob), c("ATTRIBUTE_FOR_NAME", .bigint), c("CREATED_BRANCH_ID", .bigint),
        ])
        for n in ["qualifiers", "elements", "attributes"] { database.createSequence(prefix + n + "_sequence") }
    }

    /// Creates the table of a persistent row (Java `PersistentFactory.store` + `getAlterTableCommand`).
    public func createPersistentTable(_ row: PersistentRow) {
        if let p = row.persistentType { metadata[ObjectIdentifier(p)] = row }
        guard database.table(row.tableName) == nil else { return }
        let cols = row.fields.map { f -> SQLColumn in
            var d = SQLValue.null
            if let dv = f.defaultValue, let i = Int(dv) { d = .int(i) }
            return SQLColumn(f.databaseName, SQLType(f.type), default: d)
        }
        database.createTable(row.tableName, cols, primaryKey: row.fields.filter { $0.isPrimary }.map { $0.databaseName })
        for f in row.fields where f.type == .id {
            database.createSequence(f.sequenceName(tableName: row.tableName), start: 1)
        }
    }

    /// Java `elist-fix.sql`.
    private func applyElementListFix() {
        guard let tbl = database.table(prefix + "attribute_element_lists") else { return }
        tbl.addColumn(SQLColumn("REMOVED_BRANCH_ID", .bigint, default: .int(Int(Int32.max))))
        tbl.primaryKey = []
    }

    /// Java `initStartBranch`.
    open func initStartBranch() {
        if t("branches").select(where: [("BRANCH_ID", .int(0))]).isEmpty {
            t("branches").insert(["BRANCH_ID": .int(0), "CREATION_USER": .text("admin"), "REASON": .text("initial"),
                                  "BRANCH_TYPE": .int(0), "MODULE_NAME": .text("core"), "CREATION_TIME": .date(Date())])
        }
    }

    /// Metadata row of a registered persistent class.
    public func persistentRow(for type: Persistent.Type) -> PersistentRow? { metadata[ObjectIdentifier(type)] }

    /// Java `setSequenceValue(String, long)`: DROP + CREATE SEQUENCE ... START value.
    public func setSequenceValue(_ sequence: String, value: Int) {
        database.createSequence(prefix + sequence, start: value)
    }

    /// Unlabelled spelling used by `ProjectReaderEngine` (Format module).
    public func setSequenceValue(_ sequence: String, _ value: Int) {
        setSequenceValue(sequence, value: value)
    }

    /// Java `setElementName(long, String)`.
    public func setElementName(elementId: Int, name: String) {
        let tb = t("elements")
        tb.update(tb.select(where: [("ELEMENT_ID", .int(elementId))]), ["ELEMENT_NAME": .text(name)])
    }

    /// Java `clear()`.
    public func clear() {
        accessor.clearAccessors()
        pluginFactory.clear()
    }

    // MARK: - branches

    /// Java `getActiveBranchId()`.
    public var activeBranchId: Int { activeBranchIdStorage == -1 ? mainBranch() : activeBranchIdStorage }

    /// Java `setActiveBranchId(long)`.
    public func setActiveBranchId(_ id: Int) {
        activeBranchIdStorage = id == mainBranch() ? -1 : id
    }

    /// `SELECT MAX(branch_id) FROM branches WHERE branch_type=0`.
    private func mainBranch() -> Int {
        let tb = t("branches")
        var m: Int?
        for id in tb.select(where: [("BRANCH_TYPE", .int(0))]) {
            if let b = tb.value(id, "BRANCH_ID").int { m = max(m ?? b, b) }
        }
        return m ?? 0
    }

    /// Java `isBranchLeaf()`.
    open func isBranchLeaf() -> Bool {
        if activeBranchIdStorage == -1 { return true }
        let a = activeBranchIdStorage
        return t("branches").select(filter: { ($0[0].int ?? 0) > a }).count <= 1
    }

    open var activeBranch: Int { activeBranchId }

    open func setActiveBranch(_ branchId: Int) { setActiveBranchId(branchId) }

    @discardableResult
    open func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        let tb = t("branches")
        let maxId = tb.rowIds().compactMap { tb.value($0, "BRANCH_ID").int }.max() ?? 0
        createBranch(parent: parent, branchId: maxId + 1, reason: reason, type: type, module: module)
        return activeBranch
    }

    open func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        precondition(reason != nil, "Reason is null")
        t("branches").insert(["BRANCH_ID": .int(branchId), "CREATION_USER": .text("admin"), "REASON": .text(reason!),
                              "BRANCH_TYPE": .int(type), "MODULE_NAME": module.map { .text($0) } ?? .null,
                              "CREATION_TIME": .date(Date())])
        setActiveBranch(branchId)
    }

    open func deleteBranch(_ branchId: Int) {
        let tb = t("branches")
        tb.delete(tb.select(where: [("BRANCH_ID", .int(branchId))]))
    }

    /// Java `loadBranches()`.
    open func loadBranches() -> [Branch] {
        let tb = t("branches")
        return tb.rowIds().map { id in
            let r = tb.rowDict(id)
            let b = Branch(branchId: r["BRANCH_ID"]?.int ?? 0, reason: r["REASON"]?.string,
                           type: r["BRANCH_TYPE"]?.int ?? 0, module: r["MODULE_NAME"]?.string)
            b.user = r["CREATION_USER"]?.string
            b.creationTime = r["CREATION_TIME"]?.date ?? Date(timeIntervalSince1970: 0)
            return b
        }
    }

    open func rootBranch() -> Branch {
        let data = loadBranches()
        var hash: [Int: Branch] = [:]
        for b in data { hash[b.branchId] = b }
        var root: Branch?
        for b in data {
            if b.branchId == 0 && b.parentBranchId == 0 { root = b }
            if b.branchId != 0 { hash[b.parentBranchId]?.children.append(b) }
        }
        return root ?? Branch()
    }

    open func updateBranch(_ branch: Branch) {
        let tb = t("branches")
        tb.update(tb.select(where: [("BRANCH_ID", .int(branch.branchId))]), ["REASON": branch.reason.map { .text($0) } ?? .null])
    }

    // MARK: - helpers

    /// Java `throwExaptionIfNotCan`: Swift logs and the operation is skipped.
    private func check(_ can: Bool, _ text: String) -> Bool {
        if !can { FileHandle.standardError.write(Data("RamusCore: \(text)\n".utf8)) }
        return can
    }

    private func nextId(_ sequence: String, table: String, column: String) -> Int {
        var id = database.nextValue(prefix + sequence)
        let tb = t(table)
        let maxId = tb.rowIds().compactMap { tb.value($0, column).int }.max() ?? 0
        while maxId >= id { id = database.nextValue(prefix + sequence) }
        return id
    }

    /// `SELECT MAX(branch_id) FROM attributes_data_metadata WHERE branch_id<=? AND element_id=? AND attribute_id=?`.
    private func dataBranch(elementId: Int, attributeId: Int, upTo branch: Int) -> Int? {
        let tb = t("attributes_data_metadata")
        var m: Int?
        for id in tb.select(where: [("ELEMENT_ID", .int(elementId)), ("ATTRIBUTE_ID", .int(attributeId))]) {
            if let b = tb.value(id, "BRANCH_ID").int, b <= branch { m = max(m ?? b, b) }
        }
        return m
    }

    /// The `ELEMENT_TEXT_NAME` sub-select of Java's element queries.
    private func elementName(elementId: Int, nameAttribute attr: Int, branch: Int) -> String? {
        guard let texts = database.table(prefix + "attribute_texts") else { return nil }
        let db = dataBranch(elementId: elementId, attributeId: attr, upTo: branch)
        for id in texts.select(where: [("ELEMENT_ID", .int(elementId)), ("ATTRIBUTE_ID", .int(attr))]) {
            let vb = texts.value(id, "VALUE_BRANCH_ID").int ?? 0
            if let d = db {
                if vb == d { return texts.value(id, "VALUE").string }
            } else if vb == 0 {
                return texts.value(id, "VALUE").string
            }
        }
        return nil
    }

    private func alive(_ r: [String: SQLValue], _ branch: Int, checkCreated: Bool = true) -> Bool {
        (r["REMOVED_BRANCH_ID"]?.int ?? Int.max) > branch && (!checkCreated || (r["CREATED_BRANCH_ID"]?.int ?? 0) <= branch)
    }

    /// Converts a Swift value (JDBC parameter) to a cell value.
    public static func sqlValue(_ any: Any?) -> SQLValue {
        guard let any = any else { return .null }
        switch any {
        case let v as SQLValue: return v
        case let v as PersistentValue:
            switch v {
            case .null: return .null
            case .int(let i): return .int(i)
            case .double(let d): return .double(d)
            case .text(let s): return .text(s)
            case .date(let d): return .date(d)
            case .binary(let b): return .bytes(b)
            }
        case let v as Int: return .int(v)
        case let v as Int64: return .int(Int(v))
        case let v as Int32: return .int(Int(v))
        case let v as Bool: return .bool(v)
        case let v as Double: return .double(v)
        case let v as Float: return .double(Double(v))
        case let v as String: return .text(v)
        case let v as Date: return .date(v)
        case let v as Data: return .bytes(v)
        default:
            let m = Mirror(reflecting: any)
            if m.displayStyle == .optional { return m.children.first.map { sqlValue($0.value) } ?? .null }
            return .text("\(any)")
        }
    }

    /// Converts a cell value to a persistent field value.
    public static func persistentValue(_ v: SQLValue) -> PersistentValue {
        switch v {
        case .null: return .null
        case .int(let i): return .int(i)
        case .double(let d): return .double(d)
        case .text(let s): return .text(s)
        case .bool(let b): return .int(b ? 1 : 0)
        case .date(let d): return .date(d)
        case .bytes(let b): return .binary(b)
        }
    }

    /// Java `PersistentWrapper.setDatabaseField` for every field of the row.
    private func makePersistent(_ type: Persistent.Type, row: PersistentRow, table: SQLTable, id: Int) -> Persistent {
        let p = type.init()
        for f in row.fields {
            p.setValue(IEngineImpl.persistentValue(table.value(id, f.databaseName)), forField: f.name)
        }
        return p
    }

    private func attributeFrom(_ r: [String: SQLValue], branch: Int) -> Attribute {
        let a = Attribute(id: r["ATTRIBUTE_ID"]?.int ?? 0)
        a.name = r["ATTRIBUTE_NAME"]?.string ?? ""
        a.isSystem = r["ATTRIBUTE_SYSTEM"]?.bool ?? false
        if let pn = r["ATTRIBUTE_TYPE_PLUGIN_NAME"]?.string {
            let raw = AttributeType(pluginName: pn.trimmingCharacters(in: .whitespaces),
                                    typeName: (r["ATTRIBUTE_TYPE_NAME"]?.string ?? "").trimmingCharacters(in: .whitespaces),
                                    isComparable: r["ATTRIBUTE_TYPE_COMPARABLE"]?.bool ?? false)
            a.attributeType = findType(pluginName: raw.pluginName, typeName: raw.typeName) ?? raw
        }
        let h = t("attributes_history")
        let ids = h.select(where: [("ATTRIBUTE_ID", .int(a.id))])
        if let m = ids.compactMap({ h.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= branch }).max(),
           let hid = ids.first(where: { h.value($0, "CREATED_BRANCH_ID").int == m }) {
            a.name = h.value(hid, "ATTRIBUTE_NAME").string ?? ""
        }
        return a
    }

    /// Java `findType(String, String)`.
    public func findType(pluginName: String, typeName: String) -> AttributeType? {
        for t in attributeTypes() + systemAttributeTypes() where t.typeName == typeName && t.pluginName == pluginName { return t }
        return nil
    }

    private func qualifierFrom(_ r: [String: SQLValue], branch: Int) -> Qualifier {
        let q = Qualifier(id: r["QUALIFIER_ID"]?.int ?? 0)
        q.name = r["QUALIFIER_NAME"]?.string ?? ""
        q.attributeForName = r["ATTRIBUTE_FOR_NAME"]?.int ?? 0   // rs.getLong(NULL) == 0
        q.isSystem = r["QUALIFIER_SYSTEM"]?.bool ?? false
        var branch1 = 0
        let h = t("qualifiers_history")
        let ids = h.select(where: [("QUALIFIER_ID", .int(q.id))])
        if let m = ids.compactMap({ h.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= branch }).max(),
           let hid = ids.first(where: { h.value($0, "CREATED_BRANCH_ID").int == m }) {
            branch1 = m
            q.name = h.value(hid, "QUALIFIER_NAME").string ?? ""
            q.attributeForName = h.value(hid, "ATTRIBUTE_FOR_NAME").int ?? 0
        }
        q.attributes = loadAttributes(system: false, qualifierId: q.id, branch: branch1)
        q.systemAttributes = loadAttributes(system: true, qualifierId: q.id, branch: branch1)
        return q
    }

    /// Java `loadAttributes(List, boolean, long, long)` (attributes that no longer exist are
    /// skipped; Java added `null`).
    private func loadAttributes(system: Bool, qualifierId: Int, branch: Int) -> [Attribute] {
        let tb = t("qualifiers_attributes")
        let ids = tb.select(where: [("ATTRIBUTE_SYSTEM", .bool(system)), ("QUALIFIER_ID", .int(qualifierId))])
        guard let m = ids.compactMap({ tb.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= branch }).max() else { return [] }
        let chosen = ids.filter { tb.value($0, "CREATED_BRANCH_ID").int == m }
        return sortedBy(chosen, table: tb, column: "ATTRIBUTE_POSITION")
            .compactMap { attribute(withId: tb.value($0, "ATTRIBUTE_ID").int ?? -1) }
    }

    private func sortedBy(_ ids: [Int], table: SQLTable, column: String) -> [Int] {
        ids.enumerated().sorted { a, b in
            let c = SQLValue.compare(table.value(a.element, column), table.value(b.element, column))
            return c != 0 ? c < 0 : a.offset < b.offset
        }.map { $0.element }
    }

    // MARK: - attributes

    open func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type, system: false) }
    open func createSystemAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type, system: true) }
    open func createAttribute(id: Int, type: AttributeType) -> Attribute { createAttribute(id: id, type: type, system: false) }

    /// Java `createAttribute(long, AttributeType, boolean)`.
    open func createAttribute(id attributeId: Int, type: AttributeType, system: Bool) -> Attribute {
        _ = check(accessor.canCreateAttribute(), "Can not create attribute.")
        var aid = attributeId
        if aid == -1 { aid = nextId("attributes_sequence", table: "attributes", column: "ATTRIBUTE_ID") }
        let attribute = Attribute(id: aid, name: "", attributeType: type, isSystem: system)
        let branch = activeBranchId
        let tb = t("attributes")
        let existing = tb.select(where: [("ATTRIBUTE_ID", .int(aid)), ("REMOVED_BRANCH_ID", .int(branch))])
        var values: [String: SQLValue] = ["ATTRIBUTE_NAME": .text(""), "ATTRIBUTE_SYSTEM": .bool(system),
                                          "ATTRIBUTE_TYPE_PLUGIN_NAME": .text(type.pluginName),
                                          "ATTRIBUTE_TYPE_NAME": .text(type.typeName),
                                          "ATTRIBUTE_TYPE_COMPARABLE": .bool(type.isComparable)]
        if !existing.isEmpty {
            values["REMOVED_BRANCH_ID"] = .int(Int(Int32.max))
            tb.update(existing, values)
        } else {
            values["ATTRIBUTE_ID"] = .int(aid)
            values["CREATED_BRANCH_ID"] = .int(branch)
            tb.insert(values)
        }
        return attribute
    }

    open func attribute(withId id: Int) -> Attribute? {
        let branch = activeBranchId
        let tb = t("attributes")
        for rid in tb.select(where: [("ATTRIBUTE_ID", .int(id))]) {
            let r = tb.rowDict(rid)
            if alive(r, branch) { return attributeFrom(r, branch: branch) }
        }
        return nil
    }

    open func attributes() -> [Attribute] {
        let branch = activeBranchId
        let tb = t("attributes")
        let ids = tb.select(where: [("ATTRIBUTE_SYSTEM", .bool(false))]).filter { alive(tb.rowDict($0), branch) }
        return sortedBy(ids, table: tb, column: "ATTRIBUTE_NAME").map { attributeFrom(tb.rowDict($0), branch: branch) }
    }

    open func systemAttributes() -> [Attribute] {
        let tb = t("attributes")
        let branch = activeBranchId
        return tb.select(where: [("ATTRIBUTE_SYSTEM", .bool(true))]).map { attributeFrom(tb.rowDict($0), branch: branch) }
    }

    private func historyId(table: String, idColumn: String, nameColumn: String, name: String, branch: Int) -> Int? {
        let h = t(table)
        let ids = h.select(where: [(nameColumn, .text(name))])
        guard let m = ids.compactMap({ h.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= branch }).max() else { return nil }
        return ids.first { h.value($0, "CREATED_BRANCH_ID").int == m }.flatMap { h.value($0, idColumn).int }
    }

    open func attribute(named name: String) -> Attribute? {
        let branch = activeBranchId
        let tb = t("attributes")
        var found = tb.select(where: [("ATTRIBUTE_NAME", .text(name)), ("ATTRIBUTE_SYSTEM", .bool(false))])
            .first { (tb.value($0, "REMOVED_BRANCH_ID").int ?? Int.max) > branch }
            .map { attributeFrom(tb.rowDict($0), branch: branch) }
        if let a = found, attribute(withId: a.id)?.name != name { found = nil }
        if branch > 0, let id = historyId(table: "attributes_history", idColumn: "ATTRIBUTE_ID",
                                           nameColumn: "ATTRIBUTE_NAME", name: name, branch: branch) {
            return attribute(withId: id)
        }
        return found
    }

    open func systemAttribute(named name: String) -> Attribute? {
        let tb = t("attributes")
        let branch = activeBranchId
        if let id = tb.select(where: [("ATTRIBUTE_NAME", .text(name)), ("ATTRIBUTE_SYSTEM", .bool(true))]).first {
            return attributeFrom(tb.rowDict(id), branch: branch)
        }
        if branch > 0, let id = historyId(table: "attributes_history", idColumn: "ATTRIBUTE_ID",
                                           nameColumn: "ATTRIBUTE_NAME", name: name, branch: branch) {
            return attribute(withId: id)
        }
        return nil
    }

    open func updateAttribute(_ attribute: Attribute) {
        guard check(accessor.canUpdateAttribute(attribute.id), "Can not update attribute.") else { return }
        let branch = activeBranchId
        if branch == 0 {
            let tb = t("attributes")
            tb.update(tb.select(where: [("ATTRIBUTE_ID", .int(attribute.id))]),
                      ["ATTRIBUTE_NAME": .text(attribute.name),
                       "ATTRIBUTE_TYPE_PLUGIN_NAME": .text(attribute.attributeType.pluginName),
                       "ATTRIBUTE_TYPE_NAME": .text(attribute.attributeType.typeName),
                       "ATTRIBUTE_TYPE_COMPARABLE": .bool(attribute.attributeType.isComparable)])
        } else {
            let h = t("attributes_history")
            let ids = h.select(where: [("ATTRIBUTE_ID", .int(attribute.id)), ("CREATED_BRANCH_ID", .int(branch))])
            if ids.isEmpty {
                h.insert(["ATTRIBUTE_ID": .int(attribute.id), "ATTRIBUTE_NAME": .text(attribute.name), "CREATED_BRANCH_ID": .int(branch)])
            } else {
                h.update(ids, ["ATTRIBUTE_NAME": .text(attribute.name)])
            }
        }
    }

    open func deleteAttribute(id: Int) {
        guard check(accessor.canDeleteAttribute(id), "Can not delete attribute.") else { return }
        executeTransaction(attributePropertyWhatWillBeDeleted(attributeId: id))
        let tb = t("attributes")
        tb.update(tb.select(where: [("ATTRIBUTE_ID", .int(id))]), ["REMOVED_BRANCH_ID": .int(activeBranchId)])
    }

    open func attributeTypes() -> [AttributeType] { pluginFactory.attributeTypes() }
    open func systemAttributeTypes() -> [AttributeType] { pluginFactory.systemAttributeTypes() }

    // MARK: - qualifiers

    open func createQualifier() -> Qualifier { createQualifier(id: -1, system: false) }
    open func createQualifier(id: Int) -> Qualifier { createQualifier(id: id, system: false) }
    open func createSystemQualifier() -> Qualifier { createQualifier(id: -1, system: true) }
    open func createSystemQualifier(id: Int) -> Qualifier { createQualifier(id: id, system: true) }

    /// Java `createQualifier(long, boolean)`.
    open func createQualifier(id qualifierId: Int, system: Bool) -> Qualifier {
        if !system { _ = check(accessor.canCreateQualifier(), "Can not create qualifier.") }
        var qid = qualifierId
        if qid == -1 { qid = nextId("qualifiers_sequence", table: "qualifiers", column: "QUALIFIER_ID") }
        let q = Qualifier(id: qid)
        q.isSystem = system
        let branch = activeBranchId
        let tb = t("qualifiers")
        let existing = tb.select(where: [("QUALIFIER_ID", .int(qid)), ("REMOVED_BRANCH_ID", .int(branch))])
        if existing.isEmpty {
            tb.insert(["QUALIFIER_ID": .int(qid), "QUALIFIER_NAME": .text(""), "QUALIFIER_SYSTEM": .bool(system),
                       "CREATED_BRANCH_ID": .int(branch)])
        } else {
            tb.update(existing, ["REMOVED_BRANCH_ID": .int(Int(Int32.max))])
        }
        return q
    }

    open func qualifier(withId id: Int) -> Qualifier? {
        guard check(accessor.canReadQualifier(id), "Can not get qualifier.") else { return nil }
        let branch = activeBranchId
        let tb = t("qualifiers")
        for rid in tb.select(where: [("QUALIFIER_ID", .int(id))]) {
            let r = tb.rowDict(rid)
            if alive(r, branch) { return qualifierFrom(r, branch: branch) }
        }
        return nil
    }

    /// Java `getQualifiers(boolean)`.
    open func qualifiers(system: Bool) -> [Qualifier] {
        let branch = activeBranchId
        let tb = t("qualifiers")
        let ids = tb.select(where: [("QUALIFIER_SYSTEM", .bool(system))]).filter { alive(tb.rowDict($0), branch) }
        return sortedBy(ids, table: tb, column: "QUALIFIER_NAME")
            .map { qualifierFrom(tb.rowDict($0), branch: branch) }
            .filter { accessor.canReadQualifier($0.id) }
    }

    open func qualifiers() -> [Qualifier] { qualifiers(system: false) }
    open func systemQualifiers() -> [Qualifier] { qualifiers(system: true) }

    private func qualifierByName(_ name: String, system: Bool) -> Qualifier? {
        let branch = activeBranchId
        let tb = t("qualifiers")
        var found = tb.select(where: [("QUALIFIER_NAME", .text(name)), ("QUALIFIER_SYSTEM", .bool(system))])
            .first { alive(tb.rowDict($0), branch) }
            .map { qualifierFrom(tb.rowDict($0), branch: branch) }
        if let q = found, qualifier(withId: q.id)?.name != name { found = nil }
        if branch > 0, let id = historyId(table: "qualifiers_history", idColumn: "QUALIFIER_ID",
                                           nameColumn: "QUALIFIER_NAME", name: name, branch: branch) {
            return qualifier(withId: id)
        }
        guard let res = found, accessor.canReadQualifier(res.id) else { return nil }
        return res
    }

    open func systemQualifier(named name: String) -> Qualifier? { qualifierByName(name, system: true) }
    open func qualifier(named name: String) -> Qualifier? { qualifierByName(name, system: false) }

    open func updateQualifier(_ qualifier: Qualifier) {
        guard check(accessor.canUpdateQualifier(qualifier.id), "Can not update qualifier.") else { return }
        let branch = activeBranchId
        if branch == 0 {
            let tb = t("qualifiers")
            tb.update(tb.select(where: [("QUALIFIER_ID", .int(qualifier.id))]),
                      ["QUALIFIER_NAME": .text(qualifier.name), "ATTRIBUTE_FOR_NAME": .int(qualifier.attributeForName)])
        } else {
            let h = t("qualifiers_history")
            let ids = h.select(where: [("QUALIFIER_ID", .int(qualifier.id)), ("CREATED_BRANCH_ID", .int(branch))])
            if ids.isEmpty {
                h.insert(["QUALIFIER_ID": .int(qualifier.id), "QUALIFIER_NAME": .text(qualifier.name),
                          "ATTRIBUTE_FOR_NAME": .int(qualifier.attributeForName), "CREATED_BRANCH_ID": .int(branch)])
            } else {
                h.update(ids, ["QUALIFIER_NAME": .text(qualifier.name), "ATTRIBUTE_FOR_NAME": .int(qualifier.attributeForName)])
            }
        }
        updateAttributes(qualifier.attributes, system: false, qualifierId: qualifier.id, branch: branch)
        updateAttributes(qualifier.systemAttributes, system: true, qualifierId: qualifier.id, branch: branch)
    }

    private func updateAttributes(_ attributes: [Attribute], system: Bool, qualifierId: Int, branch: Int) {
        let olds = loadAttributes(system: system, qualifierId: qualifierId, branch: branch)
        let elementsTable = t("elements")
        for old in olds where !attributes.contains(old) {
            for tr in attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: old.id).values { executeTransaction(tr) }
            let qElements = Set(elementsTable.select(where: [("QUALIFIER_ID", .int(qualifierId))])
                .compactMap { elementsTable.value($0, "ELEMENT_ID").int })
            let fd = t("formula_dependences")
            fd.delete(fd.select(where: [("SOURCE_ATTRIBUTE_ID", .int(old.id))]) { qElements.contains($0[0].int ?? -1) })
            let f = t("formulas")
            f.delete(f.select(where: [("ATTRIBUTE_ID", .int(old.id))]) { qElements.contains($0[0].int ?? -1) })
        }
        let qa = t("qualifiers_attributes")
        qa.delete(qa.select(where: [("QUALIFIER_ID", .int(qualifierId)), ("ATTRIBUTE_SYSTEM", .bool(system)),
                                    ("CREATED_BRANCH_ID", .int(branch))]))
        for (position, a) in attributes.enumerated() {
            qa.insert(["QUALIFIER_ID": .int(qualifierId), "ATTRIBUTE_ID": .int(a.id), "ATTRIBUTE_SYSTEM": .bool(system),
                       "ATTRIBUTE_POSITION": .int(position), "CREATED_BRANCH_ID": .int(branch)])
        }
    }

    open func deleteQualifier(id: Int) {
        guard check(accessor.canDeleteQualifier(id), "Can not delete qualifier.") else { return }
        let tb = t("qualifiers")
        tb.update(tb.select(where: [("QUALIFIER_ID", .int(id))]), ["REMOVED_BRANCH_ID": .int(activeBranchId)])
    }

    // MARK: - elements

    open func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }

    open func createElement(qualifierId: Int, elementId: Int) -> Element {
        _ = check(accessor.canCreateElement(qualifierId: qualifierId), "Can not create element.")
        var eid = elementId
        if eid == -1 { eid = nextId("elements_sequence", table: "elements", column: "ELEMENT_ID") }
        let element = Element(id: eid, qualifierId: qualifierId, name: "")
        let branch = activeBranchId
        let tb = t("elements")
        let existing = tb.select(where: [("ELEMENT_ID", .int(eid)), ("REMOVED_BRANCH_ID", .int(branch))])
        if existing.isEmpty {
            tb.insert(["ELEMENT_ID": .int(eid), "ELEMENT_NAME": .text(""), "QUALIFIER_ID": .int(qualifierId),
                       "CREATED_BRANCH_ID": .int(branch)])
        } else {
            tb.update(existing, ["REMOVED_BRANCH_ID": .int(Int(Int32.max))])
        }
        return element
    }

    private func elementsOf(qualifierId: Int, branch: Int, filter: ((Int) -> Bool)? = nil) -> [Element] {
        guard let q = qualifier(withId: qualifierId) else { return [] }
        let attr = q.attributeForName
        let tb = t("elements")
        var res: [Element] = []
        for rid in tb.select(where: [("QUALIFIER_ID", .int(qualifierId))]) {
            let r = tb.rowDict(rid)
            guard alive(r, branch), let eid = r["ELEMENT_ID"]?.int else { continue }
            if let f = filter, !f(eid) { continue }
            res.append(Element(id: eid, qualifierId: qualifierId, name: elementName(elementId: eid, nameAttribute: attr, branch: branch)))
        }
        return res.sorted { $0.id < $1.id }
    }

    open func elements(qualifierId: Int) -> [Element] {
        guard check(accessor.canReadQualifier(qualifierId), "Can not get qualifier.") else { return [] }
        return elementsOf(qualifierId: qualifierId, branch: activeBranchId)
    }

    open func element(withId id: Int) -> Element? {
        guard let q = qualifier(withId: qualifierId(forElement: id)) else { return nil }
        let branch = activeBranchId
        let tb = t("elements")
        for rid in tb.select(where: [("ELEMENT_ID", .int(id))]) {
            let r = tb.rowDict(rid)
            guard alive(r, branch) else { continue }
            return Element(id: id, qualifierId: r["QUALIFIER_ID"]?.int ?? -1,
                           name: elementName(elementId: id, nameAttribute: q.attributeForName, branch: branch))
        }
        return nil
    }

    open func element(named name: String, qualifierId: Int) -> Element? {
        guard check(accessor.canReadQualifier(qualifierId), "Can not get element.") else { return nil }
        let branch = activeBranchId
        let qt = t("qualifiers")
        guard let qr = qt.select(where: [("QUALIFIER_ID", .int(qualifierId))]).first,
              let attr = qt.value(qr, "ATTRIBUTE_FOR_NAME").int else { return nil }
        let tb = t("elements")
        for rid in tb.select(where: [("QUALIFIER_ID", .int(qualifierId))]) {
            let r = tb.rowDict(rid)
            guard alive(r, branch), let eid = r["ELEMENT_ID"]?.int else { continue }
            if elementName(elementId: eid, nameAttribute: attr, branch: branch) == name {
                return Element(id: eid, qualifierId: qualifierId, name: name)
            }
        }
        return nil
    }

    open func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        guard let plugin = pluginFactory.attributePlugin(for: attribute.attributeType),
              let cls = plugin.attributePersistents.first,
              let tb = database.table(prefix + "attribute_" + (cls.schema.tableName ?? "")) else { return [] }
        let conditions = findObjects.map { ($0.field ?? "", IEngineImpl.sqlValue($0.object)) }
        let ids = Set(tb.select(where: conditions).compactMap { tb.value($0, "ELEMENT_ID").int })
        return elementsOf(qualifierId: qualifierId, branch: activeBranchId) { ids.contains($0) }
    }

    /// Elements of the qualifier alive in the active branch. (Java's SQL counted every row,
    /// including deleted ones, which disagreed with `CachedEngine` and `elements(qualifierId:)`.)
    open func elementCount(qualifierId: Int) -> Int {
        let tb = t("elements")
        let branch = activeBranchId
        return tb.select(where: [("QUALIFIER_ID", .int(qualifierId))]).filter { alive(tb.rowDict($0), branch) }.count
    }

    open func qualifierId(forElement elementId: Int) -> Int {
        let tb = t("elements")
        guard let id = tb.select(where: [("ELEMENT_ID", .int(elementId))]).first else { return -1 }
        return tb.value(id, "QUALIFIER_ID").int ?? 0
    }

    open func deleteElement(id: Int) {
        guard check(accessor.canDeleteElements([id]), "Can not delete element.") else { return }
        for tr in attributeWhatWillBeDeleted(elementId: id) { executeTransaction(tr) }
        let fd = t("formula_dependences")
        fd.delete(fd.select(where: [("SOURCE_ELEMENT_ID", .int(id))]))
        let f = t("formulas")
        f.delete(f.select(where: [("ELEMENT_ID", .int(id))]))
        let tb = t("elements")
        tb.update(tb.select(where: [("ELEMENT_ID", .int(id))]), ["REMOVED_BRANCH_ID": .int(activeBranchId)])
    }

    open func setElementQualifier(elementId: Int, qualifierId: Int) {
        guard check(accessor.canDeleteElements([elementId]) && accessor.canCreateElement(qualifierId: qualifierId),
                    "Can not update element's qualifier."),
              let element = element(withId: elementId),
              let current = qualifier(withId: element.qualifierId),
              let newQualifier = qualifier(withId: qualifierId) else { return }
        let attrs = current.attributes.filter { !newQualifier.attributes.contains($0) }
            + current.systemAttributes.filter { !newQualifier.systemAttributes.contains($0) }
        for tr in attributesWhatWillBeDeleted(elementId: elementId, attributes: attrs) { executeTransaction(tr) }
        let tb = t("elements")
        tb.update(tb.select(where: [("ELEMENT_ID", .int(elementId))]), ["QUALIFIER_ID": .int(qualifierId)])
    }

    // MARK: - persistent data

    private struct Query {
        var fields: [String] = []
        var values: [SQLValue] = []
        var conditions: [(String, SQLValue)] { Array(zip(fields, values)) }
    }

    private func attributeQuery(plugin: AttributePlugin, row: PersistentRow, attributeId: Int, elementId: Int) -> Query {
        var params: [Any] = []
        var fields: [String] = []
        plugin.fillAttributeQuery(row: row, attributeId: attributeId, elementId: elementId, params: &params,
                                  paramFields: &fields, engine: self)
        return Query(fields: fields, values: params.map { IEngineImpl.sqlValue($0) })
    }

    private func isElementList(_ t: AttributeType) -> Bool { t.typeName == "ElementList" && t.pluginName == "Core" }

    private func readRows(_ type: Persistent.Type, _ row: PersistentRow, _ q: Query,
                          filter: (([String: SQLValue]) -> Bool)? = nil) -> [Persistent] {
        guard let tb = database.table(row.tableName) else { return [] }
        var ids = tb.select(where: q.conditions)
        if let f = filter { ids = ids.filter { f(tb.rowDict($0)) } }
        return ids.map { makePersistent(type, row: row, table: tb, id: $0) }
    }

    /// Java `getEListFixed`.
    private func elementListRows(_ type: Persistent.Type, _ row: PersistentRow, _ q: Query, branch: Int) -> [[Persistent]] {
        [readRows(type, row, q) { r in
            (r["VALUE_BRANCH_ID"]?.int ?? 0) <= branch && ((r["REMOVED_BRANCH_ID"]?.int).map { $0 > branch } ?? true)
        }]
    }

    private func persistentClasses(_ plugin: AttributePlugin, elementId: Int) -> [Persistent.Type] {
        elementId >= 0 ? plugin.attributePersistents : plugin.attributePropertyPersistents
    }

    open func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        guard check(accessor.canReadElement(elementId, attributeId: attributeId), "Can not get attribute."),
              let attribute = attribute(withId: attributeId),
              let plugin = pluginFactory.attributePlugin(for: attribute.attributeType) else { return [] }
        var lists: [[Persistent]] = []
        for cls in persistentClasses(plugin, elementId: elementId) {
            guard let row = persistentRow(for: cls) else { lists.append([]); continue }
            var q = attributeQuery(plugin: plugin, row: row, attributeId: attributeId, elementId: elementId)
            if elementId >= 0 && isElementList(attribute.attributeType) {
                return elementListRows(cls, row, q, branch: activeBranchId)
            }
            let b = dataBranch(elementId: elementId, attributeId: attributeId, upTo: activeBranchId) ?? 0
            q.fields.append("value_branch_id")
            q.values.append(.int(b))
            lists.append(readRows(cls, row, q))
        }
        return lists
    }

    open func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        guard check(accessor.canReadElement(elementId, attributeId: attributeId), "Can not get attribute."),
              let attribute = attribute(withId: attributeId),
              let plugin = pluginFactory.attributePlugin(for: attribute.attributeType) else { return [] }
        var lists: [[Persistent]] = []
        for cls in persistentClasses(plugin, elementId: elementId) {
            guard let row = persistentRow(for: cls) else { lists.append([]); continue }
            var q = attributeQuery(plugin: plugin, row: row, attributeId: attributeId, elementId: elementId)
            if elementId >= 0 && isElementList(attribute.attributeType) {
                return elementListRows(cls, row, q, branch: activeBranchId)
            }
            q.fields.append("value_branch_id")
            q.values.append(.int(branchId))
            lists.append(readRows(cls, row, q))
        }
        return lists
    }

    open func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        for a in attributeIds {
            guard check(accessor.canReadAttribute(qualifierId: qualifierId, attributeId: a), "Can not get attribute for qualifier.")
            else { return [:] }
        }
        let elements = elements(qualifierId: qualifierId)
        let plugins = attributeIds.map { attribute(withId: $0).flatMap { pluginFactory.attributePlugin(for: $0.attributeType) } }
        let counts = plugins.map { $0?.attributePersistents.count ?? 0 }
        var values: [Int: [[[Persistent]]]] = [:]
        func lists(_ id: Int) -> [[[Persistent]]] { values[id] ?? counts.map { Array(repeating: [], count: $0) } }
        let branch = activeBranchId
        for (ai, attributeId) in attributeIds.enumerated() {
            guard let plugin = plugins[ai] else { continue }
            for (li, cls) in plugin.attributePersistents.enumerated() {
                guard let row = persistentRow(for: cls), let tb = database.table(row.tableName),
                      let elementField = row.fields.first(where: { $0.isAutoset && $0.type == .element }) else { continue }
                let q = attributeQuery(plugin: plugin, row: row, attributeId: attributeId, elementId: -1)
                var cache: [Int: Int?] = [:]
                var conditions = q.conditions
                if !conditions.contains(where: { $0.0.uppercased() == "ATTRIBUTE_ID" }) {
                    conditions.append(("ATTRIBUTE_ID", .int(attributeId)))
                }
                for rid in tb.select(where: conditions) {
                    let eid = tb.value(rid, elementField.databaseName).int ?? -1
                    let db: Int?
                    if let c = cache[eid] { db = c } else {
                        db = dataBranch(elementId: eid, attributeId: attributeId, upTo: branch)
                        cache[eid] = db
                    }
                    let vb = tb.value(rid, "VALUE_BRANCH_ID").int ?? 0
                    guard db.map({ vb == $0 }) ?? (vb == 0) else { continue }
                    var l = lists(eid)
                    l[ai][li].append(makePersistent(cls, row: row, table: tb, id: rid))
                    values[eid] = l
                }
            }
        }
        var result: [Element: [[[Persistent]]]] = [:]
        for e in elements { result[e] = lists(e.id) }
        return result
    }

    /// Java `process(long, long, Persistent)`: fills autoset columns, draws `@Id` values.
    private func process(_ list: [Persistent], elementId: Int, attributeId: Int) {
        for p in list {
            guard let row = persistentRow(for: type(of: p)) else { continue }
            for f in row.fields where f.isAutoset {
                switch f.type {
                case .element: p.setValue(.int(elementId), forField: f.name)
                case .attribute: p.setValue(.int(attributeId), forField: f.name)
                case .id:
                    if (p.value(forField: f.name).intValue ?? 0) <= 0 {
                        p.setValue(.int(database.nextValue(f.sequenceName(tableName: row.tableName))), forField: f.name)
                    }
                default: break
                }
            }
        }
    }

    @discardableResult
    open func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        if elementId >= 0 {
            guard let q = qualifier(withId: qualifierId(forElement: elementId)) else {
                _ = check(false, "WARNING: Can not set attribute for not existing element")
                return false
            }
            guard q.attributes.contains(where: { $0.id == attributeId }) || q.systemAttributes.contains(where: { $0.id == attributeId })
            else {
                _ = check(false, "Attribute with id: \(attributeId) not found for qualifier: \(q)")
                return false
            }
        }
        let propertyAttribute = attribute(withId: attributeId)
        if elementId < 0, propertyAttribute?.attributeType.description == "Core.Variant" {
            // Java: variant properties may always be written.
        } else if !accessor.canUpdateElement(elementId, attributeId: attributeId) {
            return false
        }
        process(transaction.delete, elementId: elementId, attributeId: attributeId)
        process(transaction.update, elementId: elementId, attributeId: attributeId)
        process(transaction.save, elementId: elementId, attributeId: attributeId)

        if elementId >= 0, let pa = propertyAttribute, isElementList(pa.attributeType) {
            setElementListFix(transaction)
            return true
        }
        executeTransaction(transaction)
        let branch = activeBranchId
        var res = false
        if branch > 0 {
            let m = t("attributes_data_metadata")
            let ids = m.select(where: [("BRANCH_ID", .int(branch)), ("ATTRIBUTE_ID", .int(attributeId)), ("ELEMENT_ID", .int(elementId))])
            if ids.isEmpty && !transaction.removeBranchInfo {
                m.insert(["ELEMENT_ID": .int(elementId), "ATTRIBUTE_ID": .int(attributeId), "BRANCH_ID": .int(branch)])
                res = true
            } else if transaction.removeBranchInfo {
                m.delete(ids)
            }
        }
        return res
    }

    /// Java `setElistFix(Transaction)`.
    private func setElementListFix(_ transaction: Transaction) {
        guard let tb = database.table(prefix + "attribute_element_lists") else { return }
        let branch = activeBranchId
        func iv(_ p: Persistent, _ f: String) -> SQLValue { .int(p.value(forField: f).intValue ?? 0) }
        for p in transaction.delete {
            let b = p.valueBranchId
            let ids = tb.select(where: [("ATTRIBUTE_ID", iv(p, "attributeId")), ("ELEMENT1_ID", iv(p, "element1Id")),
                                        ("ELEMENT2_ID", iv(p, "element2Id")), ("VALUE_BRANCH_ID", .int(b))])
            if b == branch {
                tb.delete(ids)
            } else {
                tb.update(ids, ["CONNECTION_TYPE": IEngineImpl.sqlValue(p.value(forField: "connectionType")),
                                "REMOVED_BRANCH_ID": .int(branch)])
            }
        }
        for p in transaction.save {
            tb.insert(["CONNECTION_TYPE": IEngineImpl.sqlValue(p.value(forField: "connectionType")),
                       "ATTRIBUTE_ID": iv(p, "attributeId"), "ELEMENT1_ID": iv(p, "element1Id"),
                       "ELEMENT2_ID": iv(p, "element2Id"), "VALUE_BRANCH_ID": .int(branch)])
        }
    }

    /// Java `executeTransaction(Transaction, Connection)`: updates, deletes, then inserts.
    public func executeTransaction(_ transaction: Transaction) {
        func keyConditions(_ p: Persistent, _ row: PersistentRow) -> [(String, SQLValue)] {
            row.keyFields.map { ($0.databaseName, IEngineImpl.sqlValue(p.value(forField: $0.name))) }
        }
        for p in transaction.update {
            guard let row = persistentRow(for: type(of: p)), let tb = database.table(row.tableName) else { continue }
            var values: [String: SQLValue] = [:]
            for f in row.dataFields { values[f.databaseName] = IEngineImpl.sqlValue(p.value(forField: f.name)) }
            tb.update(tb.select(where: keyConditions(p, row)), values)
        }
        for p in transaction.delete {
            guard let row = persistentRow(for: type(of: p)), let tb = database.table(row.tableName) else { continue }
            tb.delete(tb.select(where: keyConditions(p, row)))
        }
        for p in transaction.save {
            guard let row = persistentRow(for: type(of: p)), let tb = database.table(row.tableName) else { continue }
            var values: [String: SQLValue] = [:]
            for f in row.fields { values[f.databaseName] = IEngineImpl.sqlValue(p.value(forField: f.name)) }
            tb.insert(values)
        }
    }

    /// Java `getAttributeWhatWillBeDeleted(long, Attribute, boolean)`.
    private func whatWillBeDeleted(elementId: Int, attribute: Attribute, attributeDeleting: Bool) -> Transaction {
        let transaction = Transaction()
        transaction.removeBranchInfo = true
        guard let plugin = pluginFactory.attributePlugin(for: attribute.attributeType) else { return transaction }
        for cls in persistentClasses(plugin, elementId: elementId) {
            guard let row = persistentRow(for: cls) else { continue }
            var q = Query()
            var delete = false
            for f in row.fields where f.isAutoset {
                switch f.type {
                case .element:
                    q.fields.append(f.databaseName); q.values.append(.int(elementId))
                    if !attributeDeleting { delete = true }
                case .attribute:
                    q.fields.append(f.databaseName); q.values.append(.int(attribute.id))
                    if attributeDeleting { delete = true }
                case .valueBranchId:
                    q.fields.append(f.databaseName); q.values.append(.int(activeBranchId))
                    if attributeDeleting { delete = true }
                default: break
                }
            }
            if delete { transaction.delete.append(contentsOf: readRows(cls, row, q)) }
        }
        return transaction
    }

    open func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] {
        guard check(accessor.canDeleteElements([elementId]),
                    "Can not get attributes what will be deleted, as you can not delete element."),
              let q = qualifier(withId: qualifierId(forElement: elementId)) else { return [] }
        return (q.attributes + q.systemAttributes).map { whatWillBeDeleted(elementId: elementId, attribute: $0, attributeDeleting: false) }
    }

    open func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        guard check(accessor.canDeleteElements([elementId]),
                    "Can not get attributes what will be deleted, as you can not delete element.") else { return [] }
        return attributes.map { whatWillBeDeleted(elementId: elementId, attribute: $0, attributeDeleting: false) }
    }

    open func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        guard let a = attribute(withId: attributeId) else { return Transaction() }
        return whatWillBeDeleted(elementId: -1, attribute: a, attributeDeleting: true)
    }

    open func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        guard check(accessor.canUpdateQualifier(qualifierId),
                    "Can not get attributes what will be deleted, as can not update qualifier."),
              let attribute = attribute(withId: attributeId) else { return [:] }
        var res: [Element: Transaction] = [:]
        for e in elements(qualifierId: qualifierId) {
            let tr = whatWillBeDeleted(elementId: e.id, attribute: attribute, attributeDeleting: true)
            if !tr.delete.isEmpty { res[e] = tr }
        }
        return res
    }

    // MARK: - streams

    /// Java abstract `deleteStreamBytes(String)`; physical removal, no branch logic.
    open func deleteStreamBytes(_ path: String) -> Bool {
        memoryStreams.removeValue(forKey: path) != nil
    }

    /// Java abstract `writeStream(String, byte[])`.
    open func writeStream(_ path: String, _ data: Data) {
        memoryStreams[path] = data
    }

    private func elementPathAllowed(_ path: String) -> Bool {
        guard path.hasPrefix("/elements") else { return true }
        let parts = path.split(separator: "/")
        guard parts.count >= 3, let e = Int(parts[1]), let a = Int(parts[2]) else { return true }
        return accessor.canUpdateElement(e, attributeId: a)
    }

    @discardableResult
    open func deleteStream(path: String) -> Bool {
        guard check(elementPathAllowed(path), "You can not update path \(path)"),
              check(accessor.canUpdateStream(path: path), "Can not update stream.") else { return false }
        let res = deleteStreamBytes(path)
        if res {
            let tb = t("streams")
            tb.delete(tb.select(where: [("STREAM_ID", .text(path))]))
        }
        return res
    }

    open func stream(path: String) -> Data? { memoryStreams[path] }

    open func setStream(path: String, data: Data?) {
        precondition(path.hasPrefix("/"), "Path should start with / symbol.")
        guard check(elementPathAllowed(path), "You can not update path \(path)"),
              check(accessor.canUpdateStream(path: path), "Can not update stream.") else { return }
        guard let data = data else { deleteStream(path: path); return }
        writeStream(path, data)
        let tb = t("streams")
        if tb.select(where: [("STREAM_ID", .text(path))]).isEmpty { tb.insert(["STREAM_ID": .text(path)]) }
    }

    open func streamNames() -> [String] {
        let tb = t("streams")
        return tb.rowIds().compactMap { tb.value($0, "STREAM_ID").string }
    }

    // MARK: - sequences

    open func nextValue(sequence: String) -> Int { database.nextValue(prefix + sequence) }

    // MARK: - formulas

    open func setCalculateInfo(_ info: CalculateInfo) {
        let fd = t("formula_dependences"), f = t("formulas")
        fd.delete(fd.select(where: [("ELEMENT_ID", .int(info.elementId)), ("ATTRIBUTE_ID", .int(info.attributeId))]))
        f.delete(f.select(where: [("ELEMENT_ID", .int(info.elementId)), ("ATTRIBUTE_ID", .int(info.attributeId))]))
        guard let formula = info.formula else { return }
        f.insert(["ELEMENT_ID": .int(info.elementId), "ATTRIBUTE_ID": .int(info.attributeId),
                  "AUTORECALCULATE": .bool(info.autoRecalculate), "FORMULA": .text(formula)])
        for dep in IEngineImpl.formulaDependencyResolver?(formula) ?? [] {
            fd.insert(["SOURCE_ELEMENT_ID": .int(dep.elementId), "SOURCE_ATTRIBUTE_ID": .int(dep.attributeId),
                       "ELEMENT_ID": .int(info.elementId), "ATTRIBUTE_ID": .int(info.attributeId)])
        }
    }

    private func calculateInfo(_ f: SQLTable, _ id: Int) -> CalculateInfo {
        CalculateInfo(elementId: f.value(id, "ELEMENT_ID").int ?? 0, attributeId: f.value(id, "ATTRIBUTE_ID").int ?? 0,
                      formula: f.value(id, "FORMULA").string, autoRecalculate: f.value(id, "AUTORECALCULATE").bool ?? false)
    }

    open func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        let f = t("formulas")
        return f.select(where: [("ELEMENT_ID", .int(elementId)), ("ATTRIBUTE_ID", .int(attributeId))]).first.map { calculateInfo(f, $0) }
    }

    open func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        let f = t("formulas")
        let matcher = IEngineImpl.likeMatcher(pattern)
        let fi = f.column("FORMULA")!
        return f.select(where: autoRecalculate ? [("AUTORECALCULATE", .bool(true))] : []) { r in
            r[fi].string.map(matcher) ?? false
        }.map { calculateInfo(f, $0) }
    }

    /// SQL `LIKE` with `%`, `_` and `\` escapes (H2 defaults).
    static func likeMatcher(_ pattern: String) -> (String) -> Bool {
        var regex = "^"
        var escape = false
        for ch in pattern {
            if escape { regex += NSRegularExpression.escapedPattern(for: String(ch)); escape = false; continue }
            switch ch {
            case "\\": escape = true
            case "%": regex += ".*"
            case "_": regex += "."
            default: regex += NSRegularExpression.escapedPattern(for: String(ch))
            }
        }
        regex += "$"
        let re = try? NSRegularExpression(pattern: regex, options: [.dotMatchesLineSeparators])
        return { s in
            guard let re = re else { return false }
            return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
        }
    }

    open func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        let fd = t("formula_dependences"), f = t("formulas")
        var res: [CalculateInfo] = []
        for d in fd.select(where: [("SOURCE_ELEMENT_ID", .int(elementId)), ("SOURCE_ATTRIBUTE_ID", .int(attributeId))]) {
            var cond: [(String, SQLValue)] = [("ELEMENT_ID", fd.value(d, "ELEMENT_ID")), ("ATTRIBUTE_ID", fd.value(d, "ATTRIBUTE_ID"))]
            if autoRecalculate { cond.append(("AUTORECALCULATE", .bool(true))) }
            for id in f.select(where: cond) { res.append(calculateInfo(f, id)) }
        }
        return res
    }
}

/// Java's anonymous `LocalAccessor` inside the `IEngineImpl` constructor.
final class EngineLocalAccessor: LocalAccessor {
    unowned let impl: IEngineImpl
    init(engine: IEngineImpl) {
        impl = engine
        super.init(engine: engine)
    }
    override var isBranchLeaf: Bool { impl.isBranchLeaf() }
}

// MARK: - reference queries (Java plugins issued these as SQL through IEngineImpl.getTemplate())

/// One row of Java's delete-warning join
/// `attribute_X a, attributes b, qualifiers c, elements d` (see `IEngineImpl.elementReferences`).
public struct ElementReference: Hashable {
    /// The element holding the reference (`d.element_id`).
    public var elementId: Int
    public var attributeId: Int
    public var qualifierId: Int
    /// `elements.ELEMENT_NAME` as stored (Java printed this column; often "" — resolve display
    /// names with `element(withId:)` if needed).
    public var elementName: String?
    public var qualifierName: String?
    public var attributeName: String?
    /// The referenced id found in the reference column.
    public var referencedId: Int
}

extension IEngineImpl {
    /// Indexed `SELECT * FROM <prefix>attribute_<table> WHERE <column> IN (values)`, in scan
    /// order. `table` is the unprefixed `@Table(name:)` (e.g. `"other_elements"`), `column` the
    /// database column (e.g. `"other_element"`). Rows are keyed by upper-case column name.
    /// Branch columns are not filtered (as in Java's plugin SQL).
    public func persistentRows(table: String, column: String, in values: [Int]) -> [[String: SQLValue]] {
        guard let tb = database.table(prefix + "attribute_" + table), tb.column(column) != nil else { return [] }
        var seen = Set<Int>()
        var ids: [Int] = []
        for v in Set(values) {
            for id in tb.select(where: [(column, .int(v))]) where seen.insert(id).inserted { ids.append(id) }
        }
        let order = Dictionary(uniqueKeysWithValues: tb.rowIds().enumerated().map { ($1, $0) })
        return ids.sorted { (order[$0] ?? 0) < (order[$1] ?? 0) }.map { tb.rowDict($0) }
    }

    /// Java `OtherElementPlugin/ElementListPlugin.getElementsDeleteStatus` query:
    /// rows of `attribute_<table>` whose `referenceColumn` is one of `elementIds`, joined with
    /// their attribute (non-system unless `includeSystemAttributes`), owner element
    /// (`ownerColumn`) and its qualifier, ordered by qualifier name, attribute name, element name.
    public func elementReferences(table: String, referenceColumn: String, ownerColumn: String = "element_id",
                                  elementIds: [Int], includeSystemAttributes: Bool = false) -> [ElementReference] {
        guard let attrs = database.table(prefix + "attributes"), let quals = database.table(prefix + "qualifiers"),
              let els = database.table(prefix + "elements") else { return [] }
        var res: [ElementReference] = []
        for r in persistentRows(table: table, column: referenceColumn, in: elementIds) {
            guard let aid = r["ATTRIBUTE_ID"]?.int, let owner = r[ownerColumn.uppercased()]?.int,
                  let ref = r[referenceColumn.uppercased()]?.int else { continue }
            for a in attrs.select(where: [("ATTRIBUTE_ID", .int(aid))]) {
                if !includeSystemAttributes && attrs.value(a, "ATTRIBUTE_SYSTEM").bool != false { continue }
                for e in els.select(where: [("ELEMENT_ID", .int(owner))]) {
                    let qid = els.value(e, "QUALIFIER_ID")
                    for q in quals.select(where: [("QUALIFIER_ID", qid)]) {
                        res.append(ElementReference(elementId: owner, attributeId: aid, qualifierId: qid.int ?? -1,
                                                    elementName: els.value(e, "ELEMENT_NAME").string,
                                                    qualifierName: quals.value(q, "QUALIFIER_NAME").string,
                                                    attributeName: attrs.value(a, "ATTRIBUTE_NAME").string,
                                                    referencedId: ref))
                    }
                }
            }
        }
        func key(_ s: String?) -> SQLValue { s.map { .text($0) } ?? .null }
        return res.sorted { x, y in
            for (p, q) in [(x.qualifierName, y.qualifierName), (x.attributeName, y.attributeName), (x.elementName, y.elementName)] {
                let c = SQLValue.compare(key(p), key(q))
                if c != 0 { return c < 0 }
            }
            return false
        }
    }
}
