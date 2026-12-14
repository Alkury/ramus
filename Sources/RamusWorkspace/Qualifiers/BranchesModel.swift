// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.branches.{BranchView, BranchTreeTable}.

import Foundation
import Observation
import RamusCore

/// View-model of "Versions of data" (Java `BranchView`): the branch tree, activation, creating a
/// child branch and editing its creation reason.
@Observable
public final class BranchesModel {
    /// A row of the tree-table (Java `Node`).
    public struct Node: Identifiable, Equatable {
        /// Branch id.
        public let id: Int
        /// Column 0: reason (root: "Root version"; leaves get " (editable)").
        public let title: String
        /// Column 1: creation time (`DateFormat MEDIUM, MEDIUM`).
        public let timeText: String
        public let creationTime: Date
        public let reason: String
        /// Branch type (0 = main) and module (hidden columns in Java).
        public let type: Int
        public let module: String?
        public let isRoot: Bool
        /// The active branch (Java icon `branch-actual.png`).
        public let isActive: Bool
        /// A leaf branch: the only kind that can get children / is editable.
        public let isEditableLeaf: Bool
        /// Legacy icon: branch-actual.png (active), branch-down.png (< 2 children), else branch-down-right.png.
        public let icon: String
        public let depth: Int
        public let children: [Node]
    }

    public let engine: Engine
    public let language: QualifierLanguage
    /// The tree root (the root version).
    public private(set) var root: Node?
    /// Rows in display order (the tree is always fully expanded in Java).
    public private(set) var rows: [Node] = []
    public private(set) var activeBranchId: Int
    public var selectedBranchId: Int?

    @ObservationIgnored private var listener: BranchAdapter?
    /// Java fires `Commands.FULL_REFRESH` after activation: every open view must reload.
    @ObservationIgnored public var onBranchActivated: ((Int) -> Void)?

    public init(engine: Engine, language: QualifierLanguage = .current) {
        self.engine = engine
        self.language = language
        activeBranchId = engine.activeBranch
        let l = BranchAdapter(
            branchCreated: { [weak self] e in
                self?.reload()
                self?.selectedBranchId = e.branchId
            },
            branchDeleted: { [weak self] _ in self?.reload() },
            branchActivated: { [weak self] e in
                guard let self = self else { return }
                self.activeBranchId = e.branchId
                self.reload()
                self.onBranchActivated?(e.branchId)
            })
        listener = l
        engine.addBranchListener(l)
        reload()
    }

    public func close() {
        if let l = listener { engine.removeBranchListener(l) }
        listener = nil
    }

    deinit { close() }

    /// Column titles: "Creation reason", "Time".
    public var columnTitles: [String] {
        [QualifierStrings.string("BranchCreationReason", language: language),
         QualifierStrings.string("BranchCreationTime", language: language)]
    }

    public var title: String { QualifierStrings.string("BranchesList", language: language) }

    // MARK: Tree (Java createRoot / addNode)

    private final class TNode {
        let branch: Branch
        var children: [TNode] = []
        weak var parent: TNode?
        init(_ b: Branch) { branch = b }
    }

    private func createRoot(_ rootBranch: Branch) -> TNode {
        let root = TNode(rootBranch)
        for b in rootBranch.children {
            if b.type == root.branch.type {
                let e = TNode(b)
                e.parent = root
                root.children.append(e)
                addNode(root, b)
            } else {
                let e = createRoot(b)
                var p: TNode?
                var x: TNode? = root
                while let xx = x {
                    for n in xx.children where n.branch.branchId == b.parentBranchId { p = n }
                    if p != nil { break }
                    x = xx.parent
                }
                if p == nil && root.branch.branchId == b.parentBranchId { p = root }
                attach(e, to: p ?? root, type: b.type)
            }
        }
        return root
    }

    private func addNode(_ root: TNode, _ br: Branch) {
        for b in br.children {
            if b.type == root.branch.type {
                let e = TNode(b)
                e.parent = root
                root.children.append(e)
                addNode(root, b)
            } else {
                let e = createRoot(b)
                var p: TNode?
                for n in root.children where n.branch.branchId == b.parentBranchId { p = n }
                attach(e, to: p ?? root, type: b.type)
            }
        }
    }

    private func attach(_ e: TNode, to p: TNode, type: Int) {
        e.parent = p
        p.children.append(e)
        for n in e.children.reversed() where n.branch.type == type {
            n.parent?.children.removeAll { $0 === n }
            n.parent = p
            p.children.append(n)
        }
    }

    /// Re-reads the branch tree from the engine.
    public func reload() {
        activeBranchId = engine.activeBranch
        let t = createRoot(engine.rootBranch())
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        func convert(_ n: TNode, depth: Int) -> Node {
            let kids = n.children.sorted { $0.branch.branchId < $1.branch.branchId }.map { convert($0, depth: depth + 1) }
            let b = n.branch
            let isRoot = n.parent == nil
            var title = b.reason ?? ""
            if isRoot {
                title = QualifierStrings.string("BranchesRoot", language: language)
            } else if b.children.isEmpty {
                title += " (" + QualifierStrings.string("BranchEditable", language: language) + ")"
            }
            let active = b.branchId == activeBranchId
            let icon = active ? "/com/ramussoft/gui/branch-actual.png"
                : (n.children.count < 2 ? "/com/ramussoft/gui/branch-down.png" : "/com/ramussoft/gui/branch-down-right.png")
            return Node(id: b.branchId, title: title, timeText: df.string(from: b.creationTime), creationTime: b.creationTime,
                        reason: b.reason ?? "", type: b.type, module: b.module, isRoot: isRoot, isActive: active,
                        isEditableLeaf: b.children.isEmpty, icon: icon, depth: depth, children: kids)
        }
        let r = convert(t, depth: 0)
        root = r
        var out: [Node] = []
        func flatten(_ n: Node) { out.append(n); n.children.forEach(flatten) }
        flatten(r)
        rows = out
    }

    private var selectedNode: Node? { selectedBranchId.flatMap { id in rows.first { $0.id == id } } }

    // MARK: Actions

    public var toolbar: [QualifierAction?] { QualifierActions.branches }

    public func isEnabled(_ action: QualifierAction) -> Bool {
        guard let n = selectedNode else { return false }
        switch action {
        case .activateBranch: return n.id != activeBranchId
        case .addBranchChild: return n.isEditableLeaf
        case .editBranchComment: return !n.isRoot
        default: return false
        }
    }

    /// Java ActivateBranch (no confirmation, no user transaction).
    public func activateSelected() {
        guard isEnabled(.activateBranch), let id = selectedBranchId else { return }
        engine.setActiveBranch(id)
    }

    /// Confirmation shown before creating a branch ("BranchCreationWarning", HTML).
    public var createBranchWarning: String {
        let key = (selectedNode?.children.isEmpty ?? true) ? "BranchCreationWarning" : "BranchNodeCreationWarniong"
        return QualifierStrings.string(key, language: language)
    }

    /// Prompt of the reason input ("Creation reason").
    public var reasonPrompt: String { QualifierStrings.string("BranchCreationReason", language: language) }

    /// Java AddChildBranch after the Yes + reason input: creates (and activates) a branch.
    @discardableResult
    public func createChildBranch(reason: String) -> Int? {
        guard isEnabled(.addBranchChild), let id = selectedBranchId,
              let branch = engine.rootBranch().find(id) else { return nil }
        var type = branch.type - 1
        if !branch.children.isEmpty, let r = root { type = maxType(type, r) }
        return engine.createBranch(parent: id, reason: reason, type: type + 1, module: "core")
    }

    private func maxType(_ type: Int, _ node: Node) -> Int {
        var t = max(type, node.type)
        for c in node.children { t = max(t, maxType(t, c)) }
        return t
    }

    /// Java BranchEditCommment: sets the creation reason of the selected branch.
    public func editSelectedReason(_ reason: String) {
        guard isEnabled(.editBranchComment), let id = selectedBranchId,
              let branch = engine.rootBranch().find(id) else { return }
        branch.reason = reason
        engine.updateBranch(branch)
        reload()
    }
}
