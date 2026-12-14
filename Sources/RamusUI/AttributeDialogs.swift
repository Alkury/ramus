// Part of Ramus for macOS, GPL-3.0.
// Attribute management (list, create/edit with per-type options, catalog membership) and the
// editor for values that do not fit a single field (rich text, references, prices, files).

import AppKit
import RamusCore
import RamusDesign
import RamusWorkspace
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Attributes list

struct AttributesSheet: View {
    @State var model: AttributeListModel
    @State private var editing: AttributePreferencesModel?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label { Text("Attributes").font(.headline) } icon: { RamusIconView(.workspaceElements) }
                Spacer()
                Button { editing = model.makeCreateAttributeModel() } label: { Label("New Attribute", ramus: .add) }
                    .disabled(!model.canCreate)
                Button { if let id = model.selection.first { editing = model.makePreferencesModel(forRow: id) } } label: {
                    Label("Edit", ramus: .preferences)
                }
                .disabled(!model.canEditPreferences)
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", ramus: .delete) }
                    .disabled(!model.canDelete)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(RamusTheme.Space.l)

            Table(model.rows, selection: $model.selection) {
                TableColumn("Name") { r in
                    Text(r.name).padding(.leading, CGFloat(r.depth) * 14)
                }
                TableColumn("Type") { r in Text(r.typeName).foregroundStyle(.secondary) }.width(170)
            }
            .contextMenu(forSelectionType: Int.self) { ids in
                if let id = ids.first {
                    Button("Edit…") { editing = model.makePreferencesModel(forRow: id) }
                    Button("Delete", role: .destructive) { model.selection = ids; confirmDelete = true }
                }
            } primaryAction: { ids in
                if let id = ids.first { editing = model.makePreferencesModel(forRow: id) }
            }

            HStack {
                Button("Sort by Name") { model.sortByName() }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 520, height: 520)
        .sheet(item: Binding(get: { editing.map(IdentifiedBox.init) }, set: { editing = $0?.value })) { box in
            AttributeEditSheet(model: box.value) { model.reload() }
        }
        .confirmationDialog("Delete the selected attributes everywhere they are used?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { model.deleteSelected() }
        }
    }
}

struct AttributeEditSheet: View {
    @State var model: AttributePreferencesModel
    let onDone: () -> Void
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Form {
                    Section {
                        TextField("Name", text: $model.name)
                        Picker("Type", selection: Binding(get: { model.selectedType?.description ?? "" },
                                                          set: { d in model.selectedType = model.typeOptions.first { $0.type.description == d }?.type })) {
                            ForEach(model.typeOptions) { Text($0.title).tag($0.type.description) }
                        }
                        .disabled(model.isTypeLocked)
                    }
                    if let editor = model.typeEditor { TypeOptionsSection(editor: editor) }
                }
                .formStyle(.grouped)
                Divider()
                VStack(alignment: .leading) {
                    Text("Used in catalogs").font(.subheadline.weight(.medium)).padding([.top, .horizontal])
                    List(model.qualifierSelection) { q in
                        Toggle(q.name, isOn: Binding(get: { q.isSelected }, set: { model.setQualifier(q.qualifierId, selected: $0) }))
                    }
                }
                .frame(width: 220)
            }
            if let error { Text(error).foregroundStyle(.red).padding(.horizontal) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("OK") {
                    do { _ = try model.apply(); onDone(); dismiss() } catch { self.error = String(describing: error) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
                .disabled(!model.isOKEnabled)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 640, height: 480)
        .navigationTitle(model.title)
    }
}

/// Type-specific options (Java AttributePreferenciesEditor panels).
struct TypeOptionsSection: View {
    let editor: AttributeTypePreferencesEditor

    var body: some View {
        switch editor {
        case let e as CurrencyPreferencesEditor:
            Section("Currency") {
                Picker("Currency", selection: Binding(get: { e.selectedCode ?? "" }, set: { e.selectedCode = $0.isEmpty ? nil : $0 })) {
                    Text("Default").tag("")
                    ForEach(Locale.commonISOCurrencyCodes, id: \.self) { Text($0).tag($0) }
                }
            }
        case let e as VariantPreferencesEditor:
            VariantOptions(editor: e)
        case let e as OtherElementPreferencesEditor:
            Section("Reference") {
                Picker("Catalog", selection: Binding(get: { e.selectedQualifierId }, set: { e.selectedQualifierId = $0 })) {
                    Text("None").tag(Int?.none)
                    ForEach(e.qualifiers, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
                }
                .disabled(e.isQualifierLocked)
                Picker("Show attribute", selection: Binding(get: { e.selectedAttributeId }, set: { e.selectedAttributeId = $0 })) {
                    Text("None").tag(Int?.none)
                    ForEach(e.attributes, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
                }
            }
        case let e as ElementListPreferencesEditor:
            Section("Projection") {
                Picker("Catalog 1", selection: Binding(get: { e.qualifier1Id }, set: { e.qualifier1Id = $0 })) {
                    Text("None").tag(Int?.none)
                    ForEach(e.qualifiers, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
                }
                Picker("Catalog 2", selection: Binding(get: { e.qualifier2Id }, set: { e.qualifier2Id = $0 })) {
                    Text("None").tag(Int?.none)
                    ForEach(e.qualifiers, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
                }
                VStack(alignment: .leading) {
                    Text("Link types (one per line)")
                    TextEditor(text: Binding(get: { e.connectionTypes }, set: { e.connectionTypes = $0 })).frame(minHeight: 70)
                }
            }
            .disabled(e.isLocked)
        default:
            EmptyView()
        }
    }
}

struct VariantOptions: View {
    let editor: VariantPreferencesEditor
    @State private var selection: Set<Int> = []
    @State private var tick = 0

    var body: some View {
        Section("Values") {
            let _ = tick
            ForEach(Array(editor.variants.enumerated()), id: \.element.id) { i, v in
                TextField("Value", text: Binding(get: { v.value }, set: { editor.rename(at: i, to: $0); tick += 1 }))
            }
            .onDelete { editor.remove(at: $0); tick += 1 }
            .onMove { from, to in
                for i in from.sorted() where i < to - 1 { _ = editor.moveDown([i]) }
                for i in from.sorted() where i > to { _ = editor.moveUp([i]) }
                tick += 1
            }
            Button { _ = editor.add(); tick += 1 } label: { Label("Add Value", ramus: .add) }
        }
    }
}

// MARK: - Value editor (dialog types)

struct AttributeValueSheet: View {
    @State var session: AttributeEditorSessionModel
    let onDone: () -> Void
    @State private var tick = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: RamusTheme.Space.m) {
            Text(session.title).font(.headline)
            let _ = tick
            content
            if let e = session.lastError { Text(e).foregroundStyle(.red) }
            HStack {
                Spacer()
                if session.isAcceptable {
                    Button("Cancel", role: .cancel) { session.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                    Button("OK") { if session.apply() { onDone(); dismiss() } }
                        .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
                        .disabled(!session.canUpdate)
                } else {
                    Button("Close") { onDone(); dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(RamusTheme.Space.xl)
        .frame(width: 560, height: 460)
        .onAppear { session.refreshChoices() }
        .onDisappear { session.close() }
    }

    @ViewBuilder var content: some View {
        switch session.value {
        case .html, .text, .empty where session.choices.isEmpty && session.tableModel == nil && !isFile:
            TextEditor(text: Binding(get: { session.text }, set: { _ = session.setText($0); tick += 1 }))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        case .prices:
            Table(Array(session.priceRows.enumerated()).map { PriceLine(index: $0.offset, row: $0.element) }) {
                TableColumn("From") { l in
                    DatePicker("", selection: Binding(get: { l.row.startDate ?? Date() },
                                                      set: { var r = l.row; r.startDate = $0; session.setPriceRow(l.index, r); tick += 1 }),
                               displayedComponents: .date).labelsHidden()
                }
                TableColumn("Price") { l in
                    TextField("", text: Binding(get: { l.row.value.map { String($0) } ?? "" },
                                                set: { _ = session.setPriceValueText(l.index, $0); tick += 1 }))
                }
            }
            HStack {
                Button { session.addPriceRow(); tick += 1 } label: { Label("Add Price", ramus: .add) }
                Button { session.removePriceRows(IndexSet(integer: session.priceRows.count - 1)); tick += 1 } label: { Label("Remove Last", ramus: .remove) }
                    .disabled(session.priceRows.isEmpty)
            }
        case .file(let f):
            fileEditor(f)
        default:
            if isFile {
                fileEditor(nil)
            } else if !session.choices.isEmpty {
                List(session.choices) { c in
                    Button {
                        if case .elements = session.value { session.toggleElement(c.id) } else { session.value = c.value }
                        tick += 1
                    } label: {
                        HStack {
                            Image(systemName: isChosen(c) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isChosen(c) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            if !c.code.isEmpty { Text(c.code).font(RamusTheme.Typography.nodeNumber).foregroundStyle(.secondary) }
                            Text(c.title)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } else if let t = session.tableModel {
                ContentUnavailableView("Table Attribute", systemImage: "tablecells",
                                       description: Text("\(t.rows.count) rows. Edit the table in its catalog view."))
            } else {
                TextField("Value", text: Binding(get: { session.text }, set: { _ = session.setText($0); tick += 1 }))
            }
        }
    }

    var isFile: Bool { session.attribute.attributeType.typeName == "File" }

    func isChosen(_ c: AttributeChoice) -> Bool {
        if case .elements = session.value { return session.isElementSelected(c.id) }
        return session.value == c.value
    }

    func fileEditor(_ f: FileAttachment?) -> some View {
        VStack(alignment: .leading, spacing: RamusTheme.Space.m) {
            if let f {
                LabeledContent("File", value: f.name)
                LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: Int64(f.data.count), countStyle: .file))
            } else {
                Text("No file attached").foregroundStyle(.secondary)
            }
            HStack {
                Button("Attach…") {
                    let p = NSOpenPanel()
                    if p.runModal() == .OK, let u = p.url { try? session.loadFile(from: u); tick += 1 }
                }
                Button("Open") { if let u = try? session.temporaryFileCopy() { NSWorkspace.shared.open(u) } }.disabled(f == nil)
                Button("Save As…") {
                    let p = NSSavePanel()
                    p.nameFieldStringValue = f?.name ?? "file"
                    if p.runModal() == .OK, let u = p.url { try? session.saveFile(to: u) }
                }
                .disabled(f == nil)
                Button("Remove", role: .destructive) { session.clearFile(); tick += 1 }.disabled(f == nil)
            }
            Spacer()
        }
    }

    struct PriceLine: Identifiable { let index: Int; let row: PriceRow; var id: Int { index } }
}
