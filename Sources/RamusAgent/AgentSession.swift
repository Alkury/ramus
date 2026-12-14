// Part of Ramus for macOS, GPL-3.0.
// The operations AI agents use to read and build Ramus models without the GUI: documents, IDEF0/DFD
// diagrams (boxes, arrows, decomposition), classifiers, attributes and reports. Everything is
// addressed by stable element ids (or diagram node codes such as "A12"), never by screen pixels.

import Foundation
import RamusAttributes
import RamusCore
import RamusExcel
import RamusIDEF0
import RamusReports
import RamusWorkspace

public final class AgentSession {
    public private(set) var document: RamusDocument?
    public private(set) var url: URL?
    public private(set) var openedWithMissingPlugins = false
    /// Diagram last edited: undo/redo go through its editor.
    private var lastDiagramId: Int?

    public init() { RamusRuntime.registerAll() }

    deinit { document?.close() }

    // MARK: - Documents

    func requireDocument() throws -> RamusDocument {
        guard let d = document else {
            throw AgentError("No model is open. Call open_model (an existing .rsf) or new_model first.")
        }
        return d
    }

    var engine: TransactionalEngine { document!.engine }

    public func open(path: String) throws -> JSONObject {
        let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: u.path) else { throw AgentError("File not found: \(u.path)") }
        close()
        let (doc, missing) = try RamusRuntime.open(u)
        document = doc
        url = u
        openedWithMissingPlugins = missing
        return try info()
    }

    /// New document with one model and its top activity box (A0), like the New Project wizard.
    public func newModel(path: String?, name: String, type: String, topActivity: String?,
                         projectInfo: ModelFactory.ProjectInfo? = nil) throws -> JSONObject {
        close()
        RamusRuntime.registerAll()
        document = try RamusDocument.new()
        url = path.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let m = try createModel(name: name, type: type, topActivity: topActivity, info: projectInfo)
        if url != nil { try document!.save(to: url!) }
        var out = try info()
        out["created_model"] = m
        return out
    }

    public func save(path: String?) throws -> JSONObject {
        let doc = try requireDocument()
        if let path { url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }
        guard let u = url else { throw AgentError("This model has never been saved: pass a path (…/name.rsf).") }
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try doc.save(to: u)
        return ["saved": u.path]
    }

    public func close() {
        document?.close()
        document = nil
        url = nil
        lastDiagramId = nil
        openedWithMissingPlugins = false
    }

    public func info() throws -> JSONObject {
        _ = try requireDocument()
        let qualifiers = engine.qualifiers().filter { !$0.isSystem }
        var out: JSONObject = [
            "path": url?.path ?? NSNull(),
            "models": try listModels(),
            "classifier_count": qualifiers.count - IDEF0Models.models(engine).count,
            "can_undo": engine.canUndo(),
            "can_redo": engine.canRedo(),
        ]
        if openedWithMissingPlugins {
            out["warning"] = "Opened without some plugins this file was made with; their data is preserved on save."
        }
        return out
    }

    // MARK: - Models and the function tree

    static func typeName(_ t: Int) -> String {
        switch t {
        case DiagramType.dfd: "DFD"
        case DiagramType.dfds: "DFDS"
        default: "IDEF0"
        }
    }

    static func diagramType(_ s: String?) throws -> Int {
        switch (s ?? "IDEF0").uppercased() {
        case "IDEF0": DiagramType.idef0
        case "DFD": DiagramType.dfd
        case "DFDS": DiagramType.dfds
        default: throw AgentError("Unknown diagram type '\(s ?? "")': use IDEF0, DFD or DFDS.")
        }
    }

    func models() -> [(Qualifier, NFunction)] {
        IDEF0Models.models(engine).compactMap { q in IDEF0Models.root(q, engine: engine).map { (q, $0) } }
    }

    public func listModels() throws -> [JSONObject] {
        _ = try requireDocument()
        return models().map { q, root in
            var m: JSONObject = ["model_id": q.id, "name": q.name, "context_diagram": root.elementId,
                                 "type": Self.typeName(root.decompositionType)]
            if let a0 = root.childFunctions.first { m["top_activity"] = ["id": a0.elementId, "name": a0.name] }
            return m
        }
    }

    @discardableResult
    public func createModel(name: String, type: String, topActivity: String?, info: ModelFactory.ProjectInfo? = nil) throws -> JSONObject {
        let doc = try requireDocument()
        let t = try Self.diagramType(type)
        let m = try ModelFactory.createModel(engine: doc.engine, name: name, type: t, topActivity: topActivity,
                                             info: info ?? ModelFactory.ProjectInfo())
        lastDiagramId = m.root.elementId
        return ["model_id": m.qualifier.id, "name": name, "context_diagram": m.root.elementId,
                "top_activity": ["id": m.topActivity?.elementId ?? -1, "name": m.topActivity?.name ?? ""], "type": Self.typeName(t)]
    }

    /// All functions with their model.
    func allFunctions() -> [(NFunction, Qualifier)] {
        models().flatMap { q, root in IDEF0Models.allFunctions(root).map { ($0, q) } }
    }

    func function(_ id: Int) -> (NFunction, Qualifier)? { allFunctions().first { $0.0.elementId == id } }

    /// Resolves a diagram reference: a function id, or a node code ("A-0", "A0", "A12"), optionally
    /// scoped to a model (id or name).
    func resolveFunction(_ ref: Any?, model: Any? = nil) throws -> (NFunction, Qualifier) {
        _ = try requireDocument()
        if let id = J.int(ref), let f = function(id) { return f }
        guard let code = J.string(ref)?.trimmingCharacters(in: .whitespaces), !code.isEmpty else {
            throw AgentError("Pass a diagram/box as an id or a node code such as \"A0\" or \"A12\".")
        }
        var candidates = allFunctions()
        if let m = model {
            let mid = J.int(m), mname = J.string(m)
            candidates = candidates.filter { $0.1.id == mid || $0.1.name == mname }
        }
        let wanted = code.uppercased()
        let hits = candidates.filter { FunctionCodes.idef0Kod($0.0).uppercased() == wanted }
        if hits.count == 1 { return hits[0] }
        if hits.count > 1 {
            throw AgentError("'\(code)' exists in several models; pass model (id or name) or use the id. Ids: \(hits.map { $0.0.elementId })")
        }
        if let byName = candidates.first(where: { $0.0.name.caseInsensitiveCompare(code) == .orderedSame }) { return byName }
        throw AgentError("No diagram or box '\(code)'. Use get_tree to list them.")
    }

    public func tree(model: Any?) throws -> [JSONObject] {
        _ = try requireDocument()
        func node(_ f: NFunction) -> JSONObject {
            var n: JSONObject = ["id": f.elementId, "code": FunctionCodes.idef0Kod(f), "name": f.name]
            let kids = f.childFunctions.filter { $0.type < FunctionType.externalReference }
            if !kids.isEmpty {
                n["diagram"] = Self.typeName(f.decompositionType)
                n["children"] = kids.map(node)
            }
            if f.type >= FunctionType.externalReference { n["kind"] = Self.kindName(f.type) }
            return n
        }
        var ms = models()
        if let m = model {
            let mid = J.int(m), mname = J.string(m)
            ms = ms.filter { $0.0.id == mid || $0.0.name == mname }
        }
        return ms.map { q, root in ["model_id": q.id, "model": q.name, "root": node(root)] }
    }

    static func kindName(_ type: Int) -> String {
        switch type {
        case FunctionType.externalReference: "external_entity"
        case FunctionType.dataStore: "data_store"
        case FunctionType.dfdsRole: "role"
        default: "activity"
        }
    }

    // MARK: - Editors

    /// Runs `body` with a headless editor showing the diagram of `diagramId` (the decomposition of
    /// that function). Editors are short-lived: model objects are re-resolved on every call.
    func withEditor<T>(_ diagramId: Int, _ body: (DiagramEditor) throws -> T) throws -> T {
        guard let (f, _) = function(diagramId) else { throw AgentError("No diagram with id \(diagramId).") }
        let e = DiagramEditor(function: f, measurer: CoreTextMeasurer(), headless: true)
        e.onRequest = { _ in }
        lastDiagramId = diagramId
        // A gesture that failed half-way must not leave a user transaction open (it would swallow
        // the next edits and break undo/redo).
        do {
            let r = try body(e)
            if engine.isUserTransactionStarted() { engine.commitUserTransaction() }
            e.close()
            return r
        } catch {
            if engine.isUserTransactionStarted() { engine.rollbackUserTransaction() }
            e.close()
            throw error
        }
    }

    /// The diagram that shows box `boxId` (its parent's decomposition).
    func hostDiagram(ofBox boxId: Int) throws -> Int {
        guard let (f, _) = function(boxId) else { throw AgentError("No box with id \(boxId).") }
        guard let p = f.parent as? NFunction else { throw AgentError("\(boxId) is a model root, not a box.") }
        return p.elementId
    }

    /// The diagram an arrow (sector) is drawn on.
    func hostDiagram(ofArrow arrowId: Int) throws -> Int {
        for (q, _) in models() {
            let dp = IDEF0Models.dataPlugin(q, engine: engine)
            if let s = dp.nDataPlugin.allSectors.first(where: { $0.elementId == arrowId }), let f = s.function {
                return f.elementId
            }
        }
        throw AgentError("No arrow with id \(arrowId).")
    }

    /// The IDEF0 frame fields: author, project, "used at", definition (model-wide) and the status
    /// of one diagram (or all diagrams of the model).
    public func setFrameInfo(model: Any?, diagram: Any?, author: String?, project: String?, usedAt: String?,
                             definition: String?, status: String?) throws -> JSONObject {
        _ = try requireDocument()
        let (f, q): (NFunction, Qualifier)
        if let diagram { (f, q) = try resolveFunction(diagram) }
        else if let m = model ?? models().first.map({ $0.0.id }), let pair = models().first(where: { $0.0.id == J.int(m) || $0.0.name == J.string(m) }) {
            (f, q) = (pair.1, pair.0)
        } else { throw AgentError("No model.") }
        var root = f
        while let p = root.parent as? NFunction { root = p }
        engine.startUserTransaction()
        var po = root.projectOptions
        if let author { po.projectAutor = author }
        if let project { po.projectName = project }
        if let usedAt { po.usedAt = usedAt }
        if let definition { po.definition = definition }
        root.projectOptions = po
        if let status {
            let t = Status.typeOf(status == "recommended" ? "recomended" : status)
            guard t >= 0 else { engine.rollbackUserTransaction(); throw AgentError("status: working, draft, recommended or publication.") }
            let targets = diagram == nil ? IDEF0Models.allFunctions(root) : [f]
            for g in targets { g.status = Status(type: t) }
        }
        engine.commitUserTransaction()
        let kit = DiagramEditor.frameKit(for: f, dataPlugin: IDEF0Models.dataPlugin(q, engine: engine))
        return ["author": kit.author, "project": kit.project, "used_at": kit.usedAt, "status": Status.statusNames[max(0, min(4, kit.statusType))]]
    }

    public func undo() throws -> JSONObject {
        _ = try requireDocument()
        guard engine.canUndo() else { throw AgentError("Nothing to undo.") }
        let d = lastDiagramId ?? models().first?.1.elementId
        if let d, function(d) != nil { try withEditor(d) { $0.undo() } } else { engine.undoUserTransaction() }
        return ["can_undo": engine.canUndo(), "can_redo": engine.canRedo()]
    }

    public func redo() throws -> JSONObject {
        _ = try requireDocument()
        guard engine.canRedo() else { throw AgentError("Nothing to redo.") }
        let d = lastDiagramId ?? models().first?.1.elementId
        if let d, function(d) != nil { try withEditor(d) { $0.redo() } } else { engine.redoUserTransaction() }
        return ["can_undo": engine.canUndo(), "can_redo": engine.canRedo()]
    }
}
