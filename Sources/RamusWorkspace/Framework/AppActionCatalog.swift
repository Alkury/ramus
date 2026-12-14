// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.{ActionDescriptor, ActionLevel,
// ViewPlugin, UndoRedoPlugin}, com.ramussoft.gui.core.{PlugableFrame, GUIPluginFactory,
// AboutPlugin, LookAndFeelPlugin, ShowWorkspacePlugin, ShowViewPlugin, PreferenciesPlugin}, and
// the action descriptors / views of local-client FilePlugin, gui-qualifier StandardFilePlugin,
// QualifierPlugin, ElistPlugin, AttributePullView, idef0-common IDEF0ViewPlugin (MainFrame
// actions), report-common ReportViewPlugin, chart-gui ChartGUIPlugin, script-framework ScriptPlugin.

import Foundation
import Observation
import RamusCore

/// Java `ActionLevel`: GLOBAL actions are always available; VIEW actions are enabled only while
/// the active view lists the command in `getGlobalActions()` (e.g. print actions).
public enum AppActionLevel: String, Sendable { case global, view }

/// Which Java string table holds an action's title (`command` is the key; long description
/// `<command>.Long`).
public enum AppStringTable: String, Sendable {
    /// GlobalResourcesManager — available through `WorkspaceStrings`.
    case global
    /// idef0-common `resources/clasificators*.properties` (IDEF0 ResourceLoader).
    case idef0
    /// report-common `com/ramussoft/report/reportgui*.properties`.
    case report
    /// chart-gui `com/ramussoft/chart/labels*.properties`.
    case chart
    /// script-framework `com/ramussoft/script/shell*.properties`.
    case script
    /// Title is computed at runtime (workspace / view / look-and-feel names).
    case dynamic
}

/// A command the main window offers.
public struct AppAction: Equatable, Sendable, Identifiable {
    /// Java ACTION_COMMAND_KEY (localisation key).
    public var command: String
    public var stringTable: AppStringTable
    /// Accelerator: "Cmd+S", "Cmd+Shift+N", "Ctrl+N" (literal Control, Java `CTRL_MASK`), "Alt+F4",
    /// "Delete", "F1", "Z" (no modifier), "Cmd+NumPad+".
    public var shortcut: String?
    /// Legacy icon resource path (map to SF Symbols / asset names).
    public var icon: String?
    public var level: AppActionLevel
    /// Radio group (`ActionDescriptor.buttonGroup` / `GUIFramework.BUTTON_GROUP`).
    public var buttonGroup: String?
    /// Check/radio menu item (`ActionDescriptor.selective`).
    public var isSelectable: Bool
    /// Plain-language enablement rule (what the view-model must check).
    public var enabledWhen: String
    /// Java plugin that contributed it.
    public var plugin: String
    /// False for Java-only items without a macOS equivalent (Look&Feel, windows control style).
    public var isRecommendedOnMac: Bool
    public var id: String { command }

    public init(_ command: String, table: AppStringTable = .global, shortcut: String? = nil, icon: String? = nil,
                level: AppActionLevel = .global, buttonGroup: String? = nil, selectable: Bool = false,
                enabledWhen: String = "always", plugin: String, recommendedOnMac: Bool = true) {
        self.command = command
        self.stringTable = table
        self.shortcut = shortcut
        self.icon = icon
        self.level = level
        self.buttonGroup = buttonGroup
        self.isSelectable = selectable
        self.enabledWhen = enabledWhen
        self.plugin = plugin
        self.isRecommendedOnMac = recommendedOnMac
    }

    /// Localised title (only for `.global` actions; other tables return the key).
    public func title(language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) -> String {
        stringTable == .global ? WorkspaceStrings.string(command, language: language) : command
    }
}

/// An entry of a menu.
public indirect enum AppMenuItem: Equatable, Sendable {
    case action(String)
    case separator
    case submenu(AppMenu)
    /// Generated at runtime: one radio item per workspace / check item per view / recent file.
    case dynamic(String)
}

/// A menu of the menu bar (Java menu path "View/ShowWorkspace" = submenu).
public struct AppMenu: Equatable, Sendable, Identifiable {
    /// Java menu name ("File"); title key is `Menu.<name>`.
    public var name: String
    public var titleKey: String { "Menu." + name }
    public var stringTable: AppStringTable
    public var items: [AppMenuItem]
    public var id: String { name }
    public init(_ name: String, table: AppStringTable = .global, _ items: [AppMenuItem]) {
        self.name = name
        self.stringTable = table
        self.items = items
    }
}

/// A toolbar (`ActionDescriptor.toolBar`, title key `ToolBar.<name>`).
public struct AppToolbar: Equatable, Sendable, Identifiable {
    public var name: String
    public var titleKey: String { "ToolBar." + name }
    public var items: [AppMenuItem]
    public var id: String { name }
}

/// Default docking position of a view (`View.getDefaultPosition()`; Java default WEST).
public enum AppViewPosition: String, Sendable { case west, east, south, north, center }

/// A view (Java `UniqueView` = dockable panel, `TabbedView` = the central tab area).
public struct AppViewDescriptor: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case unique, tabbed }
    /// `getId()`; also the title key (`ShowViewPlugin` used `plugin.getString(view.getId())`).
    public var id: String
    public var kind: Kind
    public var workspace: String
    public var position: AppViewPosition
    public var stringTable: AppStringTable
    /// View-local actions (toolbar + context menu), nil entries are separators.
    public var actions: [AppAction?]
    /// Who builds the model in Swift (e.g. "RamusWorkspace.AttributeListModel").
    public var swiftModel: String?
}

/// A workspace (perspective): toggle in the top-right workspace toolbar and View > Workspace.
public struct AppWorkspace: Equatable, Sendable, Identifiable {
    public var id: String
    public var stringTable: AppStringTable
    /// `/com/ramussoft/gui/<workspace>.png` when present.
    public var icon: String?
    /// Cmd+Shift+1... in order.
    public var shortcut: String
}

/// The declarative inventory of the main window (`AppActionCatalog.standard`). Menu order:
/// File, Edit, View first, then plugin menus (Diagram = "IDEF0"), then Tools, Help (Java
/// `PlugableFrame.createJMenu`). Java had no "Windows" menu: workspaces and view toggles live in
/// View (map them to the native Window menu if preferred).
public struct AppActionCatalog: Sendable {
    public var actions: [AppAction]
    public var menus: [AppMenu]
    public var toolbars: [AppToolbar]
    public var workspaces: [AppWorkspace]
    public var views: [AppViewDescriptor]

    public func action(_ command: String) -> AppAction? { actions.first { $0.command == command } }
    public func views(in workspace: String) -> [AppViewDescriptor] { views.filter { $0.workspace == workspace } }

    // MARK: Standard inventory

    public static let standard: AppActionCatalog = {
        let g = AppStringTable.global, i = AppStringTable.idef0
        var a: [AppAction] = []
        func add(_ x: AppAction) -> AppMenuItem { a.append(x); return .action(x.command) }

        let file: [AppMenuItem] = [
            add(AppAction("NewProject", table: g, shortcut: "Ctrl+N", icon: "/com/ramussoft/gui/new.png", plugin: "local.FilePlugin")),
            .separator,
            add(AppAction("FileOpen", table: g, shortcut: "Cmd+O", icon: "/com/ramussoft/gui/file-open.png", plugin: "local.FilePlugin")),
            .dynamic("RecentFiles"),
            .separator,
            add(AppAction("FileSave", table: g, shortcut: "Cmd+S", icon: "/com/ramussoft/gui/file-save.png", plugin: "local.FilePlugin")),
            add(AppAction("FileSaveAs", table: g, shortcut: "Ctrl+Shift+S", plugin: "local.FilePlugin")),
            .separator,
            add(AppAction("OpenInNewWindows", table: g, shortcut: "Cmd+Shift+N", plugin: "local.FilePlugin")),
            .separator,
            add(AppAction("Action.ImportQualifiers", table: g, plugin: "StandardFilePlugin")),
            add(AppAction("Action.ExportQualifiers", table: g, plugin: "StandardFilePlugin")),
            .separator,
            add(AppAction("Action.PageSetup", table: g, icon: "/com/ramussoft/gui/page-setup.png", level: .view,
                          enabledWhen: "active view prints (getGlobalActions contains it)", plugin: "StandardFilePlugin")),
            add(AppAction("Action.PrintPreview", table: g, icon: "/com/ramussoft/gui/print-preview.png", level: .view,
                          enabledWhen: "active view prints", plugin: "StandardFilePlugin")),
            add(AppAction("Action.Print", table: g, shortcut: "Cmd+P", icon: "/com/ramussoft/gui/print.png", level: .view,
                          enabledWhen: "active view prints", plugin: "StandardFilePlugin")),
            .separator,
            add(AppAction("Action.Exit", table: g, shortcut: "Alt+F4", plugin: "StandardFilePlugin")),
        ]
        let edit: [AppMenuItem] = [
            add(AppAction("Undo", table: g, shortcut: "Cmd+Z", icon: "/com/ramussoft/gui/undo.png", enabledWhen: "journal.canUndo()",
                          plugin: "UndoRedoPlugin")),
            add(AppAction("Redo", table: g, shortcut: "Cmd+Y", icon: "/com/ramussoft/gui/redo.png", enabledWhen: "journal.canRedo()",
                          plugin: "UndoRedoPlugin")),
            .separator,
            add(AppAction("cut", table: i, shortcut: "Cmd+X", icon: "/images/cut.png", enabledWhen: "diagram: function or mouse selection",
                          plugin: "IDEF0ViewPlugin")),
            add(AppAction("copy", table: i, shortcut: "Cmd+C", icon: "/images/copy.png", enabledWhen: "diagram: function or mouse selection",
                          plugin: "IDEF0ViewPlugin")),
            add(AppAction("paste", table: i, shortcut: "Cmd+V", icon: "/images/paste.png", enabledWhen: "diagram: nothing selected",
                          plugin: "IDEF0ViewPlugin")),
        ]
        a.append(AppAction("WindowsControl.simple", table: g, buttonGroup: "ActiveWindowsControl", selectable: true,
                           enabledWhen: "always (restart needed: LookAndFeelWillApplyAfterProgramReboot)", plugin: "ShowWorkspacePlugin",
                           recommendedOnMac: false))
        a.append(AppAction("WindowsControl.classic", table: g, buttonGroup: "ActiveWindowsControl", selectable: true,
                           plugin: "ShowWorkspacePlugin", recommendedOnMac: false))
        let view: [AppMenuItem] = [
            .submenu(AppMenu("ShowWorkspace", [.dynamic("Workspaces")])),
            .submenu(AppMenu("WindowsControl", [.action("WindowsControl.simple"), .action("WindowsControl.classic")])),
            .submenu(AppMenu("LookAndFeel", [.dynamic("LookAndFeels")])),
            .separator,
            .dynamic("UniqueViews"),
        ]
        let editable = "IDEF0 diagram active and not read-only"
        let diagram: [AppMenuItem] = [
            add(AppAction("cursor_tool", table: i, shortcut: "Z", icon: "/images/cursor.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("function_block_tool", table: i, shortcut: "X", icon: "/images/block.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("arrow_tool", table: i, shortcut: "C", icon: "/images/arrow.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("squiggle_tool", table: i, shortcut: "V", icon: "/images/tilda.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("text_tool", table: i, shortcut: "B", icon: "/images/text.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("external_reference_tool", table: i, icon: "/images/external-reference.gif", buttonGroup: "idef0State",
                          selectable: true, enabledWhen: editable + ", DFD diagram", plugin: "IDEF0ViewPlugin")),
            add(AppAction("dfds_role_tool", table: i, icon: "/images/role.png", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable + ", DFDS diagram", plugin: "IDEF0ViewPlugin")),
            add(AppAction("data_store_tool", table: i, icon: "/images/data-store.gif", buttonGroup: "idef0State", selectable: true,
                          enabledWhen: editable + ", DFD diagram", plugin: "IDEF0ViewPlugin")),
            add(AppAction("idef0Net", table: i, shortcut: "N", icon: "/images/net.png", selectable: true,
                          enabledWhen: "IDEF0 diagram active", plugin: "IDEF0ViewPlugin")),
            add(AppAction("go_to_parent_diagram", table: i, icon: "/images/up.gif", enabledWhen: "IDEF0 diagram active", plugin: "IDEF0ViewPlugin")),
            add(AppAction("go_to_child_diagram", table: i, icon: "/images/down.gif", enabledWhen: "IDEF0 diagram active", plugin: "IDEF0ViewPlugin")),
            .separator,
            add(AppAction("center_all_added_sectors", table: i, shortcut: "Alt+C",
                          enabledWhen: editable + ", active function has children", plugin: "IDEF0ViewPlugin")),
            .separator,
            add(AppAction("loadModelsFromFile", table: i, plugin: "IDEF0ViewPlugin")),
            .separator,
            add(AppAction("ModelProperties", table: i, enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("DiagramProperties", table: i, enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            .separator,
            add(AppAction("ExportToImages", table: i, enabledWhen: "IDEF0 diagram active", plugin: "IDEF0ViewPlugin")),
            add(AppAction("ExportToIDL", table: i, plugin: "IDEF0ViewPlugin")),
            add(AppAction("ImportFromIDL", table: i, plugin: "IDEF0ViewPlugin")),
        ]
        let tools: [AppMenuItem] = [
            add(AppAction("open_web_server", table: i, plugin: "IDEF0ViewPlugin")),
            add(AppAction("streams", table: i, plugin: "IDEF0ViewPlugin")),
            .separator,
            add(AppAction("add_diagram_template", table: i, enabledWhen: editable, plugin: "IDEF0ViewPlugin")),
            add(AppAction("User.Templates", table: i, plugin: "IDEF0ViewPlugin")),
            add(AppAction("Action.QualifiersQualifierAttributes", table: g, plugin: "QualifierPlugin")),
            add(AppAction("JavaScriptConsole", table: .script, plugin: "ScriptPlugin")),
            .separator,
            add(AppAction("ProjectPreferences", table: g, plugin: "PreferenciesPlugin")),
            .separator,
            add(AppAction("ApplicationPreferences", table: g, plugin: "PreferenciesPlugin")),
        ]
        let help: [AppMenuItem] = [
            add(AppAction("Help.Content", table: g, shortcut: "F1", plugin: "AboutPlugin")),
            .separator,
            add(AppAction("About", table: g, plugin: "AboutPlugin")),
        ]
        let menus = [AppMenu("File", file), AppMenu("Edit", edit), AppMenu("View", view),
                     AppMenu("IDEF0", table: i, diagram), AppMenu("Tools", tools), AppMenu("Help", help)]
        let toolbars = [
            AppToolbar(name: "File", items: [.action("NewProject"), .action("FileOpen"), .action("FileSave")]),
            AppToolbar(name: "Edit", items: [.action("Undo"), .action("Redo")]),
            AppToolbar(name: "Print", items: [.action("Action.PageSetup"), .action("Action.PrintPreview"), .action("Action.Print")]),
            AppToolbar(name: "IDEF0", items: [.action("cursor_tool"), .action("function_block_tool"), .action("arrow_tool"),
                                              .action("squiggle_tool"), .action("text_tool"), .action("dfds_role_tool"),
                                              .action("external_reference_tool"), .action("data_store_tool"), .action("idef0Net"),
                                              .action("go_to_parent_diagram"), .action("go_to_child_diagram"), .separator,
                                              .dynamic("IDEF0Zoom")]),
        ]
        let wsIds: [(String, AppStringTable)] = [("Workspace.Qualifiers", g), ("Workspace.ElementList", g), ("Workspace.IDEF0", g),
                                                ("ModelNavigator", i), ("workspace.reportEditor", .report), ("Workspace.charts", .chart)]
        let workspaces = wsIds.enumerated().map { n, w in
            AppWorkspace(id: w.0, stringTable: w.1, icon: "/com/ramussoft/gui/\(w.0).png", shortcut: "Cmd+Shift+\(n + 1)")
        }
        return AppActionCatalog(actions: a, menus: menus, toolbars: toolbars, workspaces: workspaces, views: standardViews)
    }()

    private static let tableActions: [AppAction?] = [
        AppAction("CreateElement", shortcut: "Cmd+NumPad+", icon: "/com/ramussoft/gui/table/add.png", enabledWhen: "canCreateElement", plugin: "TableView"),
        AppAction("SetElementIcon", shortcut: "Cmd+I", icon: "/com/ramussoft/gui/set-icon.png", enabledWhen: "selection", plugin: "TableView"),
        AppAction("Action.SortByName", icon: "/com/ramussoft/gui/table/sort-incr.png", enabledWhen: "canUpdateQualifier", plugin: "TableView"),
        AppAction("DeleteElement", icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "selection", plugin: "TableView"),
    ]

    /// Views of the standard plugins (Swift model noted where it exists in RamusWorkspace).
    public static let standardViews: [AppViewDescriptor] = [
        AppViewDescriptor(id: "QualifierView", kind: .unique, workspace: "Workspace.Qualifiers", position: .west, stringTable: .global,
                          actions: [], swiftModel: "RamusWorkspace/Qualifiers"),
        AppViewDescriptor(id: "AttributePullView", kind: .unique, workspace: "Workspace.Qualifiers", position: .west, stringTable: .global,
                          actions: [
                            AppAction("CreateAttribute", shortcut: "Cmd+NumPad+", icon: "/com/ramussoft/gui/table/add.png",
                                      enabledWhen: "canCreateAttribute", plugin: "AttributePullView"),
                            AppAction("Action.SortByName", icon: "/com/ramussoft/gui/table/sort-incr.png", plugin: "AttributePullView"),
                            AppAction("DeleteAttribute", shortcut: "Delete", icon: "/com/ramussoft/gui/table/delete.png",
                                      enabledWhen: "selection without children, canDeleteAttribute", plugin: "AttributePullView"),
                            nil,
                            AppAction("AttributePreferencies", icon: "/com/ramussoft/gui/preferencies.png",
                                      enabledWhen: "selection, canUpdateAttribute", plugin: "AttributePullView"),
                          ], swiftModel: "AttributeListModel"),
        AppViewDescriptor(id: "AttributeEditorView", kind: .unique, workspace: "Workspace.Qualifiers", position: .east, stringTable: .global,
                          actions: [], swiftModel: "AttributeEditorViewModel"),
        AppViewDescriptor(id: "ElementAttributesEditor", kind: .unique, workspace: "Workspace.Qualifiers", position: .east, stringTable: .global,
                          actions: [], swiftModel: "ElementInspectorModel"),
        AppViewDescriptor(id: "BranchView", kind: .unique, workspace: "Workspace.Qualifiers", position: .west, stringTable: .global,
                          actions: [], swiftModel: "RamusWorkspace/Qualifiers"),
        AppViewDescriptor(id: "JavaScripts", kind: .unique, workspace: "Workspace.Qualifiers", position: .east, stringTable: .script,
                          actions: [AppAction("Action.AddModule", table: .script, icon: "/com/ramussoft/gui/table/add.png", enabledWhen: "canCreateScript", plugin: "ScriptPlugin"),
                                    AppAction("Action.OpenModule", table: .script, icon: "/com/ramussoft/gui/open.png", enabledWhen: "script selected", plugin: "ScriptPlugin"),
                                    AppAction("Action.RemoveModule", table: .script, icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "selected, canUpdateStream", plugin: "ScriptPlugin")],
                          swiftModel: nil),
        AppViewDescriptor(id: "MainTabbedView", kind: .tabbed, workspace: "Workspace.Qualifiers", position: .center, stringTable: .global,
                          actions: [], swiftModel: nil),
        AppViewDescriptor(id: "ElementListView", kind: .unique, workspace: "Workspace.ElementList", position: .west, stringTable: .global,
                          actions: [AppAction("Action.CreateElementList", shortcut: "Cmd+Plus", icon: "/com/ramussoft/gui/table/add.png", enabledWhen: "canCreateAttribute", plugin: "ElistPlugin"),
                                    AppAction("Action.DeleteElementList", shortcut: "Delete", icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "canDeleteAttributes", plugin: "ElistPlugin"),
                                    nil,
                                    AppAction("Action.OpenElementList", shortcut: "Cmd+Shift+L", icon: "/com/ramussoft/gui/open-element-list.png", enabledWhen: "row selected", plugin: "ElistPlugin"),
                                    AppAction("Action.OpenElementListInTable", shortcut: "Cmd+Shift+O", icon: "/com/ramussoft/gui/open.png", enabledWhen: "row selected", plugin: "ElistPlugin"),
                                    nil,
                                    AppAction("Action.EListProperties", icon: "/com/ramussoft/gui/preferencies.png", enabledWhen: "row selected", plugin: "ElistPlugin")],
                          swiftModel: "RamusWorkspace/Qualifiers"),
        AppViewDescriptor(id: "ModelsView", kind: .unique, workspace: "Workspace.IDEF0", position: .west, stringTable: .global,
                          actions: [AppAction("CreateFunction", shortcut: "Ctrl+NumPad+", icon: "/images/create-diagram.png", enabledWhen: "canCreateQualifier", plugin: "IDEF0ViewPlugin"),
                                    AppAction("OpenFunction", shortcut: "Cmd+Shift+O", icon: "/com/ramussoft/gui/open.png", enabledWhen: "selection", plugin: "IDEF0ViewPlugin"),
                                    AppAction("ModelProperties", table: .idef0, shortcut: "Cmd+Shift+P", icon: "/com/ramussoft/gui/preferencies.png", enabledWhen: "model selected, canUpdateQualifier", plugin: "IDEF0ViewPlugin"),
                                    AppAction("DeleteModel", table: .idef0, shortcut: "Delete", icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "model selected", plugin: "IDEF0ViewPlugin"),
                                    nil,
                                    AppAction("ExpandAll", shortcut: "Cmd+Shift+E", icon: "/com/ramussoft/gui/table/expand.png", plugin: "IDEF0ViewPlugin"),
                                    AppAction("CollapseAll", shortcut: "Cmd+Shift+C", icon: "/com/ramussoft/gui/table/collapse.png", plugin: "IDEF0ViewPlugin")],
                          swiftModel: nil),
        AppViewDescriptor(id: "RolesView", kind: .unique, workspace: "Workspace.IDEF0", position: .west, stringTable: .idef0,
                          actions: [AppAction("Owners.Clasificator", table: .idef0, icon: "/images/roles.png", plugin: "IDEF0ViewPlugin")] + tableActions,
                          swiftModel: nil),
        AppViewDescriptor(id: "ModelNavigator", kind: .unique, workspace: "ModelNavigator", position: .center, stringTable: .idef0,
                          actions: [AppAction("GoBack", table: .idef0, shortcut: "Alt+Left", icon: "/images/go_back.png", enabledWhen: "history can go back", plugin: "Navigator"),
                                    AppAction("GoForward", table: .idef0, shortcut: "Alt+Right", icon: "/images/go_forward.png", enabledWhen: "history can go forward", plugin: "Navigator"),
                                    AppAction("toStart", table: .idef0, shortcut: "Alt+Home", icon: "/images/go_home.png", plugin: "Navigator"),
                                    AppAction("refresh_current_page", table: .idef0, shortcut: "Cmd+R", icon: "/com/ramussoft/gui/refresh.png", plugin: "Navigator"),
                                    nil,
                                    AppAction("Action.ExportToHTML", icon: "/com/ramussoft/gui/print/html.png", enabledWhen: "server started", plugin: "Navigator")],
                          swiftModel: nil),
        AppViewDescriptor(id: "reports", kind: .unique, workspace: "workspace.reportEditor", position: .west, stringTable: .report,
                          actions: tableActions + [nil, AppAction("Action.OpenReport", table: .report, icon: "/com/ramussoft/gui/open.png", enabledWhen: "selection", plugin: "ReportViewPlugin"), nil,
                                                   AppAction("ExpandAll", shortcut: "Cmd+Shift+E", icon: "/com/ramussoft/gui/table/expand.png", plugin: "ReportViewPlugin"),
                                                   AppAction("CollapseAll", shortcut: "Cmd+Shift+C", icon: "/com/ramussoft/gui/table/collapse.png", plugin: "ReportViewPlugin")],
                          swiftModel: nil),
        AppViewDescriptor(id: "AttributesList", kind: .unique, workspace: "workspace.reportEditor", position: .south, stringTable: .report,
                          actions: [], swiftModel: nil),
        AppViewDescriptor(id: "View.chartSets", kind: .unique, workspace: "Workspace.charts", position: .west, stringTable: .chart,
                          actions: [AppAction("Action.CreateChartSet", table: .chart, icon: "/com/ramussoft/gui/table/add.png", plugin: "ChartGUIPlugin"),
                                    AppAction("Action.OpenChartSet", table: .chart, icon: "/com/ramussoft/gui/open.png", enabledWhen: "row selected", plugin: "ChartGUIPlugin"),
                                    AppAction("Action.DeleteChartSet", table: .chart, icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "row selected", plugin: "ChartGUIPlugin")],
                          swiftModel: nil),
        AppViewDescriptor(id: "View.charts", kind: .unique, workspace: "Workspace.charts", position: .west, stringTable: .chart,
                          actions: [AppAction("Action.CreateChart", table: .chart, icon: "/com/ramussoft/gui/table/add.png", plugin: "ChartGUIPlugin"),
                                    AppAction("Action.ChartPreferences", table: .chart, icon: "/com/ramussoft/gui/preferencies.png", enabledWhen: "row selected", plugin: "ChartGUIPlugin"),
                                    AppAction("Action.OpenChart", table: .chart, icon: "/com/ramussoft/gui/open.png", enabledWhen: "row selected", plugin: "ChartGUIPlugin"),
                                    AppAction("Action.DeleteChart", table: .chart, icon: "/com/ramussoft/gui/table/delete.png", enabledWhen: "row selected", plugin: "ChartGUIPlugin")],
                          swiftModel: nil),
    ]
}

/// Runtime enablement of the global actions that depend only on the framework (undo/redo, VIEW
/// level print actions). Java `UndoRedoPlugin.updateUndoRedo` + `PlugableFrame.setViewActions`.
@Observable
public final class AppCommandState {
    public let engine: Engine?
    public private(set) var canUndo = false
    public private(set) var canRedo = false
    /// Commands the active view supports (`View.getGlobalActions()`), e.g. the print actions.
    public var activeViewCommands: Set<String> = []
    @ObservationIgnored private var listeners: EngineListenerBag?

    public init(engine: Engine?) {
        self.engine = engine
        if let e = engine {
            let bag = EngineListenerBag(engine: e)
            bag.onJournal { [weak self] _ in self?.refresh() }
            listeners = bag
        }
        refresh()
    }

    public func refresh() {
        canUndo = engine?.journaled?.canUndo() ?? false
        canRedo = engine?.journaled?.canRedo() ?? false
    }

    /// Enablement of `action` from the framework's point of view (plugin specific rules apply on top).
    public func isEnabled(_ action: AppAction) -> Bool {
        switch action.command {
        case "Undo": return canUndo
        case "Redo": return canRedo
        default: return action.level == .global || activeViewCommands.contains(action.command)
        }
    }

    /// `Undo` (Cmd+Z): one user transaction back.
    public func undo() {
        guard let j = engine?.journaled, j.canUndo() else { return }
        j.undoUserTransaction()
        refresh()
    }

    /// `Redo` (Cmd+Y).
    public func redo() {
        guard let j = engine?.journaled, j.canRedo() else { return }
        j.redoUserTransaction()
        refresh()
    }

    public func close() { listeners?.removeAll() }
}
