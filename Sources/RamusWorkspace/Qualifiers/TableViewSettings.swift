// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.table.TableViewProperties,
// com.ramussoft.gui.qualifier.table.Hierarchy.

import Foundation
import RamusCore

/// Java `Hierarchy`: a custom grouping of the element table by attribute values
/// ("Hierarchy type" in Table preferences).
public struct TableHierarchy: Equatable, Sendable {
    /// Ids of the grouping attributes, outermost first (Java `hAttributes`).
    public var attributeIds: [Int]
    /// Java `showBaseHierarchy`: item rows under the groups keep their own children.
    public var showBaseHierarchy: Bool

    public init(attributeIds: [Int] = [], showBaseHierarchy: Bool = false) {
        self.attributeIds = attributeIds
        self.showBaseHierarchy = showBaseHierarchy
    }

    /// Java `getAttributes(List<Attribute>)`: the attributes still present, in hierarchy order.
    public func attributes(in list: [Attribute]) -> [Attribute] {
        attributeIds.compactMap { id in list.first { $0.id == id } }
    }

    /// Java `toString(List, GUIFramework)`: `"(A->B)"`.
    public func title(in list: [Attribute], name: (Attribute) -> String = { $0.name }) -> String {
        "(" + attributes(in: list).map(name).joined(separator: "->") + ")"
    }

    /// Java `loadHierarchy(Properties, int)`.
    public static func load(_ p: [String: String], index: Int) -> TableHierarchy {
        TableHierarchy(attributeIds: TableViewSettings.toLongs(p["hierarchicalAttributes_\(index)"]) ?? [],
                       showBaseHierarchy: p["showBaseHierarchy_\(index)"].map { $0.lowercased() == "true" } ?? false)
    }

    /// Java `storeHierarchy(Properties, int)`.
    public func store(_ p: inout [String: String], index: Int) {
        p["hierarchicalAttributes_\(index)"] = TableViewSettings.toString(attributeIds)
        p["showBaseHierarchy_\(index)"] = showBaseHierarchy ? "true" : "false"
    }
}

/// Java `TableViewProperties`: per-view settings stored in the project (engine properties stream
/// `/user/gui/table/view/<view class>.<qualifierId><prefix>.xml`).
///
/// Java keys are kept (`hideAttributes`, `hierarchyCount`, `hierarchicalAttributes_<i>`,
/// `showBaseHierarchy_<i>`, `activeHierarchy`, `selectedRows`, `expandedRows`, `attributesOrder`,
/// `showFindPanel`). Column widths/order were Swing `Options` keys
/// (`...RowTreeTableComponentX0X0_0_col_<column name>_width|_index`); they are read as a fallback
/// and written as `columnWidth_<attributeId>` / `attributesOrder`.
public struct TableViewSettings: Equatable {
    /// Java `USER_GUI_TABLE_VIEW`.
    public static let pathPrefix = "/user/gui/table/view/"
    /// Java runtime class name of the catalog tab view (anonymous subclass in QualifierPlugin);
    /// used by the fixtures' saved settings.
    public static let tabViewClassName = "com.ramussoft.gui.qualifier.QualifierPlugin$1$2"
    /// Java class name of the "Catalogs" tree view.
    public static let qualifierViewClassName = "com.ramussoft.gui.qualifier.QualifierView"
    /// Java class name of the attribute list in the Catalog preferences dialog.
    public static let preferencesAttributesClassName = "com.ramussoft.gui.qualifier.QualifierPlugin$3$1"

    public var hiddenAttributeIds: [Int] = []
    public var hierarchies: [TableHierarchy] = []
    /// -1 = base hierarchy.
    public var activeHierarchy: Int = -1
    /// Java `expandedRows`: visible row indexes (in display order) that are expanded.
    public var expandedRows: [Int] = []
    /// Java `selectedRows`: selected visible row indexes.
    public var selectedRows: [Int] = []
    /// Column order (attribute ids, as displayed).
    public var attributesOrder: [Int] = []
    /// Column widths in points, by attribute id.
    public var columnWidths: [Int: Double] = [:]
    public var showFindPanel: Bool = false
    /// Java columns widths by column title (legacy Swing keys), used when `columnWidths` lacks an id.
    public var legacyColumnWidths: [String: Double] = [:]
    /// Java legacy column indexes by column title.
    public var legacyColumnIndexes: [String: Int] = [:]
    /// All other keys found in the stream (kept verbatim on save).
    public var otherKeys: [String: String] = [:]

    public init() {}

    /// The active custom hierarchy, nil for the base one.
    public var currentHierarchy: TableHierarchy? {
        activeHierarchy >= 0 && activeHierarchy < hierarchies.count ? hierarchies[activeHierarchy] : nil
    }

    /// Stream path for a view (Java `getPropertiesName`).
    public static func path(viewClassName: String, qualifierId: Int, prefix: String = "") -> String {
        pathPrefix + viewClassName + "." + String(qualifierId) + prefix + ".xml"
    }

    // MARK: Java helpers

    /// Java `toString(long[])`: `"[1, 2]"`.
    public static func toString(_ a: [Int]) -> String { "[" + a.map(String.init).joined(separator: ", ") + "]" }

    /// Java `toLongs(String)` (tokens split by `[`, `]`, `,`, space).
    public static func toLongs(_ s: String?) -> [Int]? {
        guard let s = s else { return nil }
        return s.split(whereSeparator: { "[], ".contains($0) }).compactMap { Int($0) }
    }

    // MARK: Load / store

    /// Java `load(Engine, TableView)`.
    public static func load(engine: Engine, path: String) -> TableViewSettings {
        let p = engine.properties(path: path)
        var s = TableViewSettings()
        s.hiddenAttributeIds = toLongs(p["hideAttributes"]) ?? []
        if let c = p["hierarchyCount"].flatMap({ Int($0) }), c > 0 {
            s.hierarchies = (0..<c).map { TableHierarchy.load(p, index: $0) }
        }
        s.activeHierarchy = p["activeHierarchy"].flatMap { Int($0) } ?? -1
        s.expandedRows = toLongs(p["expandedRows"]) ?? []
        s.selectedRows = toLongs(p["selectedRows"]) ?? []
        s.attributesOrder = toLongs(p["attributesOrder"]) ?? []
        if let f = p["showFindPanel"] { s.showFindPanel = f == "1" || f.lowercased() == "true" }
        let known: Set<String> = ["hideAttributes", "hierarchyCount", "activeHierarchy", "expandedRows", "selectedRows",
                                  "attributesOrder", "showFindPanel"]
        for (k, v) in p where !known.contains(k) {
            if k.hasPrefix("columnWidth_"), let id = Int(k.dropFirst("columnWidth_".count)), let w = Double(v) {
                s.columnWidths[id] = w
            } else if k.hasPrefix("hierarchicalAttributes_") || k.hasPrefix("showBaseHierarchy_") {
                continue
            } else if let r = k.range(of: "_col_"), k.hasSuffix("_width"), let w = Double(v) {
                let name = String(k[r.upperBound..<k.index(k.endIndex, offsetBy: -"_width".count)])
                s.legacyColumnWidths[name] = w
                s.otherKeys[k] = v
            } else if let r = k.range(of: "_col_"), k.hasSuffix("_index"), let i = Int(v) {
                let name = String(k[r.upperBound..<k.index(k.endIndex, offsetBy: -"_index".count)])
                s.legacyColumnIndexes[name] = i
                s.otherKeys[k] = v
            } else {
                s.otherKeys[k] = v
            }
        }
        return s
    }

    /// The properties written by `store` (Java `store(Engine, TableView)`).
    public func properties() -> [String: String] {
        var p = otherKeys
        p["hideAttributes"] = Self.toString(hiddenAttributeIds)
        p["hierarchyCount"] = String(hierarchies.count)
        for (i, h) in hierarchies.enumerated() { h.store(&p, index: i) }
        p["activeHierarchy"] = String(activeHierarchy)
        p["selectedRows"] = Self.toString(selectedRows)
        p["expandedRows"] = Self.toString(expandedRows)
        p["attributesOrder"] = Self.toString(attributesOrder)
        p["showFindPanel"] = showFindPanel ? "1" : "0"
        for (id, w) in columnWidths { p["columnWidth_\(id)"] = String(Int(w.rounded())) }
        return p
    }

    /// Java `store(Engine, TableView)`; on failure Java deleted the stream.
    public func store(engine: Engine, path: String) {
        engine.setProperties(path: path, properties())
    }
}
