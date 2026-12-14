// Part of Ramus for macOS, GPL-3.0.
// File ▸ Import / Export Catalogs (Java StandardFilePlugin) and the icon library for catalog items.

import AppKit
import RamusAgent
import RamusCore
import RamusDesign
import RamusWorkspace
import SwiftUI

// MARK: - Import / export catalogs

struct CatalogPickSheet: View {
    enum Mode { case export, `import` }
    let mode: Mode
    let catalogs: [Qualifier]
    let onConfirm: ([Qualifier], Bool) -> Void
    @State private var chosen: Set<Int> = []
    @State private var updateExisting = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(mode == .export ? "Export Catalogs" : "Import Catalogs").font(.headline).padding(RamusTheme.Space.l)
            List {
                ForEach(catalogs, id: \.id) { q in
                    Toggle(q.name, isOn: Binding(get: { chosen.contains(q.id) },
                                                 set: { if $0 { chosen.insert(q.id) } else { chosen.remove(q.id) } }))
                }
            }
            .frame(minHeight: 240)
            if mode == .import {
                Picker("If an item exists", selection: $updateExisting) {
                    Text("Update the item").tag(true)
                    Text("Skip the item").tag(false)
                }
                .pickerStyle(.radioGroup)
                .padding(RamusTheme.Space.l)
            }
            HStack {
                Button("Select All") { chosen = Set(catalogs.map(\.id)) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(mode == .export ? "Export…" : "Import") {
                    onConfirm(catalogs.filter { chosen.contains($0.id) }, updateExisting)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent).disabled(chosen.isEmpty)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 420, height: 460)
    }
}

// MARK: - Icon library

enum RamusIconLibrary {
    /// The 1002 icons shipped with Ramus (Contents/Resources/icons.zip), or the repository copy
    /// when running from a build folder.
    static var archive: URL? {
        if let u = Bundle.main.url(forResource: "icons", withExtension: "zip") { return u }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Packaging/Resources/icons.zip")
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }
}

struct IconChooserSheet: View {
    let onChoose: (IconImage?) -> Void
    @State private var library = IconLibraryModel(archives: RamusIconLibrary.archive.map { [$0] } ?? [])
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let icons = library.icons.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        VStack(spacing: 0) {
            HStack {
                Text("Choose Icon").font(.headline)
                Spacer()
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            .padding(RamusTheme.Space.l)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 6), count: 12), spacing: 6) {
                    ForEach(Array(icons.enumerated()), id: \.offset) { _, icon in
                        Button { onChoose(icon); dismiss() } label: {
                            Group {
                                if let img = NSImage(data: icon.data) { Image(nsImage: img).interpolation(.high) } else { Color.clear }
                            }
                            .frame(width: 40, height: 40)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .help(icon.name)
                    }
                }
                .padding(RamusTheme.Space.l)
            }
            HStack {
                Text("\(icons.count) icons").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("No Icon") { onChoose(nil); dismiss() }
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 680, height: 560)
        .onAppear { library.reload() }
    }
}
