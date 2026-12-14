// Part of Ramus for macOS, GPL-3.0.
// The element tree-table of a classifier (Java TableTabView), drawn natively on ElementTableModel.

import RamusDesign
import RamusWorkspace
import SwiftUI

struct ClassifierTableView: View {
    @Bindable var model: ElementTableModel
    @State private var editing: String?
    @State private var editText = ""
    @State private var pendingDelete: DeleteConfirmation?
    @State private var findVisible = false
    @State private var choosingIcon = false
    /// Item icons from the model (Core icon attribute), by element id.
    @State private var icons: [Int: NSImage] = [:]
    @FocusState private var editorFocused: Bool

    private let codeWidth: CGFloat = 64
    private func width(_ c: ElementTableColumn) -> CGFloat { CGFloat(c.width ?? (c.isNameColumn ? 340 : 170)) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, striped: index.isMultiple(of: 2))
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            if findVisible { findBar }
        }
        .background(.background)
        .toolbar { toolbar }
        .sheet(isPresented: $choosingIcon) {
            IconChooserSheet { icon in
                let els = model.selectedElementIds.compactMap { model.engine.element(withId: $0) }
                IconAssignment.setIcon(engine: model.engine, icon: icon, elements: els)
                loadIcons()
            }
        }
        .onAppear(perform: loadIcons)
        .onChange(of: model.rows) { _, _ in loadIcons() }
        .confirmationDialog(pendingDelete?.question ?? "", isPresented: .constant(pendingDelete != nil),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let c = pendingDelete { _ = model.confirmDelete(c) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            Text("Code").frame(width: codeWidth, alignment: .leading).padding(.leading, RamusTheme.Space.m)
            ForEach(model.columns) { c in
                Text(c.title)
                    .lineLimit(1)
                    .frame(width: width(c), alignment: .leading)
                    .padding(.leading, RamusTheme.Space.s)
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .frame(height: 30)
        .background(.bar)
    }

    // MARK: Rows

    private func rowView(_ row: ElementTableRow, striped: Bool) -> some View {
        let selected = model.selection.contains(row.id)
        return HStack(spacing: 0) {
            Text(row.code)
                .font(RamusTheme.Typography.nodeNumber)
                .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                .frame(width: codeWidth, alignment: .leading)
                .padding(.leading, RamusTheme.Space.m)
            ForEach(Array(model.columns.enumerated()), id: \.element.id) { i, c in
                cell(row, column: c, index: i, selected: selected)
                    .frame(width: width(c), alignment: alignment(row.cells[safe: i]?.alignment))
                    .padding(.leading, RamusTheme.Space.s)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 28)
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor).padding(.horizontal, 4)
            } else if striped {
                Color.primary.opacity(0.028)
            }
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { beginEdit(row) }
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) {
                if selected { model.selection.remove(row.id) } else { model.selection.insert(row.id) }
            } else {
                model.selection = [row.id]
            }
        }
        .contextMenu { contextMenu(row) }
    }

    @ViewBuilder
    private func cell(_ row: ElementTableRow, column c: ElementTableColumn, index i: Int, selected: Bool) -> some View {
        let display = row.cells[safe: i]
        if c.isNameColumn {
            HStack(spacing: 4) {
                Color.clear.frame(width: CGFloat(row.depth) * 16, height: 1)
                Button { withAnimation(RamusTheme.Motion.quick) { model.toggleExpanded(row.id) } } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .opacity(row.hasChildren ? 0.7 : 0)
                if let id = row.elementId, let img = icons[id] {
                    Image(nsImage: img).resizable().interpolation(.high).frame(width: 16, height: 16).frame(width: 18)
                } else {
                    RamusIconView(row.hasChildren ? .folder : .sheet)
                        .font(.system(size: 12))
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                        .frame(width: 18)
                }
                if editing == row.id {
                    TextField("", text: $editText)
                        .textFieldStyle(.plain)
                        .focused($editorFocused)
                        .onSubmit { commitEdit(row) }
                        .onExitCommand { editing = nil }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 4)
                        .background(.background, in: RoundedRectangle(cornerRadius: 4))
                } else {
                    Text(display?.text ?? "").lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        } else if let check = display?.checkState {
            Image(systemName: check ? "checkmark.square.fill" : "square")
                .foregroundStyle(selected ? AnyShapeStyle(.white) : check ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        } else {
            Text(display?.text ?? "")
                .lineLimit(1)
                .foregroundStyle(display?.isPlaceholder == true && !selected ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.foreground))
                .monospacedDigit()
        }
    }

    private func alignment(_ a: CellAlignment?) -> Alignment {
        switch a {
        case .trailing: .trailing
        case .center: .center
        default: .leading
        }
    }

    private func loadIcons() {
        var out: [Int: NSImage] = [:]
        for r in model.rows {
            guard let id = r.elementId, let el = model.engine.element(withId: id),
                  let icon = IconAssignment.icon(engine: model.engine, element: el, hasChildren: r.hasChildren, expanded: r.isExpanded),
                  let img = NSImage(data: icon.data) else { continue }
            out[id] = img
        }
        icons = out
    }

    private func beginEdit(_ row: ElementTableRow) {
        guard let nameIndex = model.columns.firstIndex(where: \.isNameColumn), row.editable[safe: nameIndex] == true else { return }
        editText = row.cells[safe: nameIndex]?.text ?? ""
        editing = row.id
        editorFocused = true
    }

    private func commitEdit(_ row: ElementTableRow) {
        if let id = row.elementId { _ = model.rename(elementId: id, to: editText, allowDuplicateName: true) }
        editing = nil
    }

    // MARK: Actions

    private func requestDelete() {
        let c = model.delete()
        if c.problem == nil { pendingDelete = c }
    }

    @ViewBuilder private func contextMenu(_ row: ElementTableRow) -> some View {
        Button { beginEdit(row) } label: { Label("Rename", ramus: .edit) }
        Divider()
        Button { _ = model.addElement() } label: { Label("New Item", ramus: .add) }
        Button { _ = model.addChildElement() } label: { Label("New Child Item", ramus: .addChild) }
        Button { model.selection = [row.id]; choosingIcon = true } label: { Label("Set Icon…", ramus: .setIcon) }
        Divider()
        Button { _ = model.moveSelection(.up) } label: { Label("Move Up", ramus: .moveUp) }
        Button { _ = model.moveSelection(.down) } label: { Label("Move Down", ramus: .moveDown) }
        Button { _ = model.moveSelection(.left) } label: { Label("Outdent", ramus: .moveLeft) }
        Button { _ = model.moveSelection(.right) } label: { Label("Indent", ramus: .moveRight) }
        Divider()
        Button(role: .destructive) { model.selection = [row.id]; requestDelete() } label: { Label("Delete", ramus: .delete) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { _ = model.addElement() } label: { Label("New Item", ramus: .add) }
                .disabled(!model.isEnabled(.createElement))
            Button { _ = model.addChildElement() } label: { Label("New Child Item", ramus: .addChild) }
                .disabled(!model.isEnabled(.createChildElement))
            Button { requestDelete() } label: { Label("Delete", ramus: .delete) }
                .disabled(!model.isEnabled(.deleteElement))
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            Button { model.expandAll() } label: { Label("Expand All", ramus: .expand) }
            Button { model.collapseAll() } label: { Label("Collapse All", ramus: .collapse) }
            Button { model.sortByName() } label: { Label("Sort by Name", ramus: .sortAscending) }
                .disabled(!model.isEnabled(.sortByName))
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button { withAnimation(RamusTheme.Motion.quick) { findVisible.toggle() } } label: { Label("Find", ramus: .find) }
                .keyboardShortcut("f")
        }
    }

    private var findBar: some View {
        HStack(spacing: RamusTheme.Space.s) {
            RamusIconView(.find).foregroundStyle(.secondary)
            TextField("Find", text: $model.findText)
                .textFieldStyle(.plain)
                .onSubmit { _ = model.find() }
            if model.findFailed { Text("Not Found").font(.caption).foregroundStyle(.red) }
            Button { _ = model.findNext() } label: { RamusIconView(.goToChild) }.buttonStyle(.borderless)
                .keyboardShortcut("g")
            Button { findVisible = false } label: { RamusIconView(.close) }.buttonStyle(.borderless)
        }
        .padding(.horizontal, RamusTheme.Space.m)
        .padding(.vertical, RamusTheme.Space.s)
        .glassEffect(.regular, in: .capsule)
        .padding(RamusTheme.Space.m)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
