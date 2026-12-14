// Part of Ramus for macOS, GPL-3.0.
// Binds the presentational shell (RamusDesign) to a real document (RamusCore / RamusIDEF0).

import AppKit
import RamusAgent
import RamusAttributes
import RamusCore
import RamusCharts
import RamusDesign
import RamusEval
import RamusExcel
import RamusIDEF0
import RamusNet
import RamusReports
import RamusWorkspace
import SwiftUI

/// Kept for existing call sites; the runtime is shared with ramus-mcp (RamusAgent).
public enum RamusPlugins {
    public static func registerAll() { RamusRuntime.registerAll() }
}

@MainActor
public final class DocumentSession {
    public let model = ShellModel()
    public private(set) var document: RamusDocument?
    /// Connection when working on a shared model on a Ramus server (instead of `document`).
    public private(set) var remote: RamusClient?
    /// The engine of the open model, local or remote.
    public var engine: (Engine & Journaled)? { document?.engine ?? remote?.engine }
    public var accessRules: AccessRules? { document?.accessRules ?? remote?.accessRules }
    public private(set) var url: URL?
    public private(set) var openedWithMissingPlugins = false
    /// Watches the open file: when another program (e.g. an AI agent via ramus-mcp) saves it, the
    /// window reloads so the user sees the change.
    private var fileWatch: DispatchSourceFileSystemObject?
    private var fileStamp: Date?
    var qualifierTree: QualifierTreeModel?
    private var inspector: ElementInspectorModel?
    private var selectionWatch: Timer?
    private var openTable: ElementTableModel?
    private var workspaceObservation: Task<Void, Never>?
    var functions: [String: NFunction] = [:]
    var parents: [String: String] = [:]
    /// Unsaved changes since open/save (journal commits, undo, redo).
    public private(set) var isEdited = false
    private var editTracker: EditTracker?
    /// Editor of the active diagram (one per window, re-attached when the tab changes).
    public let editorHost = DiagramEditorHost()
    private var treeRefresh: DispatchWorkItem?
    /// Diagram units → canvas points.
    private let k: CGFloat = 1.25

    public init() {
        RamusPlugins.registerAll()
        RamusPreferences.apply()
        model.onOpenNode = { [weak self] id in self?.openNode(id) }
        model.onCloseDiagram = { [weak self] id in self?.close(diagram: id) }
        model.onGoToParent = { [weak self] in self?.goToParent() }
        model.onGoToChild = { [weak self] in self?.goToChild() }
        model.onUndo = { [weak self] in self?.undo() }
        model.onRedo = { [weak self] in self?.redo() }
        model.onToolChange = { [weak self] t in self?.editorHost.editor?.tool = Self.editorTool(t) }
        model.diagramContent = { [weak self] scene in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(ActiveDiagramView(session: self, sceneID: scene.id))
        }
        editorHost.onChange = { [weak self] e in self?.editorChanged(e) }
        editorHost.zoomBy = { [weak self] k in
            guard let self else { return }
            self.model.zoom = min(6, max(0.25, self.model.zoom * k))
        }
        editorHost.onActiveDiagramChanged = { [weak self] id in self?.activeDiagramChanged(id) }
        editorHost.onEditBox = { [weak self] id in
            guard let self else { return }
            self.model.showsInspector = true
            self.inspector?.select(element: self.engine?.element(withId: id))
        }
    }

    static func editorTool(_ t: DiagramTool) -> DiagramEditorTool {
        switch t {
        case .cursor: .cursor
        case .function: .function
        case .arrow: .arrow
        case .tilde: .tilde
        case .text: .text
        case .externalReference: .externalReference
        case .dataStore: .dataStore
        case .role: .dfdsRole
        }
    }

    static func paletteTool(_ t: DiagramEditorTool) -> DiagramTool {
        switch t {
        case .cursor: .cursor
        case .function: .function
        case .arrow: .arrow
        case .tilde: .tilde
        case .text: .text
        case .externalReference: .externalReference
        case .dataStore: .dataStore
        case .dfdsRole: .role
        }
    }

    // MARK: Editor

    /// Attaches the editor to the diagram shown in the active tab.
    func activate(_ sceneID: String) {
        guard let f = functions[sceneID] else { return }
        editorHost.attach(f)
        editorHost.editor?.tool = Self.editorTool(model.tool)
        editorHost.editor?.doubleClickRenames = RamusPreferences.doubleClickRenames
    }

    private func editorChanged(_ e: DiagramEditor) {
        refreshUndoState()
        if model.tool != Self.paletteTool(e.tool) { model.tool = Self.paletteTool(e.tool) }
        if let id = e.selection.functionIds.first {
            inspector?.select(element: engine?.element(withId: id))
            model.selection = ["b\(id)"]
        }
        // Names and structure may have changed: refresh the outline (coalesced).
        treeRefresh?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refreshTabs() } }
        treeRefresh = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func refreshTabs() {
        rebuildTrees()
        model.openDiagrams = model.openDiagrams.compactMap { d in functions[d.id].map { tabScene($0, id: d.id) } }
    }

    private func activeDiagramChanged(_ functionId: Int) {
        rebuildTrees()
        let id = "f\(functionId)"
        show(diagramOf: id)
        model.selectedNode = id
    }

    /// Tabs only need the title; the canvas draws from the editor.
    func tabScene(_ f: NFunction, id: String) -> DiagramScene {
        var sheet = DiagramScene.Sheet()
        sheet.node = FunctionCodes.idef0Kod(f)
        sheet.title = f.name
        return DiagramScene(id: id, sheet: sheet)
    }

    // MARK: Open / close

    public func open(_ url: URL) throws {
        closeDocument()
        let doc: RamusDocument
        do {
            doc = try RamusDocument.open(url: url)
        } catch {
            // Models that need plugins this build lacks still open; their extra tables are preserved.
            doc = try RamusDocument.open(url: url, ignoreFileVersion: true)
            openedWithMissingPlugins = true
        }
        attachDocument(doc, url: url)
        showFirstDiagram()
    }

    private func attachDocument(_ doc: RamusDocument, url: URL?) {
        document = doc
        self.url = url
        if let url { watch(url) }
        attachEngine(doc.engine, rules: doc.accessRules,
                     title: url?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled"))
    }

    private func attachEngine(_ engine: Engine & Journaled, rules: AccessRules, title: String) {
        isEdited = false
        model.selectedNode = nil
        model.treeGeneration += 1
        let tracker = EditTracker { [weak self] in
            MainActor.assumeIsolated {
                self?.isEdited = true
                self?.refreshUndoState()
            }
        }
        engine.addJournalListener(tracker)
        editTracker = tracker
        let insp = ElementInspectorModel(engine: engine, accessRules: rules)
        inspector = insp
        model.customInspector = AnyView(ElementInspectorView(model: insp))
        model.documentTitle = title
    }

    private func showFirstDiagram() {
        rebuildTrees()
        model.openDiagrams = []
        model.workspace = .models
        if let first = model.tree[.models]?.first?.children?.first?.id ?? model.tree[.models]?.first?.id {
            model.selectedNode = first
            openNode(first)
        }
        refreshUndoState()
    }

    // MARK: New / save

    /// New document with one model from the wizard.
    public func newDocument(_ data: NewProjectData) throws {
        closeDocument()
        RamusPlugins.registerAll()
        let doc = try RamusDocument.new()
        attachDocument(doc, url: nil)
        try ModelFactory.createProject(document: doc, data: data)
        isEdited = true
        showFirstDiagram()
    }

    /// Adds another model (wizard) to the open document.
    public func addModel(_ data: NewProjectData) throws {
        guard let engine, let rules = accessRules else { return try newDocument(data) }
        let m = try ModelFactory.createProject(engine: engine, accessRules: rules, data: data)
        rebuildTrees()
        let id = "f\(m.root.elementId)"
        model.selectedNode = id
        openNode(id)
    }

    public var hasDocument: Bool { document != nil || remote != nil }
    public var isRemote: Bool { remote != nil }

    /// Rebuilds the sidebar and optionally opens a node.
    public func refreshAndOpen(_ id: String?) {
        qualifierTree?.table.close(); qualifierTree = nil
        rebuildTrees()
        if let id { model.selectedNode = id; openNode(id) }
    }
    public var needsSaveLocation: Bool { url == nil }

    public func save(to newURL: URL? = nil) throws {
        guard let doc = document else { return }
        guard let target = newURL ?? url else { return }
        fileWatch?.cancel()
        try doc.save(to: target)
        url = target
        isEdited = false
        model.documentTitle = target.deletingPathExtension().lastPathComponent
        watch(target)
        RecentFilesModel.shared.note(target)
    }

    public func closeDocument() {
        fileWatch?.cancel(); fileWatch = nil
        editorHost.detach()
        closeTable()
        inspector?.close(); inspector = nil
        model.customInspector = nil
        qualifierTree?.table.close(); qualifierTree = nil
        document?.close()
        document = nil
        remote?.close()
        remote = nil
        model.connectionStatus = nil
    }

    // MARK: Server

    /// Opens the shared model of a Ramus server.
    public func connect(_ client: RamusClient) {
        closeDocument()
        remote = client
        attachEngine(client.engine, rules: client.accessRules, title: "\(client.serverName) — \(client.user.name.isEmpty ? client.user.login : client.user.name)")
        model.connectionStatus = String(localized: "Connected")
        client.onStateChange = { [weak self] state in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch state {
                    case .connected: self?.model.connectionStatus = String(localized: "Connected")
                    case .reconnecting(let n): self?.model.connectionStatus = String(localized: "Reconnecting (\(n))…")
                    case .disconnected: self?.model.connectionStatus = String(localized: "Disconnected")
                    }
                }
            }
        }
        client.onReconnected = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshAndOpen(nil) } } }
        isEdited = false
        showFirstDiagram()
    }

    private func rebuildTrees() {
        guard let engine else { return }
        functions = [:]; parents = [:]
        var modelNodes: [TreeNode] = []
        let modelQualifiers = IDEF0Models.models(engine)
        for q in modelQualifiers {
            guard let root = IDEF0Models.root(q, engine: engine) else { continue }
            modelNodes.append(node(for: root, parent: nil, isRoot: true, title: q.name))
        }
        model.tree[.models] = modelNodes

        model.tree[.reports] = RamusReports.reportQuery(engine).htmlReports().map {
            TreeNode(id: "r\($0.id)", title: $0.name, icon: .workspaceReports)
        }
        model.tree[.charts] = ChartOperations.charts(engine: engine).map {
            TreeNode(id: "c\($0.id)", title: $0.name, icon: .workspaceCharts)
        }
        if let rules = accessRules {
            let lists = ElementListsModel(engine: engine, accessRules: rules)
            model.tree[.elements] = [TreeNode(id: "v", title: String(localized: "Data Versions"), icon: .branchActual)]
                + lists.items.map { TreeNode(id: "p\($0.id)", title: $0.name, icon: .openElementList) }
            lists.close()
        }
        if qualifierTree == nil, let rules = accessRules { qualifierTree = QualifierTreeModel(engine: engine, accessRules: rules) }
        if let qt = qualifierTree {
            qt.table.expandAll()
            model.tree[.classifiers] = Self.nest(qt.table.rows)
        }
    }

    /// Builds a nested tree from the flattened (depth-annotated) outline rows.
    private static func nest(_ rows: [ElementTableRow]) -> [TreeNode] {
        var index = 0
        func level(_ depth: Int) -> [TreeNode] {
            var out: [TreeNode] = []
            while index < rows.count, rows[index].depth >= depth {
                let r = rows[index]
                index += 1
                let kids = index < rows.count && rows[index].depth > r.depth ? level(r.depth + 1) : []
                let title = r.cells.first?.text ?? ""
                // Unnamed rows are the mirror elements of system qualifiers (models, reports,
                // charts); Java's Catalogs tree does not list them either.
                if title.isEmpty { continue }
                out.append(TreeNode(id: "q\(r.elementId ?? -1)", title: title, number: r.code,
                                    icon: kids.isEmpty ? .qualifier : .folder, children: kids.isEmpty ? nil : kids))
            }
            return out
        }
        return level(rows.first?.depth ?? 0)
    }

    private func node(for f: NFunction, parent: String?, isRoot: Bool, title: String? = nil) -> TreeNode {
        let id = "f\(f.elementId)"
        functions[id] = f
        if let parent { parents[id] = parent }
        let kids = f.childFunctions
        return TreeNode(id: id, title: title ?? f.name, number: FunctionCodes.idef0Kod(f),
                        icon: isRoot ? .idef0Model : .functionBox,
                        children: kids.isEmpty ? nil : kids.map { node(for: $0, parent: id, isRoot: false) })
    }

    // MARK: Live reload

    private static func stamp(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func watch(_ url: URL) {
        fileWatch?.cancel()
        fileStamp = Self.stamp(url)
        let fd = Darwin.open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .attrib],
                                                            queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.fileChanged() }
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        fileWatch = src
    }

    private func fileChanged() {
        guard let url else { return }
        // Saves replace the file: re-arm on the new inode, and reload only when the content date moved
        // and this window has no unsaved edits of its own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let now = Self.stamp(url), now != self.fileStamp else {
                    self?.watch(url); return
                }
                if self.isEdited { self.watch(url); return }
                let reopen = self.model.activeDiagramID
                try? self.open(url)
                if let reopen, self.functions[reopen] != nil { self.show(diagramOf: reopen); self.activate(reopen) }
            }
        }
    }

    // MARK: Navigation

    /// Selecting a function shows the diagram it is drawn on (its parent's decomposition) with the
    /// box selected; selecting a model root shows the context diagram.
    private func openNode(_ id: String) {
        if id.hasPrefix("q") { openClassifier(elementId: Int(id.dropFirst()) ?? -1); return }
        if id == "v", let engine {
            closeTable()
            model.customDetailTitle = String(localized: "Data Versions")
            let b = BranchesModel(engine: engine)
            b.onBranchActivated = { [weak self] _ in self?.reloadAfterJournal() }
            model.customDetail = AnyView(BranchesView(model: b))
            return
        }
        if id.hasPrefix("p"), let engine, let rules = accessRules, let a = engine.attribute(withId: Int(id.dropFirst()) ?? -1) {
            closeTable()
            model.customDetailTitle = a.name
            model.customDetail = AnyView(ProjectionMatrixView(model: ElementListModel(engine: engine, accessRules: rules, attribute: a)))
            return
        }
        if id.hasPrefix("r") || id.hasPrefix("c"), let engine,
           let el = engine.element(withId: Int(id.dropFirst()) ?? -1) {
            closeTable()
            model.customDetailTitle = el.name
            model.customDetail = id.hasPrefix("r") ? AnyView(ReportView(engine: engine, report: el))
                                                   : AnyView(ChartDetailView(engine: engine, chart: el))
            return
        }
        closeTable()
        guard let f = functions[id] else { return }
        let host = f.isHaveRealChilds || parents[id] == nil ? id : (parents[id] ?? id)
        show(diagramOf: host)
        activate(host)
        if host != id { editorHost.editor?.select(functionId: f.elementId) }
        model.selection = host == id ? [] : ["b\(f.elementId)"]
        updateInspector(for: f)
    }

    private func openClassifier(elementId: Int) {
        guard let engine, let rules = accessRules, let q = qualifierTree?.qualifier(forElement: elementId) else { return }
        closeTable()
        let table = ElementTableModel(engine: engine, accessRules: rules, qualifier: q)
        table.expandAll()
        openTable = table
        selectionWatch?.invalidate()
        var last: Int?
        selectionWatch = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self, weak table] _ in
            MainActor.assumeIsolated {
                guard let self, let table else { return }
                let id = table.selectedElementIds.first
                if id != last {
                    last = id
                    self.inspector?.select(element: id.flatMap { self.engine?.element(withId: $0) })
                }
            }
        }
        model.customDetailTitle = q.name
        model.customDetail = AnyView(ClassifierTableView(model: table))
    }

    /// Exports the classifier shown in the window to Excel (or says what to open first).
    public func exportOpenClassifierToExcel() {
        guard let t = openTable, let e = engine else {
            let a = NSAlert(); a.messageText = String(localized: "Open a catalog to export it to Excel."); a.runModal(); return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "xlsx") ?? .data]
        panel.nameFieldStringValue = t.qualifier.name + ".xlsx"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let written = try? ExcelQualifierIO.export(qualifier: t.qualifier, engine: e, rowSet: t.rowSet, to: url) {
            NSWorkspace.shared.activateFileViewerSelecting([written])
        }
    }

    private func closeTable() {
        selectionWatch?.invalidate(); selectionWatch = nil
        openTable?.saveSettings()
        openTable?.close()
        openTable = nil
        model.customDetail = nil
    }

    private func show(diagramOf id: String) {
        guard let f = functions[id] else { return }
        let scene = tabScene(f, id: id)
        if let i = model.openDiagrams.firstIndex(where: { $0.id == id }) {
            model.openDiagrams[i] = scene
        } else {
            model.openDiagrams.append(scene)
        }
        model.activeDiagramID = id
    }

    private func close(diagram id: String) {
        if let fid = Int(id.dropFirst()) { editorHost.close(functionId: fid) }
        model.openDiagrams.removeAll { $0.id == id }
        if model.activeDiagramID == id { model.activeDiagramID = model.openDiagrams.last?.id }
    }

    private func goToParent() { editorHost.editor?.up() }

    /// Opens the selected box's diagram, or asks for a decomposition template when it has none.
    /// With no box selected, the box picked in the sidebar is used when it is on this diagram;
    /// otherwise a hint says what to do instead of the button doing nothing.
    private func goToChild() {
        guard let e = editorHost.editor else { return }
        if e.selection.functionIds.isEmpty && e.function.realChildCount != 1 {
            if let sel = model.selectedNode, let f = functions[sel],
               (f.parent as? NFunction)?.elementId == e.function.elementId {
                e.select(functionId: f.elementId)
            } else {
                editorHost.message = String(localized: "Select a box on the diagram, then press Decompose to go down into it.")
                return
            }
        }
        e.down()
    }

    // MARK: Undo

    private func undo() {
        if let e = editorHost.editor { e.undo() } else if let e = engine, e.canUndo() { e.undoUserTransaction() }
        reloadAfterJournal()
    }

    private func redo() {
        if let e = editorHost.editor { e.redo() } else if let e = engine, e.canRedo() { e.redoUserTransaction() }
        reloadAfterJournal()
    }

    func reloadAfterJournal() {
        refreshTabs()
        // The data plugin was rebuilt: re-attach to fresh model objects.
        if let id = model.activeDiagramID, let f = functions[id] {
            editorHost.detach()
            editorHost.attach(f)
        }
        refreshUndoState()
    }

    private func refreshUndoState() {
        model.canUndo = engine?.canUndo() ?? false
        model.canRedo = engine?.canRedo() ?? false
    }

    // MARK: Scene building

    func makeScene(_ f: NFunction, id: String) -> DiagramScene {
        let snap = IDEF0Models.diagram(f)
        let m = snap.metrics
        func pt(_ p: FloatPoint) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
        func rect(_ r: FRectangle) -> CGRect { CGRect(x: r.x * k, y: r.y * k, width: r.width * k, height: r.height * k) }
        func color(_ c: RGBA?, default d: Color) -> Color {
            guard let c else { return d }
            let v = c.components
            return Color(red: v.r, green: v.g, blue: v.b, opacity: v.a)
        }
        /// Black is the legacy default for lines and text; follow the appearance instead.
        func ink(_ c: RGBA?) -> Color {
            guard let c, !(c.red == 0 && c.green == 0 && c.blue == 0) else { return .primary }
            // Keep the model's hue, but lift very dark inks (e.g. pure blue) so they stay
            // legible on the dark canvas.
            let v = c.components
            let lum = 0.2126 * v.r + 0.7152 * v.g + 0.0722 * v.b
            let t = lum < 0.4 ? (0.4 - lum) * 1.4 : 0
            return Color(light: NSColor(red: v.r, green: v.g, blue: v.b, alpha: v.a),
                         dark: NSColor(red: v.r + (1 - v.r) * t, green: v.g + (1 - v.g) * t,
                                       blue: v.b + (1 - v.b) * t, alpha: v.a))
        }
        // (FontSpec is not named here: RamusWorkspace declares a type of the same name.)
        func font(size: Int?, bold: Bool?, italic: Bool?, fallback: CGFloat) -> Font {
            var f = Font.system(size: CGFloat(size ?? Int(fallback)) * k * 0.84)
            if bold == true { f = f.bold() }
            if italic == true { f = f.italic() }
            return f
        }

        var sheet = DiagramScene.Sheet()
        sheet.node = snap.code
        sheet.title = f.name
        sheet.context = parents[id] == nil ? "TOP" : ""

        let boxes = snap.boxes.map { b in
            DiagramScene.Box(id: "b\(b.function.elementId)", frame: rect(b.bounds), title: b.name, nodeNumber: b.code,
                             fill: color(b.background, default: .white), textColor: color(b.foreground, default: .black),
                             font: font(size: b.font?.size, bold: b.font?.isBold, italic: b.font?.isItalic, fallback: 10), hasChildren: b.isDecomposed)
        }
        var arrows: [DiagramScene.Arrow] = []
        var labels: [DiagramScene.Label] = []
        for (i, a) in snap.arrows.enumerated() {
            var width: CGFloat = 1.2
            var dash: [CGFloat] = []
            if case let .basic(w, _, _, _, d, _) = a.stroke {
                width = max(1, CGFloat(w) * 1.1)
                dash = (d ?? []).map { CGFloat($0) * k }
            }
            arrows.append(.init(id: "a\(i)", points: a.points.map(pt), color: ink(a.color), width: width, dash: dash,
                                end: a.endArrowHead == nil ? .none : .arrow))
            if let l = a.label, !a.labelText.isEmpty {
                let frame = rect(l.bounds)
                var tilde: [CGPoint] = []
                if a.showTilda {
                    let t = pt(a.tildaPoint)
                    let anchor = CGPoint(x: min(max(t.x, frame.minX), frame.maxX), y: min(max(t.y, frame.minY), frame.maxY))
                    let mid = CGPoint(x: (anchor.x + t.x) / 2, y: (anchor.y + t.y) / 2)
                    let dx = t.x - anchor.x, dy = t.y - anchor.y
                    let len = max(1, hypot(dx, dy)), nx = -dy / len * 5, ny = dx / len * 5
                    tilde = [anchor, CGPoint(x: mid.x + nx, y: mid.y + ny), CGPoint(x: mid.x - nx, y: mid.y - ny), t]
                }
                labels.append(.init(id: "l\(i)", frame: frame, text: a.labelText, color: ink(a.color),
                                    font: font(size: a.font.size, bold: a.font.isBold, italic: a.font.isItalic, fallback: 12), tilde: tilde))
            }
        }
        for (i, t) in snap.texts.enumerated() {
            labels.append(.init(id: "t\(i)", frame: rect(t.bounds), text: t.text, color: ink(t.color),
                                font: font(size: t.font?.size, bold: t.font?.isBold, italic: t.font?.isItalic, fallback: 12)))
        }
        return DiagramScene(id: id, size: CGSize(width: m.clientWidth * k, height: m.clientHeight * k),
                            sheet: sheet, boxes: boxes, arrows: arrows, labels: labels)
    }

    private func updateInspector(for f: NFunction) {
        inspector?.select(element: engine?.element(withId: f.elementId))
        model.inspectorTitle = f.name
        model.inspectorFields = [
            .init(id: "name", title: "Name", value: .text(f.name)),
            .init(id: "node", title: "Node", value: .text(FunctionCodes.idef0Kod(f))),
        ]
        if let bg = f.background {
            let v = bg.components
            model.inspectorFields.append(.init(id: "bg", title: "Background Color",
                                               value: .color(Color(red: v.r, green: v.g, blue: v.b))))
        }
        if let fg = f.foreground {
            let v = fg.components
            model.inspectorFields.append(.init(id: "fg", title: "Foreground Color",
                                               value: .color(Color(red: v.r, green: v.g, blue: v.b))))
        }
        if let font = f.font {
            model.inspectorFields.append(.init(id: "font", title: "Font", value: .font(font.description)))
        }
        model.description = ""
    }
}

// MARK: - App scene content

public struct RamusRootView: View {
    @State private var session = DocumentSessionBox()
    @State private var error: String?
    @State private var wizard: WizardPurpose?
    @State private var projectSettings: ProjectPreferencesModel?
    @State private var attributes: AttributeListModel?
    @State private var projection: ElementListPreferencesModel?
    @State private var newCatalog = false
    @State private var serverSheet: ServerSheet?
    @State private var classicPreview = false
    @State private var catalogPick: CatalogPick?

    struct CatalogPick: Identifiable {
        let mode: CatalogPickSheet.Mode
        let catalogs: [Qualifier]
        let source: RamusDocument?
        let id = UUID()
    }

    enum ServerSheet: String, Identifiable { case connect, users, log, password, share; var id: String { rawValue } }
    @State private var catalogName = ""
    private let initialURL: URL?

    enum WizardPurpose: String, Identifiable { case newDocument, addModel; var id: String { rawValue } }

    public init(initialURL: URL? = nil) { self.initialURL = initialURL }

    public var body: some View {
        RamusShellView(model: session.value.model)
            .tint(RamusTheme.Palette.accent)
            .frame(minWidth: 1100, minHeight: 720)
            .onAppear {
                session.value.model.onAdd = { addInCurrentWorkspace() }
                session.value.model.onClassicPreview = { classicPreview = true }
                session.value.model.onShare = { what in
                    let s = session.value
                    switch what {
                    case "print": DiagramPrinting.print(s, scope: .activeDiagram)
                    case "pdf": DiagramPrinting.exportPDF(s, scope: .wholeModel)
                    case "svg": DiagramPrinting.exportSVG(s)
                    default: s.exportOpenClassifierToExcel()
                    }
                }
                if let initialURL { open(initialURL) }
            }
            .onOpenURL { open($0) }
            .focusedSceneValue(\.ramusActions, actions)
            .sheet(item: $wizard) { purpose in
                NewModelWizard { data in
                    do {
                        if purpose == .newDocument { try session.value.newDocument(data) } else { try session.value.addModel(data) }
                    } catch { self.error = String(describing: error) }
                }
            }
            .sheet(item: Binding(get: { projectSettings.map(IdentifiedBox.init) }, set: { projectSettings = $0?.value })) { box in
                ProjectSettingsSheet(model: box.value)
            }
            .sheet(item: Binding(get: { attributes.map(IdentifiedBox.init) }, set: { attributes = $0?.value })) { box in
                AttributesSheet(model: box.value)
            }
            .sheet(item: Binding(get: { projection.map(IdentifiedBox.init) }, set: { projection = $0?.value })) { box in
                ProjectionPreferencesSheet(model: box.value) { id in session.value.refreshAndOpen("p\(id)") }
            }
            .sheet(isPresented: $classicPreview) { ClassicPreview(session: session.value) }
            .sheet(item: $catalogPick, onDismiss: { }) { pick in
                CatalogPickSheet(mode: pick.mode, catalogs: pick.catalogs) { chosen, update in
                    transferCatalogs(pick, chosen, update)
                }
            }
            .sheet(item: $serverSheet) { which in
                let s = session.value
                switch which {
                case .connect: ConnectSheet { client in s.connect(client) }
                case .share: ShareModelSheet()
                case .users:
                    if let c = s.remote {
                        UsersSheet(client: c, catalogs: (s.engine?.qualifiers() ?? []).filter { !$0.isSystem })
                    }
                case .log: if let c = s.remote { ChangeLogSheet(client: c) }
                case .password: if let c = s.remote { ChangePasswordSheet(client: c) }
                }
            }
            .alert("New Catalog", isPresented: $newCatalog) {
                TextField("Name", text: $catalogName)
                Button("Create") {
                    if let e = session.value.engine, let r = session.value.accessRules, !catalogName.isEmpty {
                        _ = try? ModelFactory.createCatalog(engine: e, accessRules: r, name: catalogName)
                        catalogName = ""
                        session.value.refreshAndOpen(nil)
                    }
                }
                Button("Cancel", role: .cancel) { catalogName = "" }
            }
            .alert("Ramus", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }

    /// The sidebar "+" adds what the current workspace lists.
    private func addInCurrentWorkspace() {
        let s = session.value
        guard s.hasDocument, let e = s.engine else { wizard = .newDocument; return }
        switch s.model.workspace {
        case .models: wizard = .addModel
        case .classifiers: newCatalog = true
        case .elements:
            if let r = s.accessRules { projection = ElementListsModel(engine: e, accessRules: r).preferences() }
        default: wizard = .addModel
        }
    }

    var actions: RamusActions {
        RamusActions(
            newDocument: { if confirmDiscard() { wizard = .newDocument } },
            addModel: { wizard = session.value.hasDocument ? .addModel : .newDocument },
            open: { if confirmDiscard() { openPanel() } },
            openRecent: { url in if confirmDiscard() { open(url) } },
            save: { _ = save(as: false) },
            saveAs: { _ = save(as: true) },
            catalogs: { export in catalogsCommand(export) },
            projectSettings: {
                if let e = session.value.engine { projectSettings = ProjectPreferencesModel(engine: e) }
            },
            attributes: {
                if let e = session.value.engine { attributes = AttributeListModel(engine: e) }
            },
            server: { which in
                if which == .connect, !confirmDiscard() { return }
                if which == .disconnect { session.value.closeDocument(); return }
                serverSheet = ServerSheet(rawValue: which.rawValue)
            },
            isRemote: session.value.isRemote,
            isAdmin: session.value.remote?.user.isAdmin ?? false,
            hasDiagram: session.value.model.activeDiagramID != nil && session.value.model.customDetail == nil,
            print: { scope in DiagramPrinting.print(session.value, scope: scope) },
            export: { cmd in
                switch cmd {
                case .pdfActive: DiagramPrinting.exportPDF(session.value, scope: .activeDiagram)
                case .pdfAll: DiagramPrinting.exportPDF(session.value, scope: .wholeModel)
                case .svg: DiagramPrinting.exportSVG(session.value)
                }
            },
            hasDocument: session.value.hasDocument,
            session: session.value)
    }

    private func catalogsCommand(_ export: Bool) {
        let s = session.value
        guard let e = s.engine else { return }
        if export {
            let models = Set(IDEF0Models.models(e).map(\.id))
            catalogPick = CatalogPick(mode: .export, catalogs: e.qualifiers().filter { !$0.isSystem && !models.contains($0.id) }, source: nil)
        } else {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.init(filenameExtension: "rsf") ?? .data]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                let (doc, list) = try CatalogTransfer.catalogs(in: url)
                catalogPick = CatalogPick(mode: .import, catalogs: list, source: doc)
            } catch { self.error = String(describing: error) }
        }
    }

    private func transferCatalogs(_ pick: CatalogPick, _ chosen: [Qualifier], _ update: Bool) {
        let s = session.value
        guard let e = s.engine, let rules = s.accessRules else { return }
        do {
            switch pick.mode {
            case .export:
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.init(filenameExtension: "rsf") ?? .data]
                panel.nameFieldStringValue = String(localized: "Catalogs") + ".rsf"
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try CatalogTransfer.export(chosen, from: e, to: url)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            case .import:
                guard let src = pick.source else { return }
                defer { src.close() }
                try CatalogTransfer.copy(chosen, from: src.engine, to: e, rules: rules, options: .init(updateExisting: update))
                s.refreshAndOpen(nil)
            }
        } catch { self.error = String(describing: error) }
    }

    /// Asks to save unsaved changes; false = the user cancelled.
    private func confirmDiscard() -> Bool {
        guard session.value.isEdited, !session.value.isRemote else { return true }
        let a = NSAlert()
        a.messageText = String(localized: "Save changes to “\(session.value.model.documentTitle)”?")
        a.informativeText = String(localized: "Your changes will be lost if you don’t save them.")
        a.addButton(withTitle: String(localized: "Save"))
        a.addButton(withTitle: String(localized: "Cancel"))
        a.addButton(withTitle: String(localized: "Don’t Save"))
        switch a.runModal() {
        case .alertFirstButtonReturn: return save(as: false)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    @discardableResult
    private func save(as asNew: Bool) -> Bool {
        let s = session.value
        guard s.hasDocument, !s.isRemote else { return true }   // the server saves shared models itself
        var target: URL?
        if asNew || s.needsSaveLocation {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.init(filenameExtension: "rsf") ?? .data]
            panel.nameFieldStringValue = s.model.documentTitle + ".rsf"
            guard panel.runModal() == .OK, let u = panel.url else { return false }
            target = u
        }
        do { try s.save(to: target); return true } catch { self.error = String(describing: error); return false }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "rsf") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    private func open(_ url: URL) {
        do {
            try session.value.open(url)
            RecentFilesModel.shared.note(url)
        } catch { self.error = String(describing: error) }
    }
}

@MainActor final class DocumentSessionBox { let value = DocumentSession() }

/// Identifiable wrapper for presenting a reference model in a sheet.
struct IdentifiedBox<T: AnyObject>: Identifiable {
    let value: T
    var id: ObjectIdentifier { ObjectIdentifier(value) }
}

/// Marks the document edited on every journal commit, undo or redo.
final class EditTracker: JournalListener {
    let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func afterStore(_ event: JournalEvent) { changed() }
    func afterUndo(_ event: JournalEvent) { changed() }
    func afterRedo(_ event: JournalEvent) { changed() }
}

/// The editable canvas for the active tab; attaches the session's editor when the tab changes.
struct ActiveDiagramView: View {
    let session: DocumentSession
    let sceneID: String

    var body: some View {
        EditableDiagramView(host: session.editorHost, zoom: session.model.zoom, showsGrid: session.model.showsGrid)
            .onChange(of: sceneID, initial: true) { _, id in session.activate(id) }
    }
}

/// Menu commands of the focused window.
public struct RamusActions {
    let newDocument: () -> Void
    let addModel: () -> Void
    let open: () -> Void
    let openRecent: (URL) -> Void
    let save: () -> Void
    let saveAs: () -> Void
    let catalogs: (Bool) -> Void
    let projectSettings: () -> Void
    let attributes: () -> Void
    let server: (ServerCommand) -> Void
    let isRemote: Bool
    let isAdmin: Bool
    let hasDiagram: Bool
    let print: (DocumentSession.PrintScope) -> Void
    let export: (ExportCommand) -> Void

    public enum ExportCommand { case pdfActive, pdfAll, svg }
    let hasDocument: Bool

    public enum ServerCommand: String { case connect, disconnect, users, log, password, share }
    let session: DocumentSession
}

public struct RamusActionsKey: FocusedValueKey { public typealias Value = RamusActions }
public extension FocusedValues {
    var ramusActions: RamusActions? {
        get { self[RamusActionsKey.self] }
        set { self[RamusActionsKey.self] = newValue }
    }
}

public struct RamusCommands: Commands {
    @FocusedValue(\.ramusActions) private var actions
    public init() {}
    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Model…") { actions?.newDocument() }.keyboardShortcut("n")
            Button("Add Model to Document…") { actions?.addModel() }.keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(actions?.hasDocument != true)
            Button("Open…") { actions?.open() }.keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(RecentFilesModel.shared.urls, id: \.self) { u in
                    Button(u.deletingPathExtension().lastPathComponent) { actions?.openRecent(u) }
                }
                if !RecentFilesModel.shared.urls.isEmpty {
                    Divider()
                    Button("Clear Menu") { RecentFilesModel.shared.clear() }
                }
            }
        }
        CommandGroup(after: .appSettings) {
            Button("Project Settings…") { actions?.projectSettings() }.keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(actions?.hasDocument != true)
            Button("Attributes…") { actions?.attributes() }.keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(actions?.hasDocument != true)
        }
        CommandMenu("Server") {
            Button("Connect to Server…") { actions?.server(.connect) }.keyboardShortcut("k")
            Button("Disconnect") { actions?.server(.disconnect) }.disabled(actions?.isRemote != true)
            Divider()
            Button("Users and Rights…") { actions?.server(.users) }.disabled(actions?.isAdmin != true)
            Button("Change Log…") { actions?.server(.log) }.disabled(actions?.isRemote != true)
            Button("Change Password…") { actions?.server(.password) }.disabled(actions?.isRemote != true)
            Divider()
            Button("Share a Model from This Mac…") { actions?.server(.share) }
        }
        CommandGroup(replacing: .printItem) {
            Button("Print Diagram…") { actions?.print(.activeDiagram) }.keyboardShortcut("p")
                .disabled(actions?.hasDiagram != true)
            Button("Print All Diagrams…") { actions?.print(.wholeModel) }.keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(actions?.hasDiagram != true)
        }
        CommandGroup(after: .importExport) {
            Button("Import Catalogs…") { actions?.catalogs(false) }.disabled(actions?.hasDocument != true)
            Button("Export Catalogs…") { actions?.catalogs(true) }.disabled(actions?.hasDocument != true)
            Divider()
            Button("Export Diagram as PDF…") { actions?.export(.pdfActive) }.disabled(actions?.hasDiagram != true)
            Button("Export All Diagrams as PDF…") { actions?.export(.pdfAll) }.disabled(actions?.hasDiagram != true)
            Button("Export Diagram as SVG…") { actions?.export(.svg) }.disabled(actions?.hasDiagram != true)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { actions?.save() }.keyboardShortcut("s").disabled(actions?.hasDocument != true)
            Button("Save As…") { actions?.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(actions?.hasDocument != true)
        }
    }
}

// MARK: - Offscreen rendering (smoke tests, thumbnails, export)

public extension DocumentSession {
    /// Renders every diagram of the opened document to PNG files; returns the written file names.
    func renderAllDiagrams(to dir: URL, dark: Bool = false) throws -> [String] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var written: [String] = []
        for (id, f) in functions.sorted(by: { $0.key < $1.key }) where f.isHaveRealChilds || parents[id] == nil {
            let scene = makeScene(f, id: id)
            let view = DiagramCanvas(scene: scene).padding(24)
                .background(dark ? Color(white: 0.14) : Color(white: 0.93))
                .environment(\.colorScheme, dark ? .dark : .light)
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let cg = r.cgImage,
                  let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
            let name = "\(scene.sheet.node)-\(id).png"
            try data.write(to: dir.appendingPathComponent(name))
            written.append("\(name): \(scene.boxes.count) boxes, \(scene.arrows.count) arrows, \(scene.labels.count) labels")
        }
        return written
    }
}

public extension DocumentSession {
    /// Text dump of the classifier tree and the first rows of each classifier table (smoke test).
    func dumpClassifiers(maxRows: Int = 4) -> [String] {
        var out: [String] = []
        func walk(_ nodes: [TreeNode], _ depth: Int) {
            for n in nodes {
                out.append(String(repeating: "  ", count: depth) + "\(n.number) \(n.title)")
                if n.children == nil, let engine, let rules = accessRules, let id = Int(n.id.dropFirst()),
                   let q = qualifierTree?.qualifier(forElement: id) {
                    let t = ElementTableModel(engine: engine, accessRules: rules, qualifier: q)
                    t.expandAll()
                    out.append(String(repeating: "  ", count: depth + 1) + "[\(t.rows.count) rows; columns: \(t.columns.map(\.title).joined(separator: " | "))]")
                    for r in t.rows.prefix(maxRows) {
                        out.append(String(repeating: "  ", count: depth + 2 + r.depth) + "\(r.code) " + r.cells.map(\.text).joined(separator: " | "))
                    }
                    t.close()
                }
                walk(n.children ?? [], depth + 1)
            }
        }
        walk(model.tree[.classifiers] ?? [], 0)
        return out
    }
}

public extension DocumentSession {
    /// Renders the interactive canvas's page (DiagramPage) of every diagram to PNG — the same
    /// drawing the window shows, for smoke tests and thumbnails.
    func renderEditorPages(to dir: URL, dark: Bool) throws -> [String] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [String] = []
        for (id, f) in functions.sorted(by: { $0.key < $1.key }) where f.isHaveRealChilds || parents[id] == nil {
            let e = DiagramEditor(function: f, measurer: CoreTextMeasurer(), headless: true)
            defer { e.close() }
            let page = CGSize(width: e.clientWidth, height: e.metrics.topPart + e.clientHeight + e.metrics.bottomPart)
            let view = DiagramPage(model: e.renderModel, kit: e.frameKit, top: e.metrics.topPart, bottom: e.metrics.bottomPart,
                                   showsGrid: false)
                .frame(width: page.width, height: page.height)
                .background(RamusTheme.Palette.canvas)
                .environment(\.colorScheme, dark ? .dark : .light)
                .tint(RamusTheme.Palette.accent)
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let cg = r.cgImage, let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
            let name = "\(FunctionCodes.idef0Kod(f))-editor\(dark ? "-dark" : "").png"
            try data.write(to: dir.appendingPathComponent(name))
            out.append(name)
        }
        return out
    }
}
