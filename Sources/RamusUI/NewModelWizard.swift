// Part of Ramus for macOS, GPL-3.0.
// The New Model wizard (Java "Master" / project options): author, project, model name and notation,
// "used at", definition, up to five catalogs and which of them own activities.

import RamusDesign
import RamusWorkspace
import SwiftUI

struct NewModelWizard: View {
    @State private var model = NewProjectWizardModel()
    let onFinish: (NewProjectData) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmCancel = false

    func s(_ key: String) -> String { WorkspaceStrings.string(key, language: model.language, table: .wizard) }

    /// Wizard descriptions are small HTML snippets; show them as plain text.
    func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func label(_ key: String) -> String { s(key).trimmingCharacters(in: CharacterSet(charactersIn: ": ")) }

    var body: some View {
        let step = model.steps[model.currentStep]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RamusTheme.Space.m) {
                RamusAppIcon().frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("New Model").font(.title3.weight(.semibold))
                    Text(model.stepText).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 5) {
                    ForEach(model.steps.indices, id: \.self) { i in
                        Capsule().fill(i <= model.currentStep ? AnyShapeStyle(RamusTheme.Palette.accent) : AnyShapeStyle(.quaternary))
                            .frame(width: i == model.currentStep ? 22 : 8, height: 8)
                    }
                }
                .animation(RamusTheme.Motion.quick, value: model.currentStep)
            }
            .padding(RamusTheme.Space.xl)

            Form {
                Section {
                    Text(plain(s(step.describeKey))).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.currentStep == 0 {
                    Section {
                        Picker("Notation", selection: $model.diagramType) {
                            ForEach(NewModelDiagramType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                if model.isOwnersStep {
                    Section("Catalogs that own activities") {
                        if model.catalogs.isEmpty {
                            Text("No catalogs were entered on the previous step.").foregroundStyle(.secondary)
                        }
                        ForEach(model.catalogs, id: \.self) { c in
                            Toggle(c, isOn: Binding(get: { model.data.owners.contains(c) }, set: { model.setOwner(c, $0) }))
                        }
                    }
                } else if !step.fields.isEmpty {
                    Section {
                        ForEach(step.fields) { f in
                            let binding = Binding(get: { model.value(f.key) }, set: { model.setValue($0, for: f.key) })
                            if f.kind == .text || f.kind == .htmlText {
                                VStack(alignment: .leading) {
                                    Text(label(f.key))
                                    TextEditor(text: binding).frame(minHeight: 120).font(.body)
                                }
                            } else {
                                TextField(label(f.key), text: binding,
                                          prompt: f.key == "model_name:" ? Text(model.defaultModelName) : nil)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 340)

            HStack {
                Button("Cancel", role: .cancel) { confirmCancel = true }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Back") { withAnimation(RamusTheme.Motion.quick) { model.back() } }.disabled(!model.canGoBack)
                if model.canGoNext {
                    Button("Next") { withAnimation(RamusTheme.Motion.quick) { model.next() } }
                        .keyboardShortcut(.defaultAction)
                }
                Button("Create") { onFinish(model.data); dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(model.canGoNext ? KeyboardShortcut("\r", modifiers: .command) : .defaultAction)
            }
            .padding(RamusTheme.Space.xl)
        }
        .frame(width: 560)
        .confirmationDialog(model.cancelConfirmation, isPresented: $confirmCancel) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
    }
}

extension RecentFilesModel {
    /// App-wide recent files, stored in UserDefaults with Java's keys.
    @MainActor static let shared = RecentFilesModel(store: UserDefaultsPreferenceStore())
    var urls: [URL] { existingURLs }
    func note(_ url: URL) { noteOpened(url) }
}
