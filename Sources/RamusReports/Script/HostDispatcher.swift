// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// The Java API that report scripts (JSSP) could call on the objects Ramus put into the script
// engine: com.ramussoft.report.data.{Data, Row, Rows, RowSet, Table}, JSSPReportEngine.SimpleOut,
// Query, Code, SerialNumber, Jericho Source, java.util.List, the model objects
// (Qualifier, Element, Attribute, persistents), EObject (script functions) and a read-only
// view of the Engine.

import Foundation
import JavaScriptCore
import RamusCore
import RamusEval

/// Result of a host method call.
public enum HostCallResult {
    case value(Any?)
    case void
    case notFound
}

/// Java-method dispatch for the objects exposed to scripts.
public struct HostDispatcher {
    public init() {}

    // MARK: Method tables (for `describe`: 1 = method, 2 = bean getter, 3 = bean setter)

    static let listMethods: Set<String> = ["size", "get", "isEmpty", "indexOf", "lastIndexOf", "contains", "add",
                                           "addAll", "remove", "clear", "set", "toArray", "toString", "equals", "hashCode",
                                           "getSize", "subList", "containsAll", "iterator"]
    static let rowsMethods: Set<String> = listMethods.union(["getRowById", "next", "first", "addRow", "getConnection",
        "getParent", "getCurrent", "getNumber", "setDefaultAttribute", "getDefaultAttribute", "getCurrentAttribute",
        "getAttribute", "getRow", "setRowSet", "getRowSet", "setParent", "asTable", "toTable", "getRowCount",
        "getUniqueRows", "setQualifierName", "getQualifierName", "sort", "clone"])
    static let rowMethods: Set<String> = ["getAttribute", "getConnection", "getData", "getQualifier",
        "setValueForAttribute", "getRowsByQuery", "compareTo", "getLevel", "getAttributeNames", "createCopy",
        "getElementStatus", "setElementStatus", "getName", "getNameObject", "toString", "getChildren", "getElementId",
        "getParent", "getChildAt", "getChildCount", "getIndex", "isLeaf", "getAllowsChildren", "getId", "getCode",
        "getNativeCode", "getElement", "getRowSet", "getEngine", "equals", "hashCode", "getRowAttributes", "getObjects",
        "setValueForAttribute", "getRName", "getAddedRows"]
    static let dataMethods: Set<String> = ["getEngine", "getRows", "getQualifier", "getRowSet", "getAttributes",
        "getConnection", "getRowsByQuery", "setQuery", "getQuery", "getBaseRowByQualifier", "getBaseRows",
        "getBaseRowsByQuery", "isPrintFor", "isSameBaseQualifier", "getReport", "setModelName", "findRow",
        "getBranchId", "getAttribute", "get", "put", "remove", "containsKey", "size", "isEmpty", "clear", "toString",
        "equals", "hashCode"]
    static let tableMethods: Set<String> = ["getColumnCount", "getRowCount", "getCell", "getCellAt", "removeDublicates",
                                            "sort", "toString", "addRows", "equals", "hashCode"]
    static let rowSetMethods: Set<String> = ["getAttribute", "setProperty", "getProperty", "removeProperty",
        "getAttributeNames", "findRow", "getQualifier", "getAllRows", "getRoot", "getEngine", "toString", "equals", "hashCode"]
    static let outMethods: Set<String> = ["print", "println", "write", "getOut", "flush", "toString", "equals", "hashCode"]
    static let queryMethods: Set<String> = ["getAttribute", "setAttribute", "getElements", "setElements", "toString",
                                            "equals", "hashCode"]
    static let codeMethods: Set<String> = ["getElement", "getCode", "toString", "equals", "hashCode"]
    static let serialMethods: Set<String> = ["getNumber", "setNumber", "toString", "equals", "hashCode"]
    static let sourceMethods: Set<String> = ["toString", "length", "equals", "hashCode"]
    static let qualifierMethods: Set<String> = ["getId", "getName", "getAttributes", "getSystemAttributes",
        "getAttributeForName", "isSystem", "toString", "equals", "hashCode"]
    static let elementMethods: Set<String> = ["getId", "getName", "getQualifierId", "toString", "equals", "hashCode"]
    static let attributeMethods: Set<String> = ["getId", "getName", "getAttributeType", "isSystem", "toString",
                                                "equals", "hashCode"]
    static let eobjectMethods: Set<String> = ["longValue", "intValue", "doubleValue", "stringValue", "dateValue",
        "booleanValue", "getValue", "isString", "isBoolean", "numberValue", "getElement", "getAttribute", "toString",
        "equals", "hashCode"]
    static let engineMethods: Set<String> = ["getQualifiers", "getSystemQualifiers", "getQualifier",
        "getQualifierByName", "getSystemQualifier", "getAttributes", "getSystemAttributes", "getAttribute",
        "getAttributeByName", "getSystemAttribute", "getElements", "getElement", "getQualifierIdForElement",
        "getStreamNames", "getStream", "getActiveBranch", "toString", "equals", "hashCode"]
    static let genericMethods: Set<String> = ["toString", "equals", "hashCode"]

    func methods(_ object: Any) -> Set<String> {
        switch object {
        case is Rows: return Self.rowsMethods
        case is ScriptList: return Self.listMethods
        case is ReportRow: return Self.rowMethods
        case is ReportData: return Self.dataMethods
        case is ReportTable: return Self.tableMethods
        case is ReportRowSet: return Self.rowSetMethods
        case is SimpleOut, is Out: return Self.outMethods
        case is Query: return Self.queryMethods
        case is Code: return Self.codeMethods
        case is SerialNumber: return Self.serialMethods
        case is HTMLSource: return Self.sourceMethods
        case is Qualifier: return Self.qualifierMethods
        case is Element: return Self.elementMethods
        case is Attribute: return Self.attributeMethods
        case is EObject: return Self.eobjectMethods
        case is Engine: return Self.engineMethods
        case let p as Persistent:
            var s = Self.genericMethods
            for f in p.schema.allFields {
                s.insert("get" + f.name.prefix(1).uppercased() + f.name.dropFirst())
                s.insert("set" + f.name.prefix(1).uppercased() + f.name.dropFirst())
            }
            return s
        default: return Self.genericMethods
        }
    }

    /// 0 = unknown, 1 = method, 2 = bean property getter, 3 = bean property with setter.
    func describe(_ object: Any, _ name: String) -> Int {
        let m = methods(object)
        if m.contains(name) { return 1 }
        guard let first = name.first else { return 0 }
        let cap = first.uppercased() + name.dropFirst()
        if m.contains("get" + cap) || m.contains("is" + cap) {
            return m.contains("set" + cap) ? 3 : 2
        }
        return 0
    }

    /// Element count if the object is a Java `List`.
    func listCount(_ object: Any) -> Int? {
        switch object {
        case let r as Rows: return r.count
        case let l as ScriptList: return l.items.count
        default: return nil
        }
    }

    /// Number for JavaScript arithmetic on `EObject`s.
    func numericPrimitive(_ object: Any) -> Double? {
        if let e = object as? EObject, e.value.isNumber { return try? e.doubleValue() }
        return nil
    }

    /// Java `toString()` of a host object.
    public func javaString(_ object: Any) -> String {
        switch object {
        case let r as ReportRow: return r.name
        case let r as Rows: return r.description
        case let t as ReportTable: return t.description
        case let d as ReportData: return "{" + d.debugKeys + "}"
        case let q as Query: return "com.ramussoft.report.Query@\(q.attributes)"
        case let e as EObject: return e.description
        case let s as SimpleOut: return "com.ramussoft.report.JSSPReportEngine$SimpleOut@\(ObjectIdentifier(s).hashValue)"
        default: return JavaSupport.toString(object)
        }
    }

    func javaClassName(_ object: Any) -> String {
        switch object {
        case is Rows: return "com.ramussoft.report.data.Rows"
        case is ReportRow: return "com.ramussoft.report.data.Row"
        case is ReportData: return "com.ramussoft.report.data.Data"
        case is ReportTable: return "com.ramussoft.report.data.Table"
        case is ReportRowSet: return "com.ramussoft.report.data.RowSet"
        case is ScriptList: return "java.util.List"
        default: return String(describing: type(of: object))
        }
    }

    // MARK: Arguments

    struct Args {
        let values: [Any?]
        init(_ values: [Any?]) { self.values = values.map { $0 is ScriptUndefined ? nil : $0 } }
        var count: Int { values.count }
        subscript(i: Int) -> Any? { i < values.count ? values[i] : nil }
        func string(_ i: Int) throws -> String {
            guard let v = self[i] else { throw ScriptHostError("Argument \(i + 1) must be a string") }
            if let s = v as? String { return s }
            if let d = v as? Double, d == d.rounded() { return String(Int(d)) }
            return JavaSupport.toString(v)
        }
        func optString(_ i: Int) -> String? { self[i].map { ($0 as? String) ?? JavaSupport.toString($0) } }
        func int(_ i: Int) throws -> Int {
            if let d = self[i] as? Double { return Int(d) }
            if let n = JavaSupport.int(self[i]) { return n }
            throw ScriptHostError("Argument \(i + 1) must be a number")
        }
        func bool(_ i: Int) -> Bool {
            if let b = self[i] as? Bool { return b }
            if let d = self[i] as? Double { return d != 0 }
            return self[i] != nil
        }
        func isNumber(_ i: Int) -> Bool { self[i] is Double || self[i] is Int }
        func isString(_ i: Int) -> Bool { self[i] is String }
    }

    // MARK: Dispatch

    /// Calls the Java method `name` on `object`.
    public func call(_ object: Any, _ name: String, _ rawArgs: [Any?], bridge: ScriptBridge?) throws -> HostCallResult {
        let a = Args(rawArgs)
        // Bean property access through `describe` == 2/3 arrives with the bare property name.
        if !methods(object).contains(name), let first = name.first {
            let cap = first.uppercased() + name.dropFirst()
            let m = methods(object)
            if a.count == 0 {
                if m.contains("get" + cap) { return try call(object, "get" + cap, [], bridge: bridge) }
                if m.contains("is" + cap) { return try call(object, "is" + cap, [], bridge: bridge) }
            } else if m.contains("set" + cap) {
                return try call(object, "set" + cap, rawArgs, bridge: bridge)
            }
        }
        switch name {
        case "toString": return .value(javaString(object))
        case "equals": return .value(JavaSupport.equals(object, a[0]))
        case "hashCode":
            var h = Hasher()
            JavaSupport.hash(object, into: &h)
            return .value(Double(Int32(truncatingIfNeeded: h.finalize())))
        default: break
        }
        switch object {
        case let rows as Rows: return try callRows(rows, name, a)
        case let list as ScriptList: return try callList(list, name, a)
        case let row as ReportRow: return try callRow(row, name, a)
        case let data as ReportData: return try callData(data, name, a)
        case let table as ReportTable: return try callTable(table, name, a)
        case let rs as ReportRowSet: return try callRowSet(rs, name, a)
        case let out as SimpleOut: return callOut(out.out, name, a, simple: out)
        case let out as Out: return callOut(out, name, a, simple: nil)
        case let q as Query: return callQuery(q, name, a)
        case let c as Code:
            switch name {
            case "getElement": return .value(c.element)
            case "getCode": return .value(c.code)
            default: return .notFound
            }
        case let s as SerialNumber:
            switch name {
            case "getNumber": return .value(s.number)
            case "setNumber": s.number = try a.int(0); return .void
            default: return .notFound
            }
        case let s as HTMLSource:
            if name == "length" { return .value(s.text.utf16.count) }
            return .notFound
        case let q as Qualifier: return callQualifier(q, name)
        case let e as Element:
            switch name {
            case "getId": return .value(e.id)
            case "getName": return .value(e.name)
            case "getQualifierId": return .value(e.qualifierId)
            default: return .notFound
            }
        case let at as Attribute:
            switch name {
            case "getId": return .value(at.id)
            case "getName": return .value(at.name)
            case "getAttributeType": return .value(at.attributeType.description)
            case "isSystem": return .value(at.isSystem)
            default: return .notFound
            }
        case let e as EObject: return try callEObject(e, name, a)
        case let p as Persistent:
            if name.hasPrefix("get") || name.hasPrefix("set") {
                let field = name.dropFirst(3).prefix(1).lowercased() + name.dropFirst(4)
                if p.schema.field(named: field) != nil {
                    if name.hasPrefix("get") { return .value(persistentValue(p.value(forField: field))) }
                    p.setValue(PersistentValue(script: a[0]), forField: field)
                    return .void
                }
            }
            return .notFound
        case let engine as Engine: return try callEngine(engine, name, a)
        default:
            return .notFound
        }
    }

    func persistentValue(_ v: PersistentValue) -> Any? {
        switch v {
        case .null: return nil
        case .int(let i): return i
        case .double(let d): return d
        case .text(let s): return s
        case .date(let d): return d
        case .binary(let d): return d
        }
    }

    // MARK: List

    private func listCall(_ items: inout [Any?], _ name: String, _ a: Args, mutable: Bool) throws -> HostCallResult {
        switch name {
        case "size", "getSize": return .value(items.count)
        case "get":
            let i = try a.int(0)
            guard i >= 0, i < items.count else {
                throw ScriptHostError("java.lang.IndexOutOfBoundsException: Index: \(i), Size: \(items.count)")
            }
            return .value(items[i])
        case "isEmpty": return .value(items.isEmpty)
        case "indexOf": return .value(items.firstIndex { JavaSupport.equals($0, a[0]) } ?? -1)
        case "lastIndexOf": return .value(items.lastIndex { JavaSupport.equals($0, a[0]) } ?? -1)
        case "contains": return .value(items.contains { JavaSupport.equals($0, a[0]) })
        case "containsAll":
            let other = JavaSupport.list(a[0]) ?? (a[0] as? Rows).map { $0.rows.map { Optional($0 as Any) } } ?? []
            return .value(other.allSatisfy { o in items.contains { JavaSupport.equals($0, o) } })
        case "toArray": return .value(items)
        case "subList":
            let f = try a.int(0), t = try a.int(1)
            guard f >= 0, t <= items.count, f <= t else { throw ScriptHostError("IndexOutOfBoundsException") }
            return .value(ScriptList(Array(items[f..<t])))
        case "iterator": return .value(ScriptList(items))
        default: break
        }
        guard mutable else { return .notFound }
        switch name {
        case "add":
            if a.count >= 2, a.isNumber(0) {
                let i = try a.int(0)
                guard i >= 0, i <= items.count else { throw ScriptHostError("IndexOutOfBoundsException: \(i)") }
                items.insert(a[1], at: i)
                return .void
            }
            items.append(a[0])
            return .value(true)
        case "addAll":
            if let r = a[0] as? Rows { items.append(contentsOf: r.rows.map { Optional($0 as Any) }) }
            else if let l = a[0] as? ScriptList { items.append(contentsOf: l.items) }
            else if let l = JavaSupport.list(a[0]) { items.append(contentsOf: l) }
            return .value(true)
        case "remove":
            if a.isNumber(0) {
                let i = try a.int(0)
                guard i >= 0, i < items.count else { throw ScriptHostError("IndexOutOfBoundsException: \(i)") }
                return .value(items.remove(at: i))
            }
            if let i = items.firstIndex(where: { JavaSupport.equals($0, a[0]) }) {
                items.remove(at: i)
                return .value(true)
            }
            return .value(false)
        case "clear": items.removeAll(); return .void
        case "set":
            let i = try a.int(0)
            guard i >= 0, i < items.count else { throw ScriptHostError("IndexOutOfBoundsException: \(i)") }
            let old = items[i]
            items[i] = a[1]
            return .value(old)
        default: return .notFound
        }
    }

    private func callList(_ list: ScriptList, _ name: String, _ a: Args) throws -> HostCallResult {
        var items = list.items
        let r = try listCall(&items, name, a, mutable: true)
        list.items = items
        return r
    }

    // MARK: Rows

    private func rowArg(_ v: Any?) throws -> ReportRow {
        guard let r = v as? ReportRow else { throw ScriptHostError("Argument must be a Row") }
        return r
    }

    private func callRows(_ rows: Rows, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getRowById": return .value(rows.row(byId: try a.int(0)))
        case "next": return .value(rows.next())
        case "first": rows.first(); return .void
        case "addRow": return .value(rows.addRow(try a.int(0)))
        case "getConnection": return .value(try rows.connection(try a.string(0)))
        case "getParent": return .value(rows.parent)
        case "getCurrent": return .value(rows.current)
        case "getNumber": return .value(rows.number)
        case "setDefaultAttribute": rows.defaultAttribute = a.optString(0); return .void
        case "getDefaultAttribute": return .value(rows.defaultAttribute)
        case "getCurrentAttribute": return .value(try rows.currentAttribute())
        case "getAttribute": return .value(try rows.attribute(try a.string(0)))
        case "getRow":
            // Java overloads getRow(int index) / getRow(long id) / getRow(String name); the
            // documented JSSP behaviour of a number argument is the index.
            if a.isString(0) { return .value(rows.row(named: try a.string(0))) }
            let i = try a.int(0)
            guard i >= 0, i < rows.count else { throw ScriptHostError("java.lang.IndexOutOfBoundsException: Index: \(i), Size: \(rows.count)") }
            return .value(rows[i])
        case "setRowSet": rows.rowSet = a[0] as? ReportRowSet; return .void
        case "getRowSet": return .value(rows.rowSet)
        case "setParent": rows.parent = a[0] as? Rows; return .void
        case "asTable", "toTable": return .value(rows.toTable())
        case "getRowCount": return .value(rows.count)
        case "getUniqueRows": return .value(rows.uniqueRows())
        case "setQualifierName": rows.qualifierName = a.optString(0); return .void
        case "getQualifierName": return .value(rows.qualifierName)
        case "sort": return .value(rows.sorted())
        case "clone": return .value(rows.clone())
        default:
            var items = rows.rows.map { Optional($0 as Any) }
            let r = try listCall(&items, name, a, mutable: true)
            if case .notFound = r { return r }
            rows.rows = items.compactMap { $0 as? ReportRow }
            return r
        }
    }

    // MARK: Row

    private func callRow(_ row: ReportRow, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getAttribute":
            if let attribute = a[0] as? Attribute { return .value(row.value(of: attribute)) }
            return .value(try row.attribute(try a.string(0), rows: a[1] as? Rows))
        case "getConnection": return .value(try row.connection(try a.string(0)))
        case "getData": return .value(row.data)
        case "getQualifier": return .value(row.qualifier)
        case "setValueForAttribute": row.setValue(a[1], forAttribute: try a.string(0)); return .void
        case "getRowsByQuery": return .value(try row.rows(byQuery: try a.string(0)))
        case "compareTo": return .value(row.compare(to: try rowArg(a[0])))
        case "getLevel": return .value(row.level)
        case "getAttributeNames": return .value(ScriptList(row.attributeNames))
        case "createCopy": return .value(row.copy())
        case "getElementStatus": return .value(row.elementStatus)
        case "setElementStatus": row.elementStatus = a.optString(0); return .void
        case "getName": return .value(row.name)
        case "getNameObject": return .value(row.nameObject)
        case "getChildren": return .value(ScriptList(row.children))
        case "getElementId": return .value(row.elementId)
        case "getParent": return .value(row.parent)
        case "getChildAt":
            let i = try a.int(0)
            guard let c = row.child(at: i) else { throw ScriptHostError("java.lang.IndexOutOfBoundsException: Index: \(i), Size: \(row.childCount)") }
            return .value(c)
        case "getChildCount": return .value(row.childCount)
        case "getIndex": return .value(row.index(of: try rowArg(a[0])))
        case "isLeaf": return .value(row.isLeaf)
        case "getAllowsChildren": return .value(true)
        case "getId": return .value(row.id)
        case "getCode": return .value(row.code)
        case "getNativeCode": return .value(row.nativeCode)
        case "getElement": return .value(row.element)
        case "getRowSet": return .value(row.rowSet)
        case "getEngine": return .value(row.engine)
        case "getRowAttributes": return .value(ScriptList(row.rowAttributes))
        case "getObjects": return .value(ScriptList(row.objects))
        case "getRName", "getAddedRows":
            if let s = row as? IDEF0StreamRow {
                return .value(name == "getRName" ? s.rName : ScriptList(s.addedRows))
            }
            return .notFound
        default: return .notFound
        }
    }

    // MARK: Data

    private func callData(_ data: ReportData, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getEngine": return .value(data.engine)
        case "getRows":
            if let q = a[0] as? Qualifier { return .value(data.rows(q)) }
            return .value(try data.rows(try a.string(0)))
        case "getQualifier":
            if a.isNumber(0) { return .value(data.qualifier(withId: try a.int(0))) }
            return .value(try data.qualifier(named: try a.string(0)))
        case "getRowSet":
            if let q = a[0] as? Qualifier {
                return .value(a.count > 1 ? data.rowSet(q, filter: a.bool(1)) : data.rowSet(q))
            }
            return .value(try data.rowSet(qualifierId: try a.int(0)))
        case "getAttributes": return .value(ScriptList(data.attributes))
        case "getConnection":
            let q = a[1] as? Qualifier
            if let row = a[0] as? ReportRow { return .value(try data.connection(row: row, qualifier: q, name: try a.string(2))) }
            return .value(try data.connection(rows: a[0] as? Rows, qualifier: q, name: try a.string(2)))
        case "getRowsByQuery":
            if a.count >= 2 { return .value(try data.rows(byQuery: try a.string(1), current: a[0] as? ReportRow)) }
            return .value(try data.rows(byQuery: try a.string(0)))
        case "setQuery": if let q = a[0] as? Query { data.query = q }; return .void
        case "getQuery": return .value(data.query)
        case "getBaseRowByQualifier": return .value(try data.baseRow(byQualifier: try a.string(0)))
        case "getBaseRows": return .value(data.baseRows)
        case "getBaseRowsByQuery": return .value(try data.baseRows(byQuery: try a.string(0)))
        case "isPrintFor": return .value(data.isPrintFor(a.optString(0)))
        case "isSameBaseQualifier": return .value(data.isSameBaseQualifier)
        case "getReport": return .value(try data.report(named: try a.string(0), query: a[1] as? Query))
        case "setModelName": data.setModelName(try a.string(0)); return .void
        case "findRow": return .value(data.findRow(try a.int(0)))
        case "getBranchId": return .value(data.branchId)
        case "getAttribute": return .value(try data.attribute(row: try rowArg(a[0]), name: try a.string(1)))
        case "get": return .value(data[dataKey(a[0])])
        case "put":
            let key = dataKey(a[0])
            let old = data[key]
            data[key] = a[1]
            return .value(old)
        case "remove":
            let key = dataKey(a[0])
            let old = data[key]
            data[key] = nil
            return .value(old)
        case "containsKey": return .value(data[dataKey(a[0])] != nil)
        case "size": return .value(data.storageCount)
        case "isEmpty": return .value(data.storageCount == 0)
        case "clear": data.clearStorage(); return .void
        default: return .notFound
        }
    }

    // MARK: Others

    private func callTable(_ t: ReportTable, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getColumnCount": return .value(t.columnCount)
        case "getRowCount": return .value(t.rowCount)
        case "getCell", "getCellAt": return .value(t.cell(row: try a.int(0), column: try a.int(1)))
        case "removeDublicates": t.removeDuplicates(); return .void
        case "sort":
            if a.count >= 2 { t.sort(column: try a.int(0), attribute: try a.string(1)) } else { t.sort(column: try a.int(0)) }
            return .void
        case "addRows":
            let cells = (JavaSupport.list(a[0]) ?? (a[0] as? ScriptList)?.items ?? []).map { $0 as? ReportRow }
            t.addRow(cells)
            return .void
        default: return .notFound
        }
    }

    private func callRowSet(_ rs: ReportRowSet, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getAttribute": return .value(try rs.attribute(named: try a.string(0)))
        case "setProperty": rs.setProperty(dataKey(a[0]), a[1]); return .void
        case "getProperty": return .value(rs.property(dataKey(a[0])))
        case "removeProperty": rs.removeProperty(dataKey(a[0])); return .void
        case "getAttributeNames": return .value(ScriptList(rs.attributeNames))
        case "findRow":
            if a.isString(0) { return .value(rs.findRow(named: try a.string(0))) }
            return .value(rs.findRow(try a.int(0)))
        case "getQualifier": return .value(rs.qualifier)
        case "getAllRows": return .value(ScriptList(rs.allRows()))
        case "getRoot": return .value(rs.root)
        case "getEngine": return .value(rs.engine)
        default: return .notFound
        }
    }

    private func callOut(_ out: Out, _ name: String, _ a: Args, simple: SimpleOut?) -> HostCallResult {
        // `doc.print(undefined)` printed "undefined" in Rhino: use the raw argument.
        let raw: Any? = a.values.isEmpty ? nil : a.values[0]
        switch name {
        case "print", "write":
            out.print(a.count == 0 ? nil : (raw ?? nil))
            return .void
        case "println":
            if a.count == 0 { out.println() } else { out.println(raw) }
            return .void
        case "getOut": return .value(out)
        case "flush": return .void
        default: return .notFound
        }
    }

    private func callQuery(_ q: Query, _ name: String, _ a: Args) -> HostCallResult {
        switch name {
        case "getAttribute": return .value(q.attribute(a.optString(0) ?? ""))
        case "setAttribute": q.setAttribute(a.optString(0) ?? "", a.optString(1)); return .void
        case "getElements": return .value(q.elements.map { ScriptList($0) })
        case "setElements":
            q.elements = (JavaSupport.list(a[0]) ?? (a[0] as? ScriptList)?.items)?.compactMap { $0 as? Element }
            return .void
        default: return .notFound
        }
    }

    private func callQualifier(_ q: Qualifier, _ name: String) -> HostCallResult {
        switch name {
        case "getId": return .value(q.id)
        case "getName": return .value(q.name)
        case "getAttributes": return .value(ScriptList(q.attributes))
        case "getSystemAttributes": return .value(ScriptList(q.systemAttributes))
        case "getAttributeForName": return .value(q.attributeForName)
        case "isSystem": return .value(q.isSystem)
        default: return .notFound
        }
    }

    private func callEObject(_ e: EObject, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "longValue": return .value(Double(try e.longValue()))
        case "intValue": return .value(Double(try e.intValue()))
        case "doubleValue": return .value(try e.doubleValue())
        case "stringValue": return .value(try e.stringValue())
        case "dateValue": return .value(try e.dateValue())
        case "booleanValue": return .value(try e.booleanValue())
        case "getValue": return .value(e.anyValue)
        case "isString": return .value(e.isString)
        case "isBoolean": return .value(e.isBoolean)
        case "numberValue": return .value(try e.numberValue().anyValue)
        case "getElement": return .value(e.element.map { $0 as Any })
        case "getAttribute": return .value(e.attribute.map { $0 as Any })
        default: return .notFound
        }
    }

    private func callEngine(_ engine: Engine, _ name: String, _ a: Args) throws -> HostCallResult {
        switch name {
        case "getQualifiers": return .value(ScriptList(engine.qualifiers()))
        case "getSystemQualifiers": return .value(ScriptList(engine.systemQualifiers()))
        case "getQualifier": return .value(engine.qualifier(withId: try a.int(0)))
        case "getQualifierByName": return .value(engine.qualifier(named: try a.string(0)))
        case "getSystemQualifier": return .value(engine.systemQualifier(named: try a.string(0)))
        case "getAttributes": return .value(ScriptList(engine.attributes()))
        case "getSystemAttributes": return .value(ScriptList(engine.systemAttributes()))
        case "getAttribute":
            if a.count >= 2, let attribute = a[1] as? Attribute {
                return .value(engine.attributeValue(element: a[0] as? Element, attribute: attribute))
            }
            return .value(engine.attribute(withId: try a.int(0)))
        case "getAttributeByName": return .value(engine.attribute(named: try a.string(0)))
        case "getSystemAttribute": return .value(engine.systemAttribute(named: try a.string(0)))
        case "getElements": return .value(ScriptList(engine.elements(qualifierId: try a.int(0))))
        case "getElement":
            if a.count >= 2 { return .value(engine.element(named: try a.string(0), qualifierId: try a.int(1))) }
            return .value(engine.element(withId: try a.int(0)))
        case "getQualifierIdForElement": return .value(engine.qualifierId(forElement: try a.int(0)))
        case "getStreamNames": return .value(ScriptList(engine.streamNames()))
        case "getStream": return .value(engine.stream(path: try a.string(0)).map { String(decoding: $0, as: UTF8.self) })
        case "getActiveBranch": return .value(engine.activeBranch)
        default: return .notFound
        }
    }
}

/// Hashable key for values put into `data` / row-set properties by scripts: strings and
/// integral numbers as themselves (so plugin caches keyed by strings are shared), other
/// values by Java equality.
func dataKey(_ value: Any?) -> AnyHashable {
    if let s = value as? String { return AnyHashable(s) }
    if let d = value as? Double, d == d.rounded(), abs(d) < 9e15 { return AnyHashable(Int(d)) }
    return AnyHashable(JavaKey(value))
}

extension PersistentValue {
    init(script value: Any?) {
        switch value {
        case nil: self = .null
        case let s as String: self = .text(s)
        case let d as Double: self = d == d.rounded() && abs(d) < 9e15 ? .int(Int(d)) : .double(d)
        case let i as Int: self = .int(i)
        case let b as Bool: self = .int(b ? 1 : 0)
        case let d as Date: self = .date(d)
        default: self = .text(JavaSupport.toString(value))
        }
    }
}

