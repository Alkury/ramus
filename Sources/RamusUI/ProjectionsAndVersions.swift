// Part of Ramus for macOS, GPL-3.0.
// "Elements" workspace: projections (element lists) as a link matrix between two catalogs, and
// data versions (branches): create, comment, activate.

import RamusCore
import RamusDesign
import RamusWorkspace
import SwiftUI

// MARK: - Projections list (sidebar actions live in the sheet below)

struct ProjectionPreferencesSheet: View {
    @State var model: ElementListPreferencesModel
    let onSaved: (Int) -> Void
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Name", text: $model.name)
                Picker("Rows", selection: $model.qualifier1Id) {
                    Text("Choose a catalog").tag(Int?.none)
                    ForEach(model.catalogs) { Text($0.name).tag(Int?.some($0.id)) }
                }
                .disabled(model.catalogsLocked)
                Picker("Columns", selection: $model.qualifier2Id) {
                    Text("Choose a catalog").tag(Int?.none)
                    ForEach(model.catalogs) { Text($0.name).tag(Int?.some($0.id)) }
                }
                .disabled(model.catalogsLocked)
                Section("Link types (optional, one per line)") {
                    TextEditor(text: $model.variantsText).frame(minHeight: 80)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(model.isEditMode ? "Save" : "Create") {
                    if let e = model.validate() { error = e; return }
                    if let a = model.save() { onSaved(a.id); dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 460, height: 420)
    }
}

// MARK: - Matrix

struct ProjectionMatrixView: View {
    @State var model: ElementListModel
    @State private var hover: (Int, Int)?
    private let cell: CGFloat = 24
    private let rowHeader: CGFloat = 230
    private let colHeader: CGFloat = 150

    var body: some View {
        let rows = model.rowItems, cols = model.columnItems
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 0) {
                // Column headers (rotated names)
                HStack(alignment: .bottom, spacing: 0) {
                    Color.clear.frame(width: rowHeader, height: colHeader)
                    ForEach(cols) { c in
                        Text(c.name)
                            .font(.callout)
                            .lineLimit(1)
                            .frame(width: colHeader - 8, alignment: .leading)
                            .rotationEffect(.degrees(-60), anchor: .leading)
                            .frame(width: cell, height: colHeader, alignment: .bottomLeading)
                            .foregroundStyle(hover?.1 == c.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            .help(c.code.isEmpty ? c.name : "\(c.code) \(c.name)")
                    }
                }
                ForEach(rows) { r in
                    HStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Color.clear.frame(width: CGFloat(r.depth) * 12, height: 1)
                            if !r.code.isEmpty { Text(r.code).font(RamusTheme.Typography.nodeNumber).foregroundStyle(.secondary) }
                            Text(r.name).lineLimit(1)
                                .foregroundStyle(hover?.0 == r.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        }
                        .frame(width: rowHeader, height: cell, alignment: .leading)
                        ForEach(cols) { c in cellView(r, c) }
                    }
                }
            }
            .padding(RamusTheme.Space.xl)
        }
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $model.isReverted) { Label("Swap Rows and Columns", ramus: .revert) }
            }
        }
        .onDisappear { model.close() }
    }

    @ViewBuilder func cellView(_ r: ProjectionHeaderItem, _ c: ProjectionHeaderItem) -> some View {
        let v = model.cell(rowElementId: r.id, columnElementId: c.id)
        let base = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Group {
            if model.showsCheckboxes {
                Button { model.setLinked(rowElementId: r.id, columnElementId: c.id, !v.isLinked) } label: {
                    base.fill(v.isLinked ? AnyShapeStyle(RamusTheme.Palette.accent) : AnyShapeStyle(.quaternary.opacity(0.5)))
                        .overlay { if v.isLinked { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(model.pickerItems, id: \.self) { t in
                        Button(t.isEmpty ? String(localized: "No link") : t) {
                            model.setVariant(rowElementId: r.id, columnElementId: c.id, t.isEmpty ? nil : t)
                        }
                    }
                } label: {
                    base.fill(v.isLinked ? AnyShapeStyle(RamusTheme.Palette.accent.opacity(0.85)) : AnyShapeStyle(.quaternary.opacity(0.5)))
                        .overlay { Text(String(v.text.prefix(2))).font(.caption2.bold()).foregroundStyle(.white) }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
        .disabled(!v.isEditable)
        .padding(2)
        .frame(width: cell, height: cell)
        .onHover { inside in hover = inside ? (r.id, c.id) : nil }
        .help("\(r.name) × \(c.name)\(v.text.isEmpty ? "" : ": \(v.text)")")
    }
}

// MARK: - Data versions

struct BranchesView: View {
    @State var model: BranchesModel
    @State private var askReason: ReasonPurpose?
    @State private var reason = ""
    @State private var confirmCreate = false

    enum ReasonPurpose: String, Identifiable { case create, edit; var id: String { rawValue } }

    var body: some View {
        List(selection: $model.selectedBranchId) {
            ForEach(model.rows) { n in
                HStack(spacing: RamusTheme.Space.s) {
                    Color.clear.frame(width: CGFloat(n.depth) * 16, height: 1)
                    Image(systemName: n.isActive ? "checkmark.circle.fill" : "arrow.triangle.branch")
                        .foregroundStyle(n.isActive ? AnyShapeStyle(RamusTheme.Palette.accent) : AnyShapeStyle(.secondary))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(n.title).fontWeight(n.isActive ? .semibold : .regular)
                        Text(n.timeText).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if n.isActive { Text("Active").font(.caption.weight(.medium)).foregroundStyle(.tint) }
                }
                .tag(n.id)
                .padding(.vertical, 2)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { model.activateSelected() } label: { Label("Activate Version", ramus: .activateBranch) }
                    .disabled(!model.isEnabled(.activateBranch))
                Button { confirmCreate = true } label: { Label("New Version", ramus: .branchDown) }
                    .disabled(!model.isEnabled(.addBranchChild))
                Button { reason = model.rows.first { $0.id == model.selectedBranchId }?.reason ?? ""; askReason = .edit } label: {
                    Label("Edit Reason", ramus: .editBranchComment)
                }
                .disabled(!model.isEnabled(.editBranchComment))
            }
        }
        .confirmationDialog(model.createBranchWarning, isPresented: $confirmCreate) {
            Button("Create Version") { reason = ""; askReason = .create }
        }
        .sheet(item: $askReason) { purpose in
            VStack(alignment: .leading, spacing: RamusTheme.Space.m) {
                Text(model.reasonPrompt).font(.headline)
                TextField("Reason", text: $reason, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { askReason = nil }.keyboardShortcut(.cancelAction)
                    Button("OK") {
                        if purpose == .create { _ = model.createChildBranch(reason: reason) } else { model.editSelectedReason(reason) }
                        askReason = nil
                    }
                    .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
                }
            }
            .padding(RamusTheme.Space.xl)
            .frame(width: 400)
        }
        .onDisappear { model.close() }
    }
}
