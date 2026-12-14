// Part of Ramus for macOS, GPL-3.0.
// The "Item attributes editor" (Java ElementAttributesEditor) as a native inspector.

import RamusDesign
import RamusWorkspace
import SwiftUI

struct ElementInspectorView: View {
    @Bindable var model: ElementInspectorModel
    /// Bumped after field edits: InspectorField is a plain class, not observable.
    @State private var revision = 0
    @State private var message: String?
    @State private var needsConfirmation = false
    @State private var valueSession: AttributeEditorSessionModel?

    var body: some View {
        Group {
            if model.element == nil {
                ContentUnavailableView("No Selection", systemImage: "slider.horizontal.3",
                                       description: Text("Select an item to edit its attributes."))
            } else {
                Form {
                    Section(model.element?.name ?? "") {
                        ForEach(model.fields) { field in
                            row(field).id("\(field.id)-\(revision)")
                        }
                    }
                    if let message {
                        Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                    }
                }
                .formStyle(.grouped)
                .safeAreaInset(edge: .bottom) { buttons }
            }
        }
        .sheet(item: Binding(get: { valueSession.map(IdentifiedBox.init) }, set: { valueSession = $0?.value })) { box in
            AttributeValueSheet(session: box.value) {
                model.select(element: model.element)
                revision += 1
            }
        }
        .confirmationDialog("An item with this name already exists. Continue?", isPresented: $needsConfirmation,
                            titleVisibility: .visible) {
            Button("Continue") { handle(model.apply(confirmed: true)) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var buttons: some View {
        HStack {
            Button("Revert") { model.cancel(); message = nil; revision += 1 }
                .disabled(!model.isDirty)
            Spacer()
            Button("Apply") { handle(model.apply()) }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.isDirty)
        }
        .id(revision)
        .padding(RamusTheme.Space.m)
    }

    private func handle(_ result: InspectorApplyResult) {
        switch result {
        case .applied, .nothingToApply: message = nil
        case .invalid(_, let m): message = m
        default: needsConfirmation = true
        }
        revision += 1
    }

    @ViewBuilder
    private func row(_ field: RamusWorkspace.InspectorField) -> some View {
        let dirty = field.isDirty
        let title = Text(field.title).fontWeight(dirty ? .semibold : .regular)
        if !field.isEditable {
            LabeledContent { Text(field.displayText).foregroundStyle(.secondary) } label: { title }
        } else {
            switch field.cellEditorKind {
            case .comboBox, .elementPicker:
                let choices = field.choices()
                Picker(selection: Binding(get: { choices.first { $0.value == field.value }?.id ?? Int.min },
                                          set: { id in
                                              if let c = choices.first(where: { $0.id == id }) { field.value = c.value; revision += 1 }
                                          })) {
                    ForEach(choices) { c in
                        Text(c.code.isEmpty ? c.title : "\(c.code)  \(c.title)").tag(c.id)
                    }
                } label: { title }
            case .datePicker:
                if case .date(let d) = field.value {
                    DatePicker(selection: Binding(get: { d }, set: { field.value = .date($0); revision += 1 }),
                               displayedComponents: .date) { title }
                } else {
                    LabeledContent {
                        Button("Set Date") { field.value = .date(Date()); revision += 1 }.controlSize(.small)
                    } label: { title }
                }
            case .textField, .editableComboBox:
                LabeledContent {
                    InlineTextField(initial: field.editingText, invalid: field.error != nil) { text in
                        _ = field.setText(text); revision += 1
                    }
                } label: { title }
            default:
                // Values edited in their own editor (Table, File, HTML text, Projection, Price).
                LabeledContent {
                    Button {
                        valueSession = model.makeSession(attributeId: field.attribute.id)
                    } label: {
                        HStack(spacing: 6) {
                            Text(field.displayText.isEmpty ? String(localized: "Edit…") : field.displayText)
                                .foregroundStyle(.secondary).lineLimit(1)
                            Image(systemName: "ellipsis.circle").foregroundStyle(.tint)
                        }
                    }
                    .buttonStyle(.plain)
                } label: { title }
            }
        }
    }
}

/// A text field that commits on Return or when focus leaves.
private struct InlineTextField: View {
    @State private var text: String
    let invalid: Bool
    let commit: (String) -> Void
    private let initial: String
    @FocusState private var focused: Bool

    init(initial: String, invalid: Bool, commit: @escaping (String) -> Void) {
        _text = State(initialValue: initial)
        self.initial = initial; self.invalid = invalid; self.commit = commit
    }

    var body: some View {
        TextField("", text: $text)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .foregroundStyle(invalid ? .red : .primary)
            .onSubmit { commit(text) }
            .onChange(of: focused) { _, f in if !f, text != initial { commit(text) } }
    }
}
