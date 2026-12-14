// Part of Ramus for macOS, GPL-3.0.
// Classifiers (catalogs), their items and attributes, reports and Excel export for agents.

import Foundation
import RamusAttributes
import RamusCore
import RamusExcel
import RamusReports
import RamusWorkspace

extension AgentSession {

    // MARK: - Classifiers

    func withCatalogTree<T>(_ body: (QualifierTreeModel) throws -> T) throws -> T {
        let doc = try requireDocument()
        let t = QualifierTreeModel(document: doc)
        defer { t.close() }
        t.table.expandAll()
        return try body(t)
    }

    func resolveClassifier(_ ref: Any?) throws -> Qualifier {
        _ = try requireDocument()
        let user = engine.qualifiers().filter { !$0.isSystem }
        if let id = J.int(ref), let q = user.first(where: { $0.id == id }) { return q }
        if let name = J.string(ref), let q = user.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return q }
        throw AgentError("No classifier '\(ref.map { "\($0)" } ?? "")'. Use list_classifiers.")
    }

    public func listClassifiers() throws -> [JSONObject] {
        let models = Set(models().map { $0.0.id })
        return try withCatalogTree { t in
            var out: [JSONObject] = []
            var stack: [(depth: Int, node: JSONObject)] = []
            func pop(to depth: Int) {
                while let last = stack.last, last.depth >= depth {
                    stack.removeLast()
                    if var parent = stack.popLast() {
                        var kids = parent.node["children"] as? [JSONObject] ?? []
                        kids.append(last.node)
                        parent.node["children"] = kids
                        stack.append(parent)
                    } else {
                        out.append(last.node)
                    }
                }
            }
            for r in t.table.rows {
                let title = r.cells.first?.text ?? ""
                guard let eid = r.elementId, !title.isEmpty else { continue }
                var n: JSONObject = ["name": title, "code": r.code]
                if let q = t.qualifier(forElement: eid) {
                    if models.contains(q.id) { continue }
                    n["id"] = q.id
                    n["items"] = engine.elements(qualifierId: q.id).count
                }
                pop(to: r.depth)
                stack.append((r.depth, n))
            }
            pop(to: 0)
            return out
        }
    }

    public func createClassifier(name: String, attributes: [JSONObject]) throws -> JSONObject {
        let q: Qualifier = try withCatalogTree { t in
            guard let q = t.createCatalog(name: name) else { throw AgentError("Could not create classifier '\(name)'.") }
            return q
        }
        try ensureNameAttribute(q)
        for a in attributes {
            guard let n = J.string(a["name"]) else { continue }
            _ = try addAttribute(classifier: q.id, name: n, type: J.string(a["type"]))
        }
        return ["id": q.id, "name": q.name, "attributes": resolvedAttributes(q).map(\.name)]
    }

    func ensureNameAttribute(_ q: Qualifier) throws {
        try ModelFactory.ensureNameAttribute(document: try requireDocument(), q)
    }

    func resolvedAttributes(_ q: Qualifier) -> [Attribute] {
        (engine.qualifier(withId: q.id) ?? q).attributes
    }

    static let typeAliases: [String: (String, String)] = [
        "text": ("Core", "Text"), "number": ("Core", "Double"), "double": ("Core", "Double"),
        "integer": ("Core", "Long"), "long": ("Core", "Long"), "date": ("Core", "Date"),
        "boolean": ("Core", "Boolean"), "bool": ("Core", "Boolean"), "html": ("Core", "HTMLText"),
        "currency": ("Core", "Currency"), "variant": ("Core", "Variant"), "file": ("Core", "File"),
    ]

    public func addAttribute(classifier: Any?, name: String, type: String?) throws -> JSONObject {
        let q = try resolveClassifier(classifier)
        let key = (type ?? "text").lowercased()
        let (plugin, typeName): (String, String)
        if let alias = Self.typeAliases[key] { (plugin, typeName) = alias } else {
            let parts = (type ?? "").split(separator: ".").map(String.init)
            guard parts.count == 2 else {
                throw AgentError("Attribute type: text, number, integer, date, boolean, html, currency, variant, file — or Plugin.Type.")
            }
            (plugin, typeName) = (parts[0], parts[1])
        }
        guard let at = engine.attributeTypes().first(where: { $0.pluginName == plugin && $0.typeName == typeName }) else {
            throw AgentError("Attribute type \(plugin).\(typeName) is not available.")
        }
        let doc = try requireDocument()
        try ensureNameAttribute(q)
        let prefs = QualifierPreferencesModel(engine: engine, accessRules: doc.accessRules, qualifier: engine.qualifier(withId: q.id) ?? q)
        guard let a = prefs.createAttribute(name: name, type: at) else { throw AgentError("Could not create attribute '\(name)'.") }
        guard prefs.save() else { throw AgentError("Could not add '\(name)': \(prefs.validate().joined(separator: "; "))") }
        return ["attribute_id": a.id, "name": a.name, "type": "\(plugin).\(typeName)", "classifier": q.name]
    }

    func withTable<T>(_ q: Qualifier, _ body: (ElementTableModel) throws -> T) throws -> T {
        let doc = try requireDocument()
        let t = ElementTableModel(document: doc, qualifier: q)
        defer { t.close() }
        t.expandAll()
        return try body(t)
    }

    public func listItems(classifier: Any?) throws -> JSONObject {
        let q = try resolveClassifier(classifier)
        return try withTable(q) { t in
            let titles = t.columns.map(\.title)
            var parents: [Int: Int] = [:]
            var stack: [(Int, Int)] = []
            let rows: [JSONObject] = t.rows.compactMap { r in
                guard let id = r.elementId else { return nil }
                while let last = stack.last, last.0 >= r.depth { stack.removeLast() }
                if let p = stack.last { parents[id] = p.1 }
                stack.append((r.depth, id))
                var o: JSONObject = ["id": id, "code": r.code, "name": r.title]
                if let p = parents[id] { o["parent"] = p }
                var values: JSONObject = [:]
                for (title, cell) in zip(titles, r.cells) where !cell.isPlaceholder && !cell.text.isEmpty && title != titles.first {
                    values[title] = cell.text
                }
                if !values.isEmpty { o["values"] = values }
                return o
            }
            return ["classifier": ["id": q.id, "name": q.name] as JSONObject, "columns": titles, "items": rows]
        }
    }

    public func addItems(classifier: Any?, items: [JSONObject]) throws -> JSONObject {
        let q = try resolveClassifier(classifier)
        var created: [JSONObject] = []
        var byName: [String: Int] = [:]
        try withTable(q) { t in
            for it in items {
                guard let name = J.string(it["name"]), !name.isEmpty else { throw AgentError("Every item needs a name.") }
                var parent = J.int(it["parent"])
                if parent == nil, let pn = J.string(it["parent"]) {
                    parent = byName[pn] ?? engine.element(named: pn, qualifierId: q.id)?.id
                    if parent == nil { throw AgentError("Parent '\(pn)' not found in \(q.name).") }
                }
                let id: Int?
                if let parent {
                    t.select(elementIds: [parent])
                    id = t.addChildElement()
                } else {
                    // New items go after the selected row's siblings: select a top-level row.
                    if let top = t.rows.first(where: { $0.depth == t.rows.first?.depth && $0.elementId != nil })?.elementId {
                        t.select(elementIds: [top])
                    } else {
                        t.selection = []
                    }
                    id = t.addElement()
                }
                guard let id else { throw AgentError("Could not add '\(name)' to \(q.name).") }
                _ = t.rename(elementId: id, to: name, allowDuplicateName: true)
                byName[name] = id
                created.append(["id": id, "name": name])
            }
        }
        for (it, c) in zip(items, created) {
            if let values = it["values"] as? JSONObject, !values.isEmpty, let id = J.int(c["id"]) {
                _ = try setValues(item: id, values: values)
            }
        }
        return ["classifier": q.name, "created": created]
    }

    public func setValues(item: Int, values: JSONObject) throws -> JSONObject {
        let doc = try requireDocument()
        guard let el = engine.element(withId: item) else { throw AgentError("No item with id \(item).") }
        let insp = ElementInspectorModel(engine: engine, accessRules: doc.accessRules)
        defer { insp.close() }
        insp.select(element: el)
        var unknown: [String] = []
        for (key, v) in values {
            let field = J.int(key).flatMap { insp.field(for: $0) }
                ?? insp.fields.first { $0.title.caseInsensitiveCompare(key) == .orderedSame }
            guard let field else { unknown.append(key); continue }
            let text = J.string(v) ?? (v is NSNull ? "" : "\(v)")
            guard field.setText(text) else { throw AgentError("'\(key)': \(field.error ?? "invalid value")") }
        }
        if !unknown.isEmpty {
            throw AgentError("Unknown attribute(s) \(unknown) for this item. Available: \(insp.fields.map(\.title)). Add one with add_attribute.")
        }
        switch insp.apply(confirmed: true) {
        case .invalid(_, let m): throw AgentError(m)
        default: break
        }
        return ["item": item, "values": Dictionary(uniqueKeysWithValues: insp.fields.map { ($0.title, $0.displayText) })]
    }

    public func deleteItems(classifier: Any?, ids: [Int]) throws -> JSONObject {
        let q = try resolveClassifier(classifier)
        return try withTable(q) { t in
            let c = t.delete(ids: ids)
            if let p = c.problem {
                throw AgentError(p == .hasChildren ? "Delete the children first (or delete them together)." : "These items cannot be deleted.")
            }
            guard t.confirmDelete(c) else { throw AgentError("Delete was refused.") }
            return ["deleted": ids]
        }
    }

    // MARK: - Catalog transfer

    public func exportCatalogs(_ refs: [Any], path: String) throws -> JSONObject {
        let qs = try refs.map { try resolveClassifier($0) }
        let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let r = try CatalogTransfer.export(qs, from: engine, to: u)
        return ["saved": u.path, "catalogs": r.catalogs, "items": r.created, "skipped_attributes": r.skippedAttributes]
    }

    public func importCatalogs(path: String, names: [String]?, updateExisting: Bool) throws -> JSONObject {
        let doc = try requireDocument()
        let (src, list) = try CatalogTransfer.catalogs(in: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        defer { src.close() }
        let chosen = names.map { n in list.filter { n.contains($0.name) } } ?? list
        let r = try CatalogTransfer.copy(chosen, from: src.engine, to: doc.engine, rules: doc.accessRules,
                                         options: .init(updateExisting: updateExisting))
        return ["catalogs": r.catalogs, "created": r.created, "updated": r.updated, "skipped_attributes": r.skippedAttributes]
    }

    // MARK: - Reports and export

    public func listReports() throws -> [JSONObject] {
        _ = try requireDocument()
        return RamusReports.reportQuery(engine).htmlReports().map { ["id": $0.id, "name": $0.name] }
    }

    public func runReport(_ ref: Any?, path: String?) throws -> JSONObject {
        _ = try requireDocument()
        let reports = RamusReports.reportQuery(engine).htmlReports()
        guard let el = reports.first(where: { $0.id == J.int(ref) || $0.name == J.string(ref) }) else {
            throw AgentError("No report '\(ref.map { "\($0)" } ?? "")'. Use list_reports.")
        }
        let html = try RamusReports.reportQuery(engine).htmlReport(el, parameters: [:])
        if let path {
            let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            try html.write(to: u, atomically: true, encoding: .utf8)
            return ["report": el.name, "saved": u.path, "bytes": html.utf8.count]
        }
        return ["report": el.name, "html": html]
    }

    public func exportClassifier(_ ref: Any?, path: String) throws -> JSONObject {
        let q = try resolveClassifier(ref)
        let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let written = try ExcelQualifierIO.export(qualifier: q, engine: engine, to: u)
        return ["saved": written.path]
    }
}
