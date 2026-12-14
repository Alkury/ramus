// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: idef0-common com.ramussoft.pb.master.{NewProjectDialog,
// MainDialog, Factory, gui.MainPanel, gui.DefaultPanel, gui.DefaultPanelCreator,
// model.Property/DefaultProperty/DefaultProperties/DefaultMasterModel}.

import Foundation
import Observation
import RamusCore

/// Field kinds of the wizard (Java `Property` type constants).
public enum WizardFieldKind: Int, Sendable {
    case integer = 0, textField = 1, text = 2, htmlText = 3, other = 4
}

/// One wizard field; `key` is also the label key (e.g. `"autor:"` in the IDEF0 strings).
public struct WizardField: Equatable, Sendable, Identifiable {
    public var key: String
    public var kind: WizardFieldKind
    public var value: String = ""
    public var id: String { key }
}

/// One wizard page: description (HTML, `*.Describe` key) and its fields.
public struct WizardStep: Equatable, Sendable, Identifiable {
    public var describeKey: String
    public var fields: [WizardField]
    public var id: String { describeKey }
}

/// IDEF0 diagram type picked on the first page (radio buttons IDEF0 / DFD / DFDS).
public enum NewModelDiagramType: String, Sendable, CaseIterable {
    case idef0 = "IDEF0", dfd = "DFD", dfds = "DFDS"
}

/// The data collected by the wizard, handed to the IDEF0 layer on Finish.
public struct NewProjectData: Equatable, Sendable {
    public var author: String
    public var projectName: String
    public var modelName: String
    public var usedAt: String
    public var definition: String
    public var diagramType: NewModelDiagramType
    /// Catalogs (qualifiers) to create, trimmed, unique, non-empty, in order.
    public var catalogs: [String]
    /// Catalogs marked as owners (subset of `catalogs`).
    public var owners: [String]

    public init(author: String = "", projectName: String = "", modelName: String, usedAt: String = "", definition: String = "",
                diagramType: NewModelDiagramType = .idef0, catalogs: [String] = [], owners: [String] = []) {
        self.author = author; self.projectName = projectName; self.modelName = modelName; self.usedAt = usedAt
        self.definition = definition; self.diagramType = diagramType; self.catalogs = catalogs; self.owners = owners
    }
}

/// Creates the model from wizard data (seam: implemented with RamusIDEF0 —
/// `NDataPluginFactory`/`IDEF0Plugin.installFunctionAttributes`/`ProjectOptions` — by the IDEF0
/// layer). Called inside one user transaction.
public protocol NewProjectCreator: AnyObject {
    /// Returns the id of the created model qualifier (base function).
    func createProject(_ data: NewProjectData, engine: Engine) throws -> Int
}

/// Model of the new-project wizard (`Master "{0}"` with `project options`): pages
/// 1 `name_author.Describe` (autor:, project_name:, model_name: + IDEF0/DFD/DFDS radios),
/// 2 `used_at.Describe` (used_at:), 3 `describe.Describe` (definition: multi-line),
/// 4 `Clasificators.Describe` (clasificator1:...5:), 5 `ouners.Describe` (Catalog | Owner check
/// grid of the entered catalogs). Buttons Back / Next / Finish / Cancel (asks `ReallyCancel`),
/// label `EtapOf` "Step {0} Of {1}".
@Observable
public final class NewProjectWizardModel {
    public let language: WorkspaceLanguage
    public private(set) var steps: [WizardStep]
    public private(set) var currentStep = 0
    public var diagramType: NewModelDiagramType = .idef0
    /// Owner flags by catalog name (last page).
    public private(set) var owners: Set<String> = []

    public init(language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.language = language
        steps = [
            WizardStep(describeKey: "name_author.Describe", fields: [WizardField(key: "autor:", kind: .textField),
                                                                      WizardField(key: "project_name:", kind: .textField),
                                                                      WizardField(key: "model_name:", kind: .textField)]),
            WizardStep(describeKey: "used_at.Describe", fields: [WizardField(key: "used_at:", kind: .textField)]),
            WizardStep(describeKey: "describe.Describe", fields: [WizardField(key: "definition:", kind: .text)]),
            WizardStep(describeKey: "Clasificators.Describe", fields: (1...5).map { WizardField(key: "clasificator\($0):", kind: .textField) }),
            WizardStep(describeKey: "ouners.Describe", fields: []),
        ]
    }

    public var title: String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string("Master", language: language, table: .wizard),
                                       [WorkspaceStrings.string("project options", language: language, table: .wizard)])
    }

    public var stepText: String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string("EtapOf", language: language, table: .wizard), [currentStep + 1, steps.count])
    }

    public var canGoBack: Bool { currentStep > 0 }
    public var canGoNext: Bool { currentStep < steps.count - 1 }
    /// Finish is always enabled (Java).
    public var canFinish: Bool { true }
    public var isOwnersStep: Bool { currentStep == steps.count - 1 }

    public func next() { if canGoNext { currentStep += 1 } }
    public func back() { if canGoBack { currentStep -= 1 } }

    public func value(_ key: String) -> String {
        for s in steps { if let f = s.fields.first(where: { $0.key == key }) { return f.value } }
        return ""
    }

    public func setValue(_ value: String, for key: String) {
        for i in steps.indices {
            if let j = steps[i].fields.firstIndex(where: { $0.key == key }) { steps[i].fields[j].value = value }
        }
    }

    /// Java `getClasifiactors()`.
    public var catalogs: [String] {
        var list: [String] = []
        for i in 1...5 {
            let c = value("clasificator\(i):").trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty && !list.contains(c) { list.append(c) }
        }
        return list
    }

    public func setOwner(_ catalog: String, _ isOwner: Bool) {
        if isOwner { owners.insert(catalog) } else { owners.remove(catalog) }
    }

    public var cancelConfirmation: String { WorkspaceStrings.string("ReallyCancel", language: language, table: .wizard) }

    /// Default model name when empty (`base_function`).
    public var defaultModelName: String { WorkspaceStrings.string("base_function", language: language, table: .wizard) }

    public var data: NewProjectData {
        let model = value("model_name:")
        return NewProjectData(author: value("autor:"), projectName: value("project_name:"),
                              modelName: model.isEmpty ? defaultModelName : model, usedAt: value("used_at:"),
                              definition: value("definition:"), diagramType: diagramType, catalogs: catalogs,
                              owners: catalogs.filter { owners.contains($0) })
    }

    /// Finish: one user transaction; Java set a no-undo point before and after (the new project
    /// can't be undone). Returns the model qualifier id (then show `Workspace.IDEF0` and open the
    /// diagram).
    @discardableResult
    public func finish(engine: Engine, creator: NewProjectCreator) throws -> Int {
        engine.journaled?.setNoUndoPoint()
        let id = try withAttributeTransaction(engine) { try creator.createProject(data, engine: engine) }
        engine.journaled?.setNoUndoPoint()
        return id
    }
}
