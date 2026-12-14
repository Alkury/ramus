// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.core.{PreferenciesPlugin,
// PreferenciesDialog}, local-client FilePlugin.getApplicationPreferences, idef0-common
// IDEF0ViewPlugin.getApplicationPreferences (ViewIDEF0PropertiosPanel) and the Options keys used
// across gui-framework-common/-core and gui-qualifier.

import Foundation
import Observation

/// Every application-level option key Ramus stored in `options.conf` (Java `Options`).
public enum AppOptionKeys {
    // File page (Main.Preferences)
    /// Inverted "SaveProgramInTheMemory" check box (default true = exit when no file is open).
    public static let exitIfNoFile = "EXIT_IF_NO_FILE"
    /// Inverted "ShowStartupLauncher" check box (default false).
    public static let doNotAskAgainFirstLoad = "DO_NOT_ASK_AGAIN_FIRST_LOAD"
    /// UI language: "en", "uk", "ru".
    public static let language = "LANG"
    /// Hidden in the corporate build.
    public static let checkForUpdates = "CHECK_FOR_UPDATES"
    public static let lastUpdateCheck = "LAST_UPDATE_CHECK"
    // Files
    public static let lastFile = "LAST_FILE"
    public static let lastFileFirst = "LAST_FILE_FIRST"
    public static let lastFileCount = "LastFileCount"
    public static let lastFilePrefix = "LastFile_"
    /// Startup launcher radio: 0 open file, 1 create new (default).
    public static let firstLoadType = "FIRST_LOAD_TYPE"
    public static let filePluginLastFile = "FILE_PLUGIN_LAST_FILE"
    // Window
    public static let currentWorkspace = "CurrentWorkspace"
    public static let extendedState = "EXTENDED_STATE"
    /// "simple" (default) or "classic" docking.
    public static let windowsControl = "WindowsControl"
    public static let lookAndFeel = "LookAndFeel"
    public static let textAreaFont = "TEXT_AREA_DEF_FONT"
    public static let textAreaFontSize = "TEXT_AREA_DEF_FONT_SIZE"
    // Print preview
    /// 0 grid (default), 1 column.
    public static let previewLayout = "PREVIW_LAYOUT"
    public static let previewZoom = "PREV_ZOOM"
    // Editors
    /// External HTML editor executable (HTMLEditor.Options).
    public static let htmlEditor = "HTML_EDITOR"
    /// IDEF0 toolbar zoom combo index / custom zoom.
    public static let idef0Zoom = "IDEF0D_ZOOM"
    public static let idef0ZoomDouble = "IDEF0D_ZOOM_DOUBLE"
}

/// A typed preference value.
public enum PreferenceValue: Equatable, Sendable {
    case bool(Bool)
    case string(String)
    case integer(Int)
    case color(RGBAColor)
    case font(FontSpec)
}

/// One control of a preferences page.
public struct PreferenceItem: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// Check box; `inverted` = stored value is the negation (Java did that for two options).
        case toggle(inverted: Bool)
        /// Combo of (stored value, title key).
        case choice([PreferenceChoice])
        case color
        case font
        case integer(ClosedRange<Int>)
        /// Empty row (layout gap).
        case spacer
    }

    /// Storage key in `options.conf` / UserDefaults.
    public var key: String
    /// Label localisation key.
    public var titleKey: String
    public var tooltipKey: String?
    public var kind: Kind
    /// Default *control* value (for inverted toggles: the check box state).
    public var defaultValue: PreferenceValue
    public var isHidden: Bool = false
    public var id: String { key + "|" + titleKey }
}

public struct PreferenceChoice: Equatable, Sendable, Hashable {
    public var value: String
    public var titleKey: String
    public init(value: String, titleKey: String) {
        self.value = value
        self.titleKey = titleKey
    }
}

/// A tab of the application preferences dialog.
public struct PreferencePage: Equatable, Sendable, Identifiable {
    public var titleKey: String
    /// Which Java string table holds the titles ("global" for GlobalResourcesManager, "idef0" for
    /// `resources/clasificators` — not part of WorkspaceStrings).
    public var stringTable: String
    public var items: [PreferenceItem]
    public var id: String { titleKey }
}

/// Declarative definition of the "ApplicationPreferences" dialog (Tools menu). Java tabs: the
/// File plugin page then the IDEF0 view page (800x510 minimum, OK/Cancel).
public enum ApplicationPreferencePages {
    /// `Main.Preferences` (local-client FilePlugin).
    public static let main = PreferencePage(titleKey: "Main.Preferences", stringTable: "global", items: [
        PreferenceItem(key: AppOptionKeys.exitIfNoFile, titleKey: "SaveProgramInTheMemory", tooltipKey: "SaveProgramInTheMemory.Describe",
                       kind: .toggle(inverted: true), defaultValue: .bool(false)),
        PreferenceItem(key: AppOptionKeys.doNotAskAgainFirstLoad, titleKey: "ShowStartupLauncher", tooltipKey: nil,
                       kind: .toggle(inverted: true), defaultValue: .bool(true)),
        PreferenceItem(key: AppOptionKeys.language, titleKey: "GUI.Language", tooltipKey: nil,
                       kind: .choice([PreferenceChoice(value: "en", titleKey: "en_GB"), PreferenceChoice(value: "uk", titleKey: "uk_UA"),
                                      PreferenceChoice(value: "ru", titleKey: "ru")]),
                       defaultValue: .string(WorkspaceLanguage.system.javaLangOption)),
        PreferenceItem(key: AppOptionKeys.checkForUpdates, titleKey: "Action.CheckForUpdates", tooltipKey: nil,
                       kind: .toggle(inverted: false), defaultValue: .bool(true), isHidden: true),
    ])

    private static func color(_ key: String, _ c: RGBAColor) -> PreferenceItem {
        PreferenceItem(key: key, titleKey: key, tooltipKey: nil, kind: .color, defaultValue: .color(c))
    }

    private static func font(_ key: String, _ f: FontSpec) -> PreferenceItem {
        PreferenceItem(key: key, titleKey: key, tooltipKey: nil, kind: .font, defaultValue: .font(f))
    }

    /// `view_idf0_properties` (IDEF0ViewPlugin / ViewIDEF0PropertiosPanel). Labels are keys of
    /// the IDEF0 string table. Java persisted them in `idef0-options.conf` through com.dsoft.utils.Options
    /// (same key encoding as `Options`).
    public static let idef0View = PreferencePage(titleKey: "view_idf0_properties", stringTable: "idef0", items: [
        color("DEFAULT_BACKGROUND", RGBAColor(red: 249, green: 249, blue: 249)),
        color("DEFAULD_FUNCTIONAL_BLOCK_COLOR", .white),
        color("DEFAULD_FUNCTIONAL_BLOCK_TEXT_COLOR", .black),
        color("DEFAULT_DATA_STORE_COLOR", .white),
        color("DEFAULT_DATA_STORE_TEXT_COLOR", .black),
        color("DEFAULT_EXTERNAL_COLOR", .white),
        color("DEFAULT_EXTERNAL_TEXT_COLOR", .black),
        color("DEFAULT_ARROW_COLOR", .black),
        color("DEFAULT_TEXT_COLOR", .black),
        color("DEFAULT_DFDS_ROLE_COLOR", .white),
        color("DEFAULT_DFDS_ROLE_TEXT_COLOR", .black),
        PreferenceItem(key: "spacer1", titleKey: "", tooltipKey: nil, kind: .spacer, defaultValue: .bool(false)),
        font("DEFAULT_ARROW_FONT", FontSpec(name: "Dialog", style: 0, size: 10)),
        font("DEFAULT_FUNCTIONAL_BLOCK_FONT", FontSpec(name: "Dialog", style: 0, size: 12)),
        font("DEFAULT_TEXT_FONT", FontSpec(name: "Arial", style: 0, size: 10)),
        font("DEFAULT_DATA_STORE_FONT", FontSpec(name: "Dialog", style: 1, size: 8)),
        font("DEFAULT_EXTERNAL_REFERENCE_FONT", FontSpec(name: "Dialog", style: 1, size: 8)),
        font("DEFAULT_DFDS_ROLE_FONT", FontSpec(name: "Dialog", style: 1, size: 8)),
        PreferenceItem(key: "SECOND_PART_MINUS", titleKey: "DFDS Details font minus", tooltipKey: nil, kind: .integer(1...20), defaultValue: .integer(2)),
        PreferenceItem(key: "spacer2", titleKey: "", tooltipKey: nil, kind: .spacer, defaultValue: .bool(false)),
        PreferenceItem(key: "ON_DOUBLE_CLICK", titleKey: "ON_DOUBLE_CLICK", tooltipKey: nil,
                       kind: .choice([PreferenceChoice(value: "EDIT", titleKey: "EDIT"), PreferenceChoice(value: "RENAME", titleKey: "RENAME")]),
                       defaultValue: .string("EDIT")),
        PreferenceItem(key: "DISABLE_RENDERING_HINTS", titleKey: "EnableRenderingHints", tooltipKey: nil, kind: .toggle(inverted: true),
                       defaultValue: .bool(true)),
        PreferenceItem(key: "DISABLE_BACKGROUND_CACHE", titleKey: "DisableBackgroundCache", tooltipKey: nil, kind: .toggle(inverted: false),
                       defaultValue: .bool(true)),
    ])

    public static let all: [PreferencePage] = [main, idef0View]
}

/// Model of the "ApplicationPreferences" dialog: edits a copy of the values, `save()` writes them.
@Observable
public final class ApplicationPreferencesModel {
    public let store: AppPreferenceStore
    public let pages: [PreferencePage]
    public let language: WorkspaceLanguage
    /// Current control values by item id.
    public private(set) var values: [String: PreferenceValue] = [:]

    public init(store: AppPreferenceStore, pages: [PreferencePage] = ApplicationPreferencePages.all,
                language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.store = store
        self.pages = pages
        self.language = language
        load()
    }

    public var title: String { WorkspaceStrings.string("ApplicationPreferences", language: language) }

    public func load() {
        var v: [String: PreferenceValue] = [:]
        for page in pages { for item in page.items { v[item.id] = ApplicationPreferencesModel.read(item, from: store) } }
        values = v
    }

    /// Control value of an item as stored (applying the inversion and defaults; does not write).
    public static func read(_ item: PreferenceItem, from store: AppPreferenceStore) -> PreferenceValue {
        switch item.kind {
        case .toggle(let inverted):
            guard case .bool(let def) = item.defaultValue else { return item.defaultValue }
            let storedDefault = inverted ? !def : def
            let stored = store.integer(item.key).map { $0 != 0 } ?? storedDefault
            return .bool(inverted ? !stored : stored)
        case .choice:
            if case .string(let def) = item.defaultValue { return .string(store.string(forKey: item.key) ?? def) }
            return item.defaultValue
        case .integer:
            if case .integer(let def) = item.defaultValue { return .integer(store.integer(item.key) ?? def) }
            return item.defaultValue
        case .color:
            if case .color(let def) = item.defaultValue, store.string(forKey: item.key + ".RED") != nil {
                return .color(store.color(item.key, default: def))
            }
            return item.defaultValue
        case .font:
            if case .font(let def) = item.defaultValue, store.string(forKey: item.key + ".font.name") != nil {
                return .font(store.font(item.key, default: def))
            }
            return item.defaultValue
        case .spacer:
            return item.defaultValue
        }
    }

    public func value(_ item: PreferenceItem) -> PreferenceValue { values[item.id] ?? item.defaultValue }

    public func setValue(_ value: PreferenceValue, for item: PreferenceItem) { values[item.id] = value }

    /// OK: writes every item (Java `Preferences.save`).
    public func save() {
        for page in pages {
            for item in page.items {
                let v = value(item)
                switch (item.kind, v) {
                case (.toggle(let inverted), .bool(let b)): store.setBool(inverted ? !b : b, forKey: item.key)
                case (.choice, .string(let s)): store.set(s, forKey: item.key)
                case (.integer(let r), .integer(let i)): store.setInteger(min(max(i, r.lowerBound), r.upperBound), forKey: item.key)
                case (.color, .color(let c)): store.setColor(c, forKey: item.key)
                case (.font, .font(let f)): store.setFont(f, forKey: item.key)
                default: break
                }
            }
        }
    }

    /// The UI language chosen on the File page.
    public var uiLanguage: WorkspaceLanguage {
        if let item = pages.flatMap(\.items).first(where: { $0.key == AppOptionKeys.language }), case .string(let s) = value(item) {
            return WorkspaceLanguage(rawValue: s) ?? .en
        }
        return .en
    }
}
