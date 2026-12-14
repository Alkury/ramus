// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.select.{QualifierModel,
// QualifierTable, TableRowHeader, TableRowHeaderModel}, com.ramussoft.gui.qualifier.QualifierSelectComponent,
// com.ramussoft.gui.qualifier.table.SelectableTableView.showRowSelectDialog,
// com.ramussoft.gui.qualifier.HistoryDialog.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// Catalog picker (Java `QualifierSelectComponent`): the Catalogs tree fully expanded with a
/// check box (or radio button when `uniqueSelect`) per catalog; folders get a box only when
/// `allowGroups` (Java `all`). Used by "Move item(s) to other catalog", Import/Export Catalogs.
@Observable
public final class QualifierSelectModel {
    public struct Item: Identifiable, Equatable {
        /// Element id in the Catalogs qualifier.
        public let id: Int
        public let qualifierId: Int?
        public let name: String
        public let code: String
        public let depth: Int
        public let isFolder: Bool
        /// False for folders when groups are not selectable (plain label).
        public let isSelectable: Bool
    }

    public let engine: Engine
    public let uniqueSelect: Bool
    public let allowGroups: Bool
    public private(set) var items: [Item] = []
    /// Checked tree element ids.
    public private(set) var checked: Set<Int> = []

    public init(engine: Engine, uniqueSelect: Bool, allowGroups: Bool, language: QualifierLanguage = .current) {
        self.engine = engine
        self.uniqueSelect = uniqueSelect
        self.allowGroups = allowGroups
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        let rs = RowSet(engine: engine, qualifier: qq, attributes: [StandardAttributesPlugin.attributeNameAttribute(engine)],
                        readOnly: true)
        defer { rs.close() }
        func walk(_ rows: [Row], depth: Int) {
            for r in rows {
                let folder = r.childCount > 0
                items.append(Item(id: r.elementId, qualifierId: r.element.flatMap { StandardAttributesPlugin.qualifierId(engine, element: $0) },
                                  name: r.name, code: r.code, depth: depth, isFolder: folder,
                                  isSelectable: !folder || allowGroups))
                walk(r.children, depth: depth + 1)
            }
        }
        walk(rs.root.children, depth: 0)
    }

    /// Dialog title "Catalogs".
    public static func title(_ language: QualifierLanguage = .current) -> String {
        QualifierStrings.string("QualifierView", language: language)
    }

    public func toggle(_ id: Int) {
        guard let item = items.first(where: { $0.id == id }), item.isSelectable else { return }
        if checked.contains(id) { checked.remove(id) } else {
            if uniqueSelect { checked = [] }
            checked.insert(id)
        }
    }

    /// Checked catalogs (tree order).
    public var selectedQualifiers: [Qualifier] {
        items.filter { checked.contains($0.id) }.compactMap { $0.qualifierId.flatMap { engine.qualifier(withId: $0) } }
    }

    /// Java "Move item(s) to other catalog" OK: message when nothing is checked.
    public func validate(language: QualifierLanguage = .current) -> String? {
        checked.isEmpty ? QualifierStrings.string("CheckQualifierFirst", language: language) : nil
    }
}

/// "Select items" dialog (Java `SelectableTableView.showRowSelectDialog`): an element table with
/// check boxes (or radio buttons); returns the checked rows. Used by "Join items".
@Observable
public final class ElementSelectDialogModel {
    public let table: ElementTableModel
    public let isReadOnly: Bool

    public init(engine: Engine, accessRules: AccessRules, qualifier: Qualifier, selectType: SelectType,
                readOnly: Bool = false, selectAll: Bool = false, language: QualifierLanguage = .current) {
        table = ElementTableModel(engine: engine, accessRules: accessRules, qualifier: qualifier,
                                  options: .init(settingsViewClassName: TableViewSettings.tabViewClassName, isEditable: !readOnly,
                                                 selectType: selectType, language: language))
        isReadOnly = readOnly
        if selectAll { table.checkAll() }
    }

    public var title: String { QualifierStrings.string("SelectElementDialog.Title", language: table.options.language) }

    /// Toolbar (only when not read-only).
    public var toolbar: [QualifierAction?] {
        isReadOnly ? [.checkAll, .uncheckAll] : QualifierActions.selectDialog
    }

    /// OK validation: "You did not select any item." when nothing is checked.
    public func validate() -> String? {
        table.checkedElementIds.isEmpty ? QualifierStrings.string("SelectElementDialog.NoSelection", language: table.options.language) : nil
    }

    public var result: [Int] { table.checkedElementIdsInOrder }

    public func close() { table.close() }
}

/// History dialog (Java `HistoryDialog`): recorded values of one cell, oldest first.
public struct HistoryModel {
    public struct Entry: Equatable {
        public let date: Date?
        public let display: CellDisplay
    }

    /// "History | <element> | <attribute>".
    public let title: String
    public let entries: [Entry]
    /// Column titles "Time" / "Value".
    public let columnTitles: [String]

    public init(engine: Engine, element: Element, attribute: Attribute, language: QualifierLanguage = .current) {
        title = QualifierStrings.string("HistoryDialog.title", language: language) + " | " + element.name + " | " + attribute.name
        entries = StandardAttributesPlugin.history(engine, element: element, attribute: attribute).map {
            Entry(date: $0.date, display: AttributeDisplayRegistry.display(
                $0.value, context: CellContext(engine: engine, attribute: attribute, element: element, language: language)))
        }
        columnTitles = [QualifierStrings.string("Attribute.HistoryTime", language: language),
                        QualifierStrings.string("Attribute.HistoryValue", language: language)]
    }
}
