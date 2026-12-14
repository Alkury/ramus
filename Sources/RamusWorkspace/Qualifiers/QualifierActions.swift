// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the Swing `AbstractAction`s of module gui-qualifier
// (com.ramussoft.gui, .qualifier, .qualifier.table, .elist, .branches): ACTION_COMMAND_KEY,
// SMALL_ICON resource, ACCELERATOR_KEY, getActions() order and refreshActions() rules,
// captured declaratively. Enablement is evaluated by each view-model's `isEnabled(_:)`.

import Foundation

/// Every user action of the ported packages.
public enum QualifierAction: String, CaseIterable, Sendable {
    // Element table (AbstractTableView / TableView / TableTabView / SelectableTableView)
    case createElement, createChildElement, insertElement, setElementIcon, sortByName, selectUnconnected
    case joinElements, setElementQualifier, copyElementsToQualifier, elementsToQualifier, deleteElement
    case expandAll, collapseAll, tablePreferences
    case moveUp, moveDown, moveLeft, moveRight, cut, copy, paste, find, findNext, rename
    case checkAll, uncheckAll
    case recalculate, setFormula, showHistory
    case print, pageSetup, printPreview
    // Catalogs tree (QualifierView)
    case openQualifier, qualifierPreferences, convertQualifierToElements
    // Catalog preferences dialog (QualifierPreferencesPanel)
    case createAttribute, sortAttributesByName, deleteAttribute, attributePreferences
    // Menus (QualifierPlugin Tools menu, StandardFilePlugin File menu)
    case qualifiersQualifierAttributes, importQualifiers, exportQualifiers, exit
    // Projections (elist)
    case createElementList, deleteElementList, openElementList, openElementListInTable, elementListProperties
    case elementListRevert
    // Versions of data (branches)
    case activateBranch, addBranchChild, editBranchComment
}

/// Keyboard shortcut. `command` is the platform menu modifier (Java `getMenuShortcutKeyMask()`);
/// `control` is a literal Ctrl the Java code hard-wired (`CTRL_MASK`).
public struct KeyShortcut: Equatable, Sendable, CustomStringConvertible {
    public enum Modifier: String, Sendable, CaseIterable { case command, control, shift, option }
    /// Key: a character ("i", "+") or a name ("delete", "f2", "f3", "keypad+", "insert", "f4").
    public var key: String
    public var modifiers: [Modifier]

    public init(_ key: String, _ modifiers: [Modifier] = []) {
        self.key = key
        self.modifiers = modifiers
    }

    public var description: String {
        let m = modifiers.map { ["command": "⌘", "control": "⌃", "shift": "⇧", "option": "⌥"][$0.rawValue]! }.joined()
        return m + key.uppercased()
    }
}

/// Static description of an action (Java `putValue(...)` calls).
public struct QualifierActionDescriptor: Sendable {
    public let action: QualifierAction
    /// Java ACTION_COMMAND_KEY (resource key of the title / tooltip).
    public let titleKey: String
    /// Java SMALL_ICON resource (legacy icon file, classpath path), nil = none.
    public let icon: String?
    public let shortcut: KeyShortcut?
    /// Java SELECTED_KEY actions (toggle buttons).
    public let isToggle: Bool
    /// Where Java showed it.
    public let placement: String
    /// When Java enabled it (documentation; the models implement it in `isEnabled`).
    public let enablement: String

    public func title(_ language: QualifierLanguage = .current) -> String {
        QualifierStrings.string(titleKey, language: language)
    }
}

/// The declarative action list (Java plugin/action registration of gui-qualifier).
public enum QualifierActions {
    private static let t = "/com/ramussoft/gui/table/"
    private static let g = "/com/ramussoft/gui/"

    private static func d(_ a: QualifierAction, _ key: String, _ icon: String?, _ shortcut: KeyShortcut? = nil,
                          toggle: Bool = false, _ placement: String, _ enablement: String) -> QualifierActionDescriptor {
        QualifierActionDescriptor(action: a, titleKey: key, icon: icon, shortcut: shortcut, isToggle: toggle,
                                  placement: placement, enablement: enablement)
    }

    public static let all: [QualifierActionDescriptor] = [
        d(.createElement, "CreateElement", t + "add.png", KeyShortcut("keypad+", [.command]),
          "element table + catalogs tree: toolbar, context menu", "canCreateElement(qualifier)"),
        d(.createChildElement, "CreateChildElement", t + "add-child.png", nil,
          "defined but not listed in Java toolbars; Swift: context menu", "a row is selected and canCreateElement"),
        d(.insertElement, "Swift.Action.InsertElement", t + "add.png", KeyShortcut("insert", []),
          "Swift addition (context menu)", "a real row is selected and canCreateElement"),
        d(.setElementIcon, "SetElementIcon", g + "set-icon.png", KeyShortcut("i", [.command]),
          "element table + catalogs tree", "selection non-empty, first row may update the hierarchical attribute"),
        d(.sortByName, "Action.SortByName", t + "sort-incr.png", nil,
          "element table + catalogs tree", "canUpdateQualifier(qualifier)"),
        d(.selectUnconnected, "Action.SelectUnconnected", t + "select-unconnected.png", nil,
          "element table + catalogs tree", "always"),
        d(.joinElements, "Action.JoinElements", t + "join-elements.png", nil,
          "element table", "selection of leaf rows only and canDeleteElements(selection)"),
        d(.setElementQualifier, "Action.SetElementQualifier", t + "set-element-qualifier.png", nil,
          "element table", "same as delete"),
        d(.copyElementsToQualifier, "Swift.Action.CopyElementsToQualifier", t + "set-element-qualifier.png", nil,
          "Swift addition (context menu)", "a real row is selected"),
        d(.elementsToQualifier, "Action.ElementsToQualifier", t + "element-to-qualifier.png", nil,
          "element table (catalog tab only)", "canCreateQualifier() and the table has rows"),
        d(.deleteElement, "DeleteElement", t + "delete.png", nil,
          "element table + catalogs tree", "selection of real leaf rows, canDeleteElements; catalogs: canDeleteQualifier too"),
        d(.expandAll, "ExpandAll", t + "expand.png", KeyShortcut("e", [.command, .shift]),
          "element table + catalogs tree (after a separator)", "always"),
        d(.collapseAll, "CollapseAll", t + "collapse.png", KeyShortcut("c", [.command, .shift]),
          "element table + catalogs tree", "always"),
        d(.tablePreferences, "TableViewPreferencies", t + "table-preferencies.png", nil,
          "element table (after a separator)", "always"),
        d(.moveUp, "Swift.Action.MoveUp", t + "move-up.png", KeyShortcut("↑", [.command, .option]),
          "Swift addition (Java: drag & drop only)", "selected rows have a non-selected previous sibling and are editable"),
        d(.moveDown, "Swift.Action.MoveDown", t + "move-down.png", KeyShortcut("↓", [.command, .option]),
          "Swift addition", "selected rows have a non-selected next sibling and are editable"),
        d(.moveLeft, "Swift.Action.MoveLeft", t + "move-left.png", KeyShortcut("←", [.command, .option]),
          "Swift addition", "selected rows are not top-level"),
        d(.moveRight, "Swift.Action.MoveRight", t + "move-right.png", KeyShortcut("→", [.command, .option]),
          "Swift addition (Java RowMover.moveRight)", "selected rows have a previous sibling that accepts children"),
        d(.cut, "Swift.Action.Cut", nil, KeyShortcut("x", [.command]), "Swift addition (Edit menu)", "real rows selected and deletable"),
        d(.copy, "Swift.Action.Copy", nil, KeyShortcut("c", [.command]),
          "Java RowTreeTable: Menu+C / Menu+Insert copied rows as tab-separated text", "rows selected"),
        d(.paste, "Swift.Action.Paste", nil, KeyShortcut("v", [.command]), "Swift addition (Edit menu)", "clipboard holds rows"),
        d(.find, "FindPanel.Find", nil, KeyShortcut("f", [.command]),
          "element table: shows the find bar (RowTreeTableComponent)", "always"),
        d(.findNext, "FindPanel.FindNext", t + "findnext.gif", KeyShortcut("f3"), "find bar", "find text not empty"),
        d(.rename, "Swift.Action.Rename", nil, KeyShortcut("f2"),
          "Java: F2 or slow second click edits the selected cell", "a real row selected and its name cell editable"),
        d(.checkAll, "Action.CheckAll", t + "check-all.png", nil,
          "select-items dialog (SelectableTableView)", "select type is CHECK"),
        d(.uncheckAll, "Action.UncheckAll", t + "uncheck-all.png", nil, "select-items dialog", "select type is CHECK"),
        d(.recalculate, "Action.Recalculate", t + "recalculate.png", nil,
          "catalog tab (EvalGUIPlugin; needs RamusEval)", "canCreateElement and the catalog has manual formulas"),
        d(.setFormula, "Action.SetFormula", t + "formula.png", nil,
          "catalog tab (EvalGUIPlugin; needs RamusEval)", "a cell of a real row selected and canUpdateElement"),
        d(.showHistory, "Action.ShowHistory", t + "history.png", nil,
          "catalog tab (QualifierHistoryPlugin)", "a cell of a real row selected and it has history"),
        d(.print, "Action.Print", g + "print.png", KeyShortcut("p", [.command]),
          "File menu + Print toolbar (ActionLevel.VIEW)", "active view is a table view"),
        d(.pageSetup, "Action.PageSetup", g + "page-setup.png", nil, "File menu + Print toolbar", "active view is a table view"),
        d(.printPreview, "Action.PrintPreview", g + "print-preview.png", nil, "File menu + Print toolbar",
          "active view is a table view"),
        d(.openQualifier, "Action.OpenQualifier", g + "open.png", KeyShortcut("o", [.control, .shift]),
          "catalogs tree (also double-click)", "lead selected row is a leaf catalog"),
        d(.qualifierPreferences, "QualifierPreferencies", g + "preferencies.png", KeyShortcut("p", [.command, .shift]),
          "catalogs tree", "a row is selected"),
        d(.convertQualifierToElements, "Action.ConvertQualifierToElements", t + "qualifier-to-element.png", nil,
          "catalogs tree", "exactly one row with children, all leaf catalogs under it updatable"),
        d(.createAttribute, "CreateAttribute", t + "add.png", KeyShortcut("keypad+", [.control]),
          "catalog preferences: Attributes tab toolbar + popup", "canCreateAttribute()"),
        d(.sortAttributesByName, "Action.SortByName", t + "sort-incr.png", nil, "catalog preferences: Attributes tab", "always"),
        d(.deleteAttribute, "DeleteAttribute", t + "delete.png", KeyShortcut("delete"),
          "catalog preferences: Attributes tab", "selected rows are leaves and canDeleteAttribute"),
        d(.attributePreferences, "AttributePreferencies", g + "preferencies.png", nil,
          "catalog preferences: Attributes tab (after a separator; also double-click)", "a row is selected"),
        d(.qualifiersQualifierAttributes, "Action.QualifiersQualifierAttributes", nil, nil, "Tools menu", "always"),
        d(.importQualifiers, "Action.ImportQualifiers", nil, nil, "File menu", "always"),
        d(.exportQualifiers, "Action.ExportQualifiers", nil, nil, "File menu", "always"),
        d(.exit, "Action.Exit", nil, KeyShortcut("f4", [.option]), "File menu (last)", "always"),
        d(.createElementList, "Action.CreateElementList", t + "add.png", KeyShortcut("+", [.command]),
          "Projections view toolbar + popup", "canCreateAttribute()"),
        d(.deleteElementList, "Action.DeleteElementList", t + "delete.png", KeyShortcut("delete"),
          "Projections view", "rows selected; canDeleteAttribute and both catalogs updatable"),
        d(.openElementList, "Action.OpenElementList", g + "open-element-list.png", KeyShortcut("l", [.command, .shift]),
          "Projections view", "rows selected"),
        d(.openElementListInTable, "Action.OpenElementListInTable", g + "open.png", KeyShortcut("o", [.command, .shift]),
          "Projections view (also double-click)", "rows selected"),
        d(.elementListProperties, "Action.EListProperties", g + "preferencies.png", nil, "Projections view", "rows selected"),
        d(.elementListRevert, "Action.ElementList.Revert", g + "revert.png", nil, toggle: true,
          "projection views (two trees, matrix) toolbar", "always"),
        d(.activateBranch, "Action.ActivateBranch", g + "branch-actual.png", nil,
          "Versions of data toolbar", "a branch is selected and it is not the active one"),
        d(.addBranchChild, "Action.AddBranchChild", g + "branch-down.png", nil,
          "Versions of data toolbar", "the selected branch has no children"),
        d(.editBranchComment, "Action.EditBranchComment", t + "edit-comment-branch.png", nil,
          "Versions of data toolbar", "a non-root branch is selected"),
    ]

    private static let index: [QualifierAction: QualifierActionDescriptor] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.action, $0) })

    public static func descriptor(_ action: QualifierAction) -> QualifierActionDescriptor { index[action]! }

    // MARK: Java toolbar / popup orders (nil = separator)

    /// Catalog tab (TableTabView): toolbar = context menu. Eval/History plugin actions follow.
    public static let catalogTable: [QualifierAction?] = [
        .createElement, .setElementIcon, .sortByName, .selectUnconnected, .joinElements, .setElementQualifier,
        .elementsToQualifier, .deleteElement, nil, .expandAll, .collapseAll, nil, .tablePreferences,
        nil, .recalculate, .setFormula, nil, .showHistory,
    ]
    /// Plain element table (TableView): toolbar = context menu.
    public static let elementTable: [QualifierAction?] = [
        .createElement, .setElementIcon, .sortByName, .selectUnconnected, .joinElements, .setElementQualifier,
        .deleteElement, nil, .expandAll, .collapseAll, nil, .tablePreferences,
    ]
    /// Swift additions offered in the element table context menu / Edit menu.
    public static let elementTableEdit: [QualifierAction?] = [
        .createChildElement, .insertElement, nil, .moveUp, .moveDown, .moveLeft, .moveRight, nil,
        .cut, .copy, .paste, nil, .rename, .find, .findNext,
    ]
    /// "Catalogs" tree (QualifierView).
    public static let catalogTree: [QualifierAction?] = [
        .createElement, .openQualifier, .sortByName, .selectUnconnected, .convertQualifierToElements, .deleteElement,
        nil, .expandAll, .collapseAll, nil, .setElementIcon, .qualifierPreferences,
    ]
    /// Select-items dialog (SelectableTableView; read-only variant = first two only).
    public static let selectDialog: [QualifierAction?] = [.checkAll, .uncheckAll, nil] + elementTable
    /// Catalog preferences, Attributes tab.
    public static let qualifierPreferencesAttributes: [QualifierAction?] = [
        .createAttribute, .sortAttributesByName, .deleteAttribute, nil, .attributePreferences,
    ]
    /// Projections list (ElistView).
    public static let elementLists: [QualifierAction?] = [
        .createElementList, .deleteElementList, nil, .openElementList, .openElementListInTable, nil, .elementListProperties,
    ]
    /// Versions of data (BranchView).
    public static let branches: [QualifierAction?] = [.activateBranch, .addBranchChild, .editBranchComment]
    /// File menu (StandardFilePlugin).
    public static let fileMenu: [QualifierAction?] = [
        .importQualifiers, .exportQualifiers, nil, .pageSetup, .printPreview, .print, nil, .exit,
    ]
    /// Tools menu (QualifierPlugin).
    public static let toolsMenu: [QualifierAction?] = [.qualifiersQualifierAttributes]
}
