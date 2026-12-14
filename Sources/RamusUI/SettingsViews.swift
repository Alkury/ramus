// Part of Ramus for macOS, GPL-3.0.
// Ramus ▸ Settings (application options, stored with Java's keys) and Project Settings (stored in the
// model: spell checking, attributes added to new catalogs, catalogs that own activities).

import AppKit
import RamusDesign
import RamusWorkspace
import SwiftUI

// MARK: - Application settings

public struct RamusSettingsView: View {
    @State private var model = ApplicationPreferencesModel(store: UserDefaultsPreferenceStore())
    @State private var languageChanged = false

    public init() {}

    func item(_ key: String) -> PreferenceItem? {
        ApplicationPreferencePages.all.flatMap(\.items).first { $0.key == key }
    }

    func title(_ item: PreferenceItem, _ page: PreferencePage) -> String {
        let table: WorkspaceStrings.Table = page.stringTable == "idef0" ? .global : .global
        let s = WorkspaceStrings.string(item.titleKey, language: model.language, table: table)
        guard s == item.titleKey else { return s }
        return Self.fallbackTitles[item.key].map { String(localized: String.LocalizationValue($0)) } ?? item.titleKey
    }

    static let fallbackTitles: [String: String] = [
        "DEFAULT_BACKGROUND": "Diagram background", "DEFAULD_FUNCTIONAL_BLOCK_COLOR": "Activity box fill",
        "DEFAULD_FUNCTIONAL_BLOCK_TEXT_COLOR": "Activity box text", "DEFAULT_DATA_STORE_COLOR": "Data store fill",
        "DEFAULT_DATA_STORE_TEXT_COLOR": "Data store text", "DEFAULT_EXTERNAL_COLOR": "External entity fill",
        "DEFAULT_EXTERNAL_TEXT_COLOR": "External entity text", "DEFAULT_ARROW_COLOR": "Arrows",
        "DEFAULT_TEXT_COLOR": "Free text", "DEFAULT_DFDS_ROLE_COLOR": "Role fill", "DEFAULT_DFDS_ROLE_TEXT_COLOR": "Role text",
        "DEFAULT_ARROW_FONT": "Arrow labels", "DEFAULT_FUNCTIONAL_BLOCK_FONT": "Activity boxes", "DEFAULT_TEXT_FONT": "Free text",
        "DEFAULT_DATA_STORE_FONT": "Data stores", "DEFAULT_EXTERNAL_REFERENCE_FONT": "External entities",
        "DEFAULT_DFDS_ROLE_FONT": "Roles", "SECOND_PART_MINUS": "DFDS details: smaller by", "ON_DOUBLE_CLICK": "Double-click a box",
    ]

    public var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { general }
            Tab("Diagrams", systemImage: "square.on.square.dashed") { diagrams }
            Tab("AI Agents", systemImage: "sparkles") { agents }
        }
        .frame(width: 560, height: 520)
        .onDisappear { save() }
    }

    var general: some View {
        Form {
            Section {
                if let lang = item(AppOptionKeys.language) {
                    Picker("Language", selection: Binding(
                        get: { if case .string(let s) = model.value(lang) { s } else { "en" } },
                        set: { model.setValue(.string($0), for: lang); languageChanged = true; save() })) {
                        Text("English").tag("en")
                        Text("Русский").tag("ru")
                        Text("Українська").tag("uk")
                    }
                }
                if languageChanged {
                    Label("The new language is used after Ramus restarts.", systemImage: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Diagram editing") {
                if let dc = item("ON_DOUBLE_CLICK") {
                    Picker("Double-clicking a box", selection: Binding(
                        get: { if case .string(let s) = model.value(dc) { s } else { "EDIT" } },
                        set: { model.setValue(.string($0), for: dc); save() })) {
                        Text("Shows its attributes").tag("EDIT")
                        Text("Renames it").tag("RENAME")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    var diagrams: some View {
        Form {
            let page = ApplicationPreferencePages.idef0View
            Section("Colours of new objects") {
                ForEach(page.items.filter { if case .color = $0.kind { true } else { false } }) { it in
                    ColorPicker(title(it, page), selection: Binding(
                        get: { if case .color(let c) = model.value(it) { Color(rgba: c) } else { .white } },
                        set: { model.setValue(.color(RGBAColor(color: $0)), for: it); save() }), supportsOpacity: false)
                }
            }
            Section("Fonts of new objects") {
                ForEach(page.items.filter { if case .font = $0.kind { true } else { false } }) { it in
                    FontRow(title: title(it, page), value: Binding(
                        get: { if case .font(let f) = model.value(it) { f } else { FontSpec(name: "Dialog", style: 0, size: 10) } },
                        set: { model.setValue(.font($0), for: it); save() }))
                }
            }
        }
        .formStyle(.grouped)
    }

    var agents: some View {
        let path = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ramus-mcp").path
        return Form {
            Section {
                Text("AI agents can read and build Ramus models through the Model Context Protocol, without screenshots: they work with activities, arrows and catalogs by name and code.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Connect Claude Code") {
                let cmd = "claude mcp add ramus -- \"\(path)\""
                Text(cmd).font(RamusTheme.Typography.code).textSelection(.enabled)
                Button("Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                }
            }
            Section("Other MCP clients") {
                let json = "{\"mcpServers\": {\"ramus\": {\"command\": \"\(path)\"}}}"
                Text(json).font(RamusTheme.Typography.code).textSelection(.enabled)
                Button("Copy Configuration") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(json, forType: .string)
                }
            }
            Section {
                Label("When an agent saves the model you have open (with no unsaved edits of your own), this window reloads it automatically.",
                      systemImage: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    func save() {
        model.save()
        RamusPreferences.apply()
    }
}

struct FontRow: View {
    let title: String
    @Binding var value: FontSpec

    static let families = ["Dialog", "SansSerif", "Serif", "Monospaced", "Arial", "Helvetica", "Times New Roman", "Courier New"]

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Picker("", selection: Binding(get: { value.name }, set: { value.name = $0 })) {
                    ForEach(Array(Set(Self.families + [value.name])).sorted(), id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 150)
                Stepper("\(value.size) pt", value: Binding(get: { value.size }, set: { value.size = $0 }), in: 6...48)
                    .fixedSize()
                Toggle("B", isOn: Binding(get: { value.style & 1 != 0 }, set: { value.style = $0 ? value.style | 1 : value.style & ~1 }))
                    .toggleStyle(.button)
                    .bold()
            }
        }
    }
}

extension Color {
    init(rgba c: RGBAColor) {
        self.init(red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: Double(c.alpha) / 255)
    }
}

extension RGBAColor {
    init(color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(red: Int((ns.redComponent * 255).rounded()), green: Int((ns.greenComponent * 255).rounded()),
                  blue: Int((ns.blueComponent * 255).rounded()), alpha: Int((ns.alphaComponent * 255).rounded()))
    }
}

/// Applies stored application options to the running app (defaults for new diagram objects,
/// double-click behaviour, UI language).
public enum RamusPreferences {
    @MainActor static var doubleClickRenames = false

    @MainActor public static func apply() {
        let store = UserDefaultsPreferenceStore()
        let pages = ApplicationPreferencePages.all
        func item(_ key: String) -> PreferenceItem? { pages.flatMap(\.items).first { $0.key == key } }
        func color(_ key: String) -> [Int]? {
            guard let it = item(key), case .color(let c) = ApplicationPreferencesModel.read(it, from: store) else { return nil }
            return [c.red, c.green, c.blue, c.alpha]
        }
        func font(_ key: String) -> (String, Int, Int)? {
            guard let it = item(key), case .font(let f) = ApplicationPreferencesModel.read(it, from: store) else { return nil }
            return (f.name, f.style, f.size)
        }
        IDEF0FontBridge.applyDefaults(blockFill: color("DEFAULD_FUNCTIONAL_BLOCK_COLOR"),
                                      blockText: color("DEFAULD_FUNCTIONAL_BLOCK_TEXT_COLOR"),
                                      arrow: color("DEFAULT_ARROW_COLOR"),
                                      blockFont: font("DEFAULT_FUNCTIONAL_BLOCK_FONT"), arrowFont: font("DEFAULT_ARROW_FONT"))
        if let it = item("ON_DOUBLE_CLICK"), case .string(let s) = ApplicationPreferencesModel.read(it, from: store) {
            doubleClickRenames = s == "RENAME"
        }
        if let it = item(AppOptionKeys.language), case .string(let s) = ApplicationPreferencesModel.read(it, from: store) {
            let code = s.hasPrefix("uk") ? "uk" : s.hasPrefix("ru") ? "ru" : "en"
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
            WorkspaceStrings.defaultLanguage = WorkspaceLanguage(rawValue: code) ?? .en
        }
    }
}

// MARK: - Project settings

struct ProjectSettingsSheet: View {
    @State var model: ProjectPreferencesModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                Tab("Catalog Attributes", systemImage: "list.bullet.rectangle") {
                    Form {
                        Section {
                            Text("Attributes added to every new catalog.").foregroundStyle(.secondary)
                            ForEach(model.autoAddAttributes) { a in
                                Toggle(isOn: Binding(get: { a.isSelected }, set: { model.setAutoAdd(a.attributeId, selected: $0) })) {
                                    HStack { Text(a.name); Spacer(); Text(a.typeName).foregroundStyle(.secondary) }
                                }
                            }
                        }
                        Section {
                            Picker("Item name", selection: $model.attributeForNameId) {
                                Text("None").tag(Int?.none)
                                ForEach(model.attributeForNameOptions) { a in Text(a.name).tag(Int?.some(a.attributeId)) }
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
                if model.showsOwnersPage {
                    Tab("Owners", systemImage: "person.2") {
                        Form {
                            Section {
                                Text("Catalogs whose items can own (perform) activities.").foregroundStyle(.secondary)
                                ForEach(model.owners) { o in
                                    Toggle(o.name, isOn: Binding(get: { o.isOwner }, set: { model.setOwner(o.qualifierId, $0) }))
                                }
                            }
                        }
                        .formStyle(.grouped)
                    }
                }
                Tab("Spelling", systemImage: "textformat.abc") {
                    Form {
                        Toggle("Check spelling", isOn: $model.spellCheck)
                        Picker("Dictionary", selection: $model.dictionaryId) {
                            ForEach(model.dictionaries, id: \.id) { Text($0.title).tag($0.id) }
                        }
                        .disabled(!model.spellCheck)
                    }
                    .formStyle(.grouped)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { model.save(); dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 520, height: 460)
    }
}
