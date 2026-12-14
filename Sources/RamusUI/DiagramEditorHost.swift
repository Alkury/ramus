// Part of Ramus for macOS, GPL-3.0.
// Bridges the toolkit-neutral DiagramEditor (RamusIDEF0.Visual) to the window: owns the editor of
// the active diagram, turns its requests into native UI (rename field, decomposition sheet,
// messages, context menus) and publishes changes to SwiftUI.

import AppKit
import RamusCore
import RamusDesign
import RamusIDEF0
import SwiftUI

@MainActor
@Observable
public final class DiagramEditorHost {
    @ObservationIgnored public private(set) var editor: DiagramEditor?
    /// Bumped on every editor change; views read it to redraw.
    public private(set) var revision = 0

    // UI requests
    public var renameRequest: RenameRequest?
    public var decomposeFunctionId: Int?
    public var message: String?
    public var arrowOptionsFor: Int?

    @ObservationIgnored var onChange: (DiagramEditor) -> Void = { _ in }
    @ObservationIgnored var onActiveDiagramChanged: (Int) -> Void = { _ in }
    @ObservationIgnored var onEditBox: (Int) -> Void = { _ in }
    /// Multiplies the canvas zoom (pinch on the trackpad, ⌘-scroll).
    @ObservationIgnored var zoomBy: (CGFloat) -> Void = { _ in }

    public struct RenameRequest: Identifiable {
        public let id = UUID()
        public let target: EditTarget
        public var text: String
        public let title: String
    }

    public init() {}

    var functionId: Int? { editor?.functionId }

    /// One live editor per open tab, so an arrow started on one diagram can be finished on another
    /// (Java's CurrentMovingArea).
    @ObservationIgnored private var editors: [Int: DiagramEditor] = [:]

    func attach(_ function: NFunction) {
        if editor?.functionId == function.elementId { return }
        if let cached = editors[function.elementId] {
            editor = cached
            revision += 1
            return
        }
        let e = DiagramEditor(function: function, measurer: CoreTextMeasurer())
        e.onChange = { [weak self] e in
            MainActor.assumeIsolated {
                self?.revision += 1
                self?.onChange(e)
            }
        }
        e.onRequest = { [weak self] r in MainActor.assumeIsolated { self?.handle([r]) } }
        editor = e
        editors[function.elementId] = e
        revision += 1
    }

    func detach() {
        for e in editors.values { e.close() }
        editors = [:]
        editor = nil
    }

    /// Closes the editor of a tab that was closed.
    func close(functionId: Int) {
        if let e = editors.removeValue(forKey: functionId) {
            if editor === e { editor = nil }
            e.close()
        }
    }

    // MARK: Levels

    private func confirm(_ textKey: String) -> Bool {
        let a = NSAlert()
        a.messageText = LevelEditingStrings.string("warning")
        a.informativeText = LevelEditingStrings.string(textKey)
        a.addButton(withTitle: String(localized: "Continue"))
        a.addButton(withTitle: String(localized: "Cancel"))
        return a.runModal() == .alertFirstButtonReturn
    }

    func addLevel(_ id: Int) {
        guard let e = editor, confirm("MovingArea.addingLevelWarning") else { return }
        do { try e.addLevel(functionId: id) } catch let err as LevelEditError { message = err.localizedMessage } catch { message = "\(error)" }
    }

    func removeLevel(_ id: Int) {
        guard let e = editor else { return }
        if let p = e.removeLevelProblem(functionId: id) { message = p.localizedMessage; return }
        guard confirm("MovingArea.removingLevelWarning") else { return }
        do { try e.removeLevel(functionId: id) } catch let err as LevelEditError { message = err.localizedMessage } catch { message = "\(error)" }
    }

    // MARK: Requests

    func handle(_ requests: [EditorRequest]) {
        guard let e = editor else { return }
        for r in requests {
            switch r {
            case .rename(let t):
                renameRequest = makeRename(t, e)
            case .editDialog(let t):
                switch t {
                case .box(let id), .dfdObject(let id), .dfdsRole(let id): onEditBox(id)
                case .arrow(let id): arrowOptionsFor = id
                default: renameRequest = makeRename(t, e)
                }
            case .chooseDecompositionTemplate(let id):
                decomposeFunctionId = id
            case .message(let key):
                message = Self.messages[key] ?? key
            case .activeDiagramChanged(let id):
                onActiveDiagramChanged(id)
            case .contextMenu:
                break // shown by the interaction layer, which has the screen location
            }
        }
    }

    static let messages = [
        "you_can_not_add_more_then_one_f": String(localized: "The context diagram holds exactly one activity box. Decompose it to add more."),
    ]

    func makeRename(_ t: EditTarget, _ e: DiagramEditor) -> RenameRequest? {
        switch t {
        case .box(let id), .dfdObject(let id), .dfdsRole(let id):
            return RenameRequest(target: t, text: e.findFunction(id)?.name ?? "", title: String(localized: "Rename Activity"))
        case .arrow(let id):
            let name = e.renderModel.labels.first { $0.sectorId == id }?.text.text ?? ""
            return RenameRequest(target: t, text: name, title: String(localized: "Arrow Name"))
        case .text(let i):
            let text = e.renderModel.texts.first { $0.index == i }?.text.text ?? ""
            return RenameRequest(target: t, text: text, title: String(localized: "Text"))
        }
    }

    func applyRename(_ r: RenameRequest) {
        guard let e = editor else { return }
        switch r.target {
        case .box(let id), .dfdObject(let id), .dfdsRole(let id): e.rename(functionId: id, to: r.text)
        case .arrow(let id): e.setArrowName(sectorId: id, r.text)
        case .text(let i): e.setText(index: i, text: r.text)
        }
    }

    // MARK: Context menus

    func menu(for target: ContextMenuTarget) -> NSMenu {
        let m = NSMenu()
        func item(_ title: String, _ icon: RamusIcon? = nil, _ action: @escaping () -> Void) {
            let i = ClosureMenuItem(title: title, action: action)
            if let icon, let name = icon.systemName { i.image = NSImage(systemSymbolName: name, accessibilityDescription: nil) }
            m.addItem(i)
        }
        guard let e = editor else { return m }
        switch target {
        case .box(let id), .dfdObject(let id), .dfdsRole(let id):
            item(String(localized: "Rename…"), .edit) { [weak self] in self?.handle([.rename(.box(functionId: id))]) }
            item(String(localized: "Edit Attributes"), .preferences) { [weak self] in self?.onEditBox(id) }
            if case .box = target {
                item(String(localized: "Open Decomposition"), .goToChild) { [weak self] in
                    guard let self, let e = self.editor else { return }
                    e.select(functionId: id)
                    e.down()
                    self.handle([])
                }
                let type = NSMenuItem(title: String(localized: "Activity Type"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for (title, t) in [("Action", FunctionType.action), ("Operation", FunctionType.operation),
                                   ("Sub-process", FunctionType.processPart), ("Process", FunctionType.process),
                                   ("Set of Processes", FunctionType.processKomplex)] {
                    let it = ClosureMenuItem(title: String(localized: String.LocalizationValue(title))) { e.setFunctionType(functionId: id, t) }
                    it.state = e.findFunction(id)?.type == t ? .on : .off
                    sub.addItem(it)
                }
                type.submenu = sub
                m.addItem(type)
                item(String(localized: "Center Attached Arrows"), .alignCenter) { e.centerAddedSectors(functionId: id) }
                m.addItem(.separator())
                item(LevelEditingStrings.string("IDEF0Panel.addLevel"), .createDiagram) { [weak self] in self?.addLevel(id) }
                let rm = ClosureMenuItem(title: LevelEditingStrings.string("IDEF0Panel.removeLevel")) { [weak self] in self?.removeLevel(id) }
                rm.image = NSImage(systemSymbolName: "rectangle.compress.vertical", accessibilityDescription: nil)
                m.addItem(rm)
            }
            m.addItem(.separator())
            item(String(localized: "Copy"), .copy) { [weak self] in self?.clipboard = e.copySelection() }
            item(String(localized: "Cut"), .cut) { [weak self] in self?.clipboard = e.cutSelection() }
            m.addItem(.separator())
            item(String(localized: "Delete"), .delete) { e.select(functionId: id); _ = e.deleteSelection() }
        case .arrow(let id):
            item(String(localized: "Arrow Options…"), .preferences) { [weak self] in self?.arrowOptionsFor = id }
            item(String(localized: "Rename…"), .edit) { [weak self] in self?.handle([.rename(.arrow(sectorId: id))]) }
            let hasLabel = e.renderModel.labels.contains { $0.sectorId == id }
            if hasLabel {
                item(String(localized: "Show Squiggle"), .tilde) { e.toggleTilde(sectorId: id) }
                item(String(localized: "Transparent Label"), .text) { e.toggleTransparentText(sectorId: id) }
            }
            let ends = e.tunnelableEnd(sectorId: id)
            if ends.start || ends.end {
                let t = NSMenuItem(title: String(localized: "Arrow Tunnel"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for (title, how) in [(String(localized: "Resolve to Border Arrow"), TunnelResolution.resolveToBorderArrow),
                                     (String(localized: "Rounded Tunnel"), .roundTunnel),
                                     (String(localized: "Mark as Tunnel"), .simpleTunnel)] {
                    sub.addItem(ClosureMenuItem(title: title) { e.resolveTunnel(sectorId: id, atStart: ends.start, how) })
                }
                t.submenu = sub
                m.addItem(t)
            }
            m.addItem(.separator())
            item(String(localized: "Delete"), .delete) { e.select(sectorId: id); _ = e.deleteSelection() }
        case .text(let i):
            item(String(localized: "Edit Text…"), .edit) { [weak self] in self?.handle([.rename(.text(index: i))]) }
            item(String(localized: "Delete"), .delete) { e.removeText(index: i) }
        }
        return m
    }

    @ObservationIgnored var clipboard: UserTemplateData?
}

/// NSMenuItem running a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
