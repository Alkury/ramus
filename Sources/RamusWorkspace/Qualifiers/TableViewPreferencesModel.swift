// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.table.{TableViewPreferenciesDialog,
// AttributeHierarchyEditorDialog, AttributeHierarchyEditorPanel}.

import Foundation
import Observation
import RamusCore

/// View-model of "Table preferences" (Java `TableViewPreferenciesDialog`): visible columns and
/// the hierarchy type (base or a custom grouping).
@Observable
public final class TableViewPreferencesModel {
    public struct ColumnChoice: Identifiable, Equatable {
        public let id: Int
        public let title: String
        /// The name column can't be hidden (its check box is disabled).
        public let isLocked: Bool
    }

    public let table: ElementTableModel
    public let columns: [ColumnChoice]
    /// Checked = visible.
    public var visible: Set<Int>
    public private(set) var hierarchies: [TableHierarchy]
    /// -1 = "Base hierarchy".
    public var activeHierarchy: Int

    public init(table: ElementTableModel) {
        self.table = table
        let attrs = table.qualifier.attributes
        columns = attrs.map { ColumnChoice(id: $0.id, title: table.columnTitle($0), isLocked: $0.id == table.qualifier.attributeForName) }
        visible = Set(attrs.map(\.id)).subtracting(table.settings.hiddenAttributeIds)
            .union(attrs.filter { $0.id == table.qualifier.attributeForName }.map(\.id))
        hierarchies = table.settings.hierarchies
        activeHierarchy = table.settings.activeHierarchy
    }

    /// Combo items: "Base hierarchy", every saved hierarchy "(A->B)", "New hierarchy type".
    public var hierarchyTitles: [String] {
        let lang = table.options.language
        return [QualifierStrings.string("BaseHierarchy", language: lang)]
            + hierarchies.map { $0.title(in: table.qualifier.attributes, name: table.columnTitle) }
            + [QualifierStrings.string("NewHierarchyType", language: lang)]
    }

    /// "..." button enabled for an existing custom hierarchy.
    public var canEditHierarchy: Bool { activeHierarchy >= 0 && activeHierarchy < hierarchies.count }

    /// Editor for a new hierarchy (the "New hierarchy type" item).
    public func makeNewHierarchyEditor() -> HierarchyEditorModel {
        HierarchyEditorModel(attributes: table.qualifier.attributes, hierarchy: TableHierarchy(), title: table.columnTitle)
    }

    /// Editor for the selected hierarchy ("...").
    public func makeEditor() -> HierarchyEditorModel? {
        guard canEditHierarchy else { return nil }
        return HierarchyEditorModel(attributes: table.qualifier.attributes, hierarchy: hierarchies[activeHierarchy],
                                    title: table.columnTitle)
    }

    /// Result of the hierarchy editor: nil (cancel) keeps everything; an empty hierarchy removes
    /// the edited one (Java); a new one is appended and selected.
    public func applyEditor(_ result: TableHierarchy?, editingExisting: Bool) {
        guard let h = result else {
            if !editingExisting { activeHierarchy = -1 }
            return
        }
        if editingExisting, canEditHierarchy {
            if h.attributeIds.isEmpty {
                hierarchies.remove(at: activeHierarchy)
                activeHierarchy = -1
            } else {
                hierarchies[activeHierarchy] = h
            }
        } else if !h.attributeIds.isEmpty {
            hierarchies.append(h)
            activeHierarchy = hierarchies.count - 1
        } else {
            activeHierarchy = -1
        }
    }

    /// Java OK: stores hidden attributes, hierarchies and the active one; refreshes the table.
    public func save() {
        var s = table.settings
        s.hiddenAttributeIds = columns.filter { !$0.isLocked && !visible.contains($0.id) }.map(\.id)
        s.hierarchies = hierarchies
        s.activeHierarchy = activeHierarchy
        table.apply(settings: s)
        table.saveSettings()
    }
}

/// Java `AttributeHierarchyEditorPanel` ("Hierarchy type" dialog): "Present attributes" (left)
/// and ordered "Hierarchical attributes" (right) with move buttons, plus
/// "Show child items for base hierarchy".
@Observable
public final class HierarchyEditorModel {
    public struct Item: Identifiable, Equatable {
        public let id: Int
        public let title: String
    }

    private let all: [Item]
    public private(set) var present: [Item]
    public private(set) var hierarchical: [Item]
    public var showBaseHierarchy: Bool

    public init(attributes: [Attribute], hierarchy: TableHierarchy, title: (Attribute) -> String = { $0.name }) {
        all = attributes.map { Item(id: $0.id, title: title($0)) }
        hierarchical = hierarchy.attributeIds.compactMap { id in attributes.first { $0.id == id }.map { Item(id: $0.id, title: title($0)) } }
        present = all.filter { a in !hierarchy.attributeIds.contains(a.id) }
        showBaseHierarchy = hierarchy.showBaseHierarchy
    }

    /// "Move selected attributes right": appended to the hierarchy.
    public func moveRight(_ ids: [Int]) {
        for id in ids { if let i = present.firstIndex(where: { $0.id == id }) { hierarchical.append(present.remove(at: i)) } }
    }

    /// "Move selected attributes left": reinserted in the original attribute order.
    public func moveLeft(_ ids: [Int]) {
        for id in ids { if let i = hierarchical.firstIndex(where: { $0.id == id }) { present.append(hierarchical.remove(at: i)) } }
        present = all.filter { a in present.contains(a) }
    }

    public func moveAllRight() { moveRight(present.map(\.id)) }
    public func moveAllLeft() { moveLeft(hierarchical.map(\.id)) }

    public func moveUp(_ id: Int) {
        guard let i = hierarchical.firstIndex(where: { $0.id == id }), i > 0 else { return }
        hierarchical.swapAt(i, i - 1)
    }

    public func moveDown(_ id: Int) {
        guard let i = hierarchical.firstIndex(where: { $0.id == id }), i < hierarchical.count - 1 else { return }
        hierarchical.swapAt(i, i + 1)
    }

    /// OK result (Java: an empty right list returns null = no / delete hierarchy).
    public var result: TableHierarchy {
        TableHierarchy(attributeIds: hierarchical.map(\.id), showBaseHierarchy: showBaseHierarchy)
    }
}
