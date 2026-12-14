// Part of Ramus for macOS, GPL-3.0.
// Creating models and catalogs the way Ramus's New Project wizard does — shared by the app's wizard
// and the MCP server so both produce identical files.

import Foundation
import RamusAttributes
import RamusCore
import RamusIDEF0
import RamusWorkspace

public enum ModelFactory {
    public struct CreatedModel {
        public let qualifier: Qualifier
        public let root: NFunction
        public let topActivity: NFunction?
    }

    public struct ProjectInfo {
        public var author = ""
        public var projectName = ""
        public var usedAt = ""
        public var definition = ""
        public init(author: String = "", projectName: String = "", usedAt: String = "", definition: String = "") {
            self.author = author; self.projectName = projectName; self.usedAt = usedAt; self.definition = definition
        }
    }

    /// The document's "Name" text attribute (created once, shared by models and catalogs).
    static func nameAttribute(_ e: Engine) -> Attribute {
        if let a = e.attributes().first(where: { $0.name == "Name" && $0.attributeType.pluginName == "Core"
            && $0.attributeType.typeName == "Text" }) { return a }
        let a = e.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        a.name = "Name"
        e.updateAttribute(a)
        return a
    }

    /// A new model with its A-0 root and the top activity A0, in one undo step.
    @discardableResult
    public static func createModel(engine e: Engine & Journaled, name: String, type: Int, topActivity: String?,
                                   info: ProjectInfo? = nil) throws -> CreatedModel {
        let own = !e.isUserTransactionStarted()
        if own { e.startUserTransaction() }
        defer { if own && e.isUserTransactionStarted() { e.commitUserTransaction() } }
        let q = e.createQualifier()
        q.name = name
        let nameAttr = nameAttribute(e)
        q.attributes.append(nameAttr)
        q.attributeForName = nameAttr.id
        e.updateQualifier(q)
        IDEF0Plugin.installFunctionAttributes(q, engine: e)
        let dp = IDEF0Models.dataPlugin(q, engine: e)
        guard let root = dp.baseFunction else { throw AgentError("The IDEF0 plugin did not create the model root.") }
        root.setName(name)
        root.decompositionType = type
        let a0 = dp.createFunction(parent: root, type: FunctionType.process)
        a0?.setName(topActivity?.isEmpty == false ? topActivity! : name)
        let metrics = DiagramMetrics(pageSize: nil)
        let w = 220.0, h = 120.0
        a0?.bounds = FRectangle(((metrics.clientWidth - w) / 2 / 3).rounded() * 3,
                                ((metrics.clientHeight - h) / 2 / 3).rounded() * 3, w, h)
        if let info {
            var po = root.projectOptions
            po.projectAutor = info.author
            po.projectName = info.projectName
            po.usedAt = info.usedAt
            po.definition = info.definition
            po.dateCreateDate = Date()
            po.dateChangeDate = Date()
            root.projectOptions = po
        }
        return CreatedModel(qualifier: q, root: root, topActivity: a0)
    }

    /// A new catalog (classifier) with the Name attribute as its name column.
    @discardableResult
    public static func createCatalog(document: RamusDocument, name: String) throws -> Qualifier {
        try createCatalog(engine: document.engine, accessRules: document.accessRules, name: name)
    }

    @discardableResult
    public static func createCatalog(engine: Engine, accessRules: AccessRules, name: String) throws -> Qualifier {
        let t = QualifierTreeModel(engine: engine, accessRules: accessRules)
        defer { t.close() }
        t.table.expandAll()
        guard let q = t.createCatalog(name: name) else { throw AgentError("Could not create classifier '\(name)'.") }
        try ensureNameAttribute(engine: engine, accessRules: accessRules, q)
        return engine.qualifier(withId: q.id) ?? q
    }

    /// New catalogs get the document's "Name" text attribute as their name column (Java adds it
    /// through the project's auto-add attributes).
    public static func ensureNameAttribute(document: RamusDocument, _ q: Qualifier) throws {
        try ensureNameAttribute(engine: document.engine, accessRules: document.accessRules, q)
    }

    public static func ensureNameAttribute(engine e: Engine, accessRules: AccessRules, _ q: Qualifier) throws {
        let fresh = e.qualifier(withId: q.id) ?? q
        if fresh.attributeForName >= 0 && fresh.attributes.contains(where: { $0.id == fresh.attributeForName }) { return }
        let prefs = QualifierPreferencesModel(engine: e, accessRules: accessRules, qualifier: fresh)
        let name: Attribute
        if let a = e.attributes().first(where: { $0.name == "Name" && $0.attributeType.pluginName == "Core"
            && $0.attributeType.typeName == "Text" }) {
            name = a
            prefs.setChecked(a.id, true)
        } else {
            guard let text = e.attributeTypes().first(where: { $0.pluginName == "Core" && $0.typeName == "Text" }),
                  let a = prefs.createAttribute(name: "Name", type: text) else { throw AgentError("Could not create the Name attribute.") }
            name = a
        }
        prefs.attributeForName = name.id
        guard prefs.save() else { throw AgentError("Could not set the name attribute: \(prefs.validate().joined(separator: "; "))") }
    }

    /// Catalogs whose items may own activities (mechanisms/performers): Java's "OUNERS_IDS".
    public static func setOwnerCatalogs(engine e: Engine & Journaled, model: Qualifier, catalogs: [Qualifier]) {
        let dp = IDEF0Models.dataPlugin(model, engine: e)
        let own = !e.isUserTransactionStarted()
        if own { e.startUserTransaction() }
        dp.nDataPlugin.setProperty(DataPluginConstants.propertyOuners,
                                   catalogs.map { GlobalId.create($0.id).description }.joined(separator: " "))
        if own { e.commitUserTransaction() }
    }

    /// Everything the New Project wizard collects, applied to an open document.
    @discardableResult
    public static func createProject(document: RamusDocument, data: NewProjectData) throws -> CreatedModel {
        try createProject(engine: document.engine, accessRules: document.accessRules, data: data)
    }

    @discardableResult
    public static func createProject(engine e: Engine & Journaled, accessRules: AccessRules, data: NewProjectData) throws -> CreatedModel {
        let type: Int
        switch data.diagramType {
        case .dfd: type = DiagramType.dfd
        case .dfds: type = DiagramType.dfds
        case .idef0: type = DiagramType.idef0
        }
        let m = try createModel(engine: e, name: data.modelName, type: type, topActivity: nil,
                                info: ProjectInfo(author: data.author, projectName: data.projectName,
                                                  usedAt: data.usedAt, definition: data.definition))
        var owners: [Qualifier] = []
        for c in data.catalogs {
            let q = try createCatalog(engine: e, accessRules: accessRules, name: c)
            if data.owners.contains(c) { owners.append(q) }
        }
        if !owners.isEmpty { setOwnerCatalogs(engine: e, model: m.qualifier, catalogs: owners) }
        return m
    }
}
