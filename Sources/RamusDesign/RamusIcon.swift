// Part of Ramus for macOS, GPL-3.0.
// Every icon of the legacy Swing app (160 PNG/GIF bitmaps from 2009–2015) is replaced here by
// either an SF Symbol or a custom vector glyph drawn on the SF Symbols grid, so that icons scale,
// take the weight of surrounding text and adapt to appearance and accent colour.

import SwiftUI

public enum RamusIcon: String, CaseIterable, Identifiable, Sendable {
    // File
    case new, open, save, importFile, exportFile, print, printPreview, pageSetup
    case exportPDF, exportHTML, exportDOCX, previewColumns, previewGrid
    case importExcel, exportExcel
    // Edit
    case undo, redo, cut, copy, paste, delete, deleteAll, edit, refresh, revert, find, findNext
    case preferences, about, help, close, locked
    // Tables / classifiers
    case add, addChild, insert, remove, expand, collapse, checkAll, uncheckAll
    case moveUp, moveDown, moveLeft, moveRight, moveAllLeft, moveAllRight
    case sortAscending, formula, history, joinElements, recalculate, selectUnconnected
    case setElementQualifier, elementToQualifier, qualifierToElement
    case copyToOtherElement, moveToOtherElement, tablePreferences, setIcon
    case sheet, folder, folderSheet, qualifier, leaf, openElementList
    // Branches (versions)
    case branchActual, branchDown, branchDownRight, activateBranch, editBranchComment
    // Diagram tools
    case cursor, functionBox, arrow, tilde, text, grid, goToParent, goToChild
    case externalReference, dataStore, dfdsRole, role, roles
    case alignLeft, alignCenter, alignRight, alignJustify
    case sideTop, sideBottom, sideLeft, sideRight
    case arrowInput, arrowOutput, arrowControl, arrowMechanism
    case dropper, pen, note, chat, build, tool, createDiagram, idef0Model, mainDiagram
    case goBack, goForward, goHome, fillColor, textColor
    // Workspaces
    case workspaceClassifiers, workspaceElements, workspaceDiagrams, workspaceModels
    case workspaceReports, workspaceCharts, navigator, application
    // Reports
    case reportFormat, reportLabel, reportTable, reportInsertColumn
    // Server / users
    case serverStart, serverStop, serverRestart, addUser, deleteUser, editUser
    case addGroup, deleteGroup, log, network
    // Wizard
    case wizardBack, wizardNext, wizardCancel, wizardFinish, wizardConfigure

    public var id: String { rawValue }

    /// SF Symbol name, or nil when the icon is a custom glyph (see `RamusGlyph`).
    public var systemName: String? {
        switch self {
        case .new: "doc.badge.plus"
        case .open: "folder"
        case .save: "square.and.arrow.down"
        case .importFile: "square.and.arrow.down.on.square"
        case .exportFile: "square.and.arrow.up"
        case .print: "printer"
        case .printPreview: "doc.text.magnifyingglass"
        case .pageSetup: "doc.badge.gearshape"
        case .exportPDF: "doc.richtext"
        case .exportHTML: "chevron.left.forwardslash.chevron.right"
        case .exportDOCX: "doc.text"
        case .previewColumns: "rectangle.split.3x1"
        case .previewGrid: "square.grid.2x2"
        case .importExcel: "tablecells.badge.ellipsis"
        case .exportExcel: "tablecells"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .cut: "scissors"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .delete: "trash"
        case .deleteAll: "trash.slash"
        case .edit: "pencil"
        case .refresh: "arrow.clockwise"
        case .revert: "arrow.counterclockwise.circle"
        case .find: "magnifyingglass"
        case .findNext: "text.magnifyingglass"
        case .preferences: "gearshape"
        case .about: "info.circle"
        case .help: "questionmark.circle"
        case .close: "xmark"
        case .locked: "lock"
        case .add: "plus"
        case .addChild: "arrow.turn.down.right"
        case .insert: "text.insert"
        case .remove: "minus"
        case .expand: "arrow.up.left.and.arrow.down.right"
        case .collapse: "arrow.down.right.and.arrow.up.left"
        case .checkAll: "checklist.checked"
        case .uncheckAll: "checklist.unchecked"
        case .moveUp: "arrow.up"
        case .moveDown: "arrow.down"
        case .moveLeft: "arrow.left"
        case .moveRight: "arrow.right"
        case .moveAllLeft: "chevron.left.2"
        case .moveAllRight: "chevron.right.2"
        case .sortAscending: "arrow.up.arrow.down"
        case .formula: "function"
        case .history: "clock.arrow.circlepath"
        case .joinElements: "arrow.triangle.merge"
        case .recalculate: "arrow.triangle.2.circlepath"
        case .selectUnconnected: "circle.dotted"
        case .setElementQualifier: "square.stack.3d.up.badge.automatic"
        case .elementToQualifier: "arrow.up.square"
        case .qualifierToElement: "arrow.down.square"
        case .copyToOtherElement: "plus.square.on.square"
        case .moveToOtherElement: "arrow.right.square"
        case .tablePreferences: "slider.horizontal.3"
        case .setIcon: "photo.badge.plus"
        case .sheet: "doc"
        case .folder: "folder"
        case .folderSheet: "doc.on.doc"
        case .qualifier: "square.stack.3d.up"
        case .leaf: "leaf"
        case .openElementList: "list.bullet.rectangle"
        case .branchActual: "arrow.triangle.branch"
        case .branchDown: "arrow.down"
        case .branchDownRight: "arrow.turn.down.right"
        case .activateBranch: "checkmark.circle"
        case .editBranchComment: "text.bubble"
        case .cursor: "cursorarrow"
        case .arrow: "arrow.right"
        case .text: "character.textbox"
        case .grid: "grid"
        case .goToParent: "arrow.up.to.line"
        case .goToChild: "arrow.down.to.line"
        case .role: "person"
        case .roles: "person.2"
        case .alignLeft: "text.alignleft"
        case .alignCenter: "text.aligncenter"
        case .alignRight: "text.alignright"
        case .alignJustify: "text.justify"
        case .dropper: "eyedropper"
        case .pen: "pencil.tip"
        case .note: "note.text"
        case .chat: "bubble.left"
        case .build: "hammer"
        case .tool: "wrench.and.screwdriver"
        case .goBack: "chevron.left"
        case .goForward: "chevron.right"
        case .goHome: "house"
        case .fillColor: "paintbrush.pointed"
        case .textColor: "textformat"
        case .workspaceClassifiers: "square.stack.3d.up"
        case .workspaceElements: "list.bullet.rectangle"
        case .workspaceReports: "doc.plaintext"
        case .workspaceCharts: "chart.bar.xaxis"
        case .navigator: "map"
        case .application: "macwindow"
        case .reportFormat: "textformat.size"
        case .reportLabel: "tag"
        case .reportTable: "tablecells"
        case .reportInsertColumn: "rectangle.split.3x1"
        case .serverStart: "play.fill"
        case .serverStop: "stop.fill"
        case .serverRestart: "arrow.clockwise.circle"
        case .addUser: "person.badge.plus"
        case .deleteUser: "person.badge.minus"
        case .editUser: "person.text.rectangle"
        case .addGroup: "person.2.badge.plus"
        case .deleteGroup: "person.2.badge.minus"
        case .log: "list.bullet.rectangle.portrait"
        case .network: "network"
        case .wizardBack: "chevron.backward"
        case .wizardNext: "chevron.forward"
        case .wizardCancel: "xmark.circle"
        case .wizardFinish: "checkmark.circle"
        case .wizardConfigure: "slider.horizontal.3"
        case .functionBox, .tilde, .externalReference, .dataStore, .dfdsRole,
             .sideTop, .sideBottom, .sideLeft, .sideRight,
             .arrowInput, .arrowOutput, .arrowControl, .arrowMechanism,
             .createDiagram, .idef0Model, .mainDiagram, .workspaceDiagrams, .workspaceModels:
            nil
        }
    }

    /// File names of the legacy bitmaps this icon supersedes (for the migration audit).
    public var legacyNames: [String] {
        RamusIcon.legacyMap[self] ?? []
    }
}

// MARK: - View

/// Renders a `RamusIcon` — SF Symbol or custom glyph — sized like a symbol of the current font.
public struct RamusIconView: View {
    public let icon: RamusIcon

    public init(_ icon: RamusIcon) { self.icon = icon }

    public var body: some View {
        if let name = icon.systemName {
            Image(systemName: name)
        } else {
            // A hidden symbol gives the glyph the exact metrics (size, weight, baseline) of
            // SF Symbols in the current font, so custom and system icons line up in toolbars.
            Image(systemName: "square")
                .hidden()
                .overlay {
                    GeometryReader { g in
                        let side = max(g.size.width, g.size.height) * 1.28
                        RamusGlyph(icon: icon)
                            .stroke(style: StrokeStyle(lineWidth: side / 15, lineCap: .round, lineJoin: .round))
                            .frame(width: side, height: side)
                            .position(x: g.size.width / 2, y: g.size.height / 2)
                    }
                }
                .accessibilityHidden(true)
        }
    }
}

public extension Label where Title == Text, Icon == RamusIconView {
    init(_ title: LocalizedStringKey, ramus icon: RamusIcon) {
        self.init { Text(title) } icon: { RamusIconView(icon) }
    }
}

// MARK: - Custom glyphs (24×24 design grid, stroked)

public struct RamusGlyph: Shape {
    public let icon: RamusIcon
    public init(icon: RamusIcon) { self.icon = icon }

    public func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
            p.move(to: pt(a.0, a.1)); p.addLine(to: pt(b.0, b.1))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 2) {
            p.addRoundedRect(in: CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s),
                             cornerSize: CGSize(width: r * s, height: r * s), style: .continuous)
        }
        /// Arrow with a small open head at `b`.
        func arrow(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), head: CGFloat = 2.6) {
            line(a, b)
            let ang = atan2(b.1 - a.1, b.0 - a.0)
            for d in [CGFloat.pi * 0.78, -CGFloat.pi * 0.78] {
                p.move(to: pt(b.0, b.1))
                p.addLine(to: pt(b.0 + cos(ang + d) * head, b.1 + sin(ang + d) * head))
            }
        }

        switch icon {
        case .functionBox:
            box(3.5, 6, 17, 12, r: 2.5)
            line((14.5, 14.5), (17.5, 14.5))            // node-number tick, bottom right
        case .tilde:
            // The IDEF0 "squiggle" that ties a label to its arrow.
            p.move(to: pt(4, 16))
            p.addLine(to: pt(10, 16)); p.addLine(to: pt(8.5, 11)); p.addLine(to: pt(15.5, 13))
            p.addLine(to: pt(14, 8)); p.addLine(to: pt(20, 8))
        case .externalReference:
            box(5, 5, 14, 14, r: 1.5)
            line((5, 9), (19, 9))                        // DFD external entity
        case .dataStore:
            line((4, 8), (20, 8)); line((4, 16), (20, 16)); line((4, 8), (4, 16)); line((8, 8), (8, 16))
        case .dfdsRole:
            box(4, 6, 16, 12, r: 6)
            line((4, 10.5), (20, 10.5))
        case .sideTop:
            box(4, 4, 16, 16, r: 3); line((7.5, 8), (16.5, 8))
        case .sideBottom:
            box(4, 4, 16, 16, r: 3); line((7.5, 16), (16.5, 16))
        case .sideLeft:
            box(4, 4, 16, 16, r: 3); line((8, 7.5), (8, 16.5))
        case .sideRight:
            box(4, 4, 16, 16, r: 3); line((16, 7.5), (16, 16.5))
        case .arrowInput:
            box(11, 7, 10, 10); arrow((2.5, 12), (10.5, 12))
        case .arrowOutput:
            box(3, 7, 10, 10); arrow((13.5, 12), (21.5, 12))
        case .arrowControl:
            box(6, 11, 12, 10); arrow((12, 2.5), (12, 10.5))
        case .arrowMechanism:
            box(6, 3, 12, 10); arrow((12, 21.5), (12, 13.5))
        case .createDiagram:
            box(7.5, 3, 9, 6); box(2.5, 15, 8, 6); box(13.5, 15, 8, 6)
            line((12, 9), (12, 12)); line((6.5, 12), (17.5, 12)); line((6.5, 12), (6.5, 15)); line((17.5, 12), (17.5, 15))
        case .idef0Model, .workspaceDiagrams:
            box(7, 8, 10, 8)
            arrow((1.5, 12), (6.5, 12), head: 2.2); arrow((17.5, 12), (22.5, 12), head: 2.2)
            arrow((12, 2.5), (12, 7.5), head: 2.2); arrow((12, 21.5), (12, 16.5), head: 2.2)
        case .mainDiagram:
            box(3, 4, 18, 16, r: 3); box(8, 9, 8, 6, r: 1.5)
        case .workspaceModels:
            box(3, 3.5, 7, 5, r: 1.5); box(13, 10, 8, 4.5, r: 1.5); box(13, 16.5, 8, 4.5, r: 1.5)
            line((6.5, 8.5), (6.5, 18.75)); line((6.5, 12.25), (13, 12.25)); line((6.5, 18.75), (13, 18.75))
        default:
            break
        }
        return p
    }
}

// MARK: - Legacy mapping

extension RamusIcon {
    static let legacyMap: [RamusIcon: [String]] = [
        .new: ["new.png"], .open: ["open.png", "file-open.png"], .save: ["save.png", "file-save.png"],
        .importFile: ["import.png"], .exportFile: ["export.png"], .print: ["print.png"],
        .printPreview: ["print-preview.png"], .pageSetup: ["page-setup.png"],
        .exportPDF: ["pdf.png"], .exportHTML: ["html.png"], .exportDOCX: ["docx.png"],
        .previewColumns: ["previewLayoutCol.png"], .previewGrid: ["previewLayoutGrid.png"],
        .importExcel: ["import-from-excel.png"], .exportExcel: ["export-to-excel.png"],
        .undo: ["undo.png", "iUndo.png", "22x22/undo.png"], .redo: ["redo.png", "iRedo.png", "22x22/redo.png"],
        .cut: ["cut.png"], .copy: ["copy.png"], .paste: ["paste.png"],
        .delete: ["delete.png", "remove.png"], .deleteAll: ["delete-all.png"],
        .edit: ["edit.png"], .refresh: ["refresh.png", "22x22/refresh.png"], .revert: ["revert.png"],
        .find: ["findnext.gif"], .findNext: ["findnext_1.gif"],
        .preferences: ["preferencies.png", "table_options.png"], .about: ["about.png"], .help: ["help.png"],
        .close: ["close.gif", "x.gif", "x.png"], .locked: ["locked.png"],
        .add: ["add.png"], .addChild: ["add-child.png", "add_child.png"], .insert: ["insert.png"],
        .remove: ["remove.png"], .expand: ["expand.png"], .collapse: ["collapse.png"],
        .checkAll: ["check-all.png", "check_all.gif"], .uncheckAll: ["uncheck-all.png", "uncheck_all.gif"],
        .moveUp: ["move-up.png", "move_up.png", "smallUp.gif"], .moveDown: ["move-down.png", "move_down.png", "smallDown.gif"],
        .moveLeft: ["move-left.png", "move_left.png"], .moveRight: ["move-right.png", "move_right.png"],
        .moveAllLeft: ["move-all-left.png", "move_all_left.png"], .moveAllRight: ["move-all-right.png", "move_all_right.png"],
        .sortAscending: ["sort-incr.png"], .formula: ["formula.png"], .history: ["history.png"],
        .joinElements: ["join-elements.png"], .recalculate: ["recalculate.png"],
        .selectUnconnected: ["select-unconnected.png", "sel_ather.png"],
        .setElementQualifier: ["set-element-qualifier.png"], .elementToQualifier: ["element-to-qualifier.png"],
        .qualifierToElement: ["qualifier-to-element.png"],
        .copyToOtherElement: ["copy-table-element-to-other-element.png"],
        .moveToOtherElement: ["move-table-element-to-other-element.png"],
        .tablePreferences: ["table-preferencies.png"], .setIcon: ["set-icon.png"],
        .sheet: ["sheet.png", "page_white_text.png"], .folder: ["folder.png"],
        .folderSheet: ["folder-sheet.png", "folder_page_white.png"],
        .qualifier: ["qualifier.png", "clasificatorIcon.png"], .leaf: ["leaf.png"],
        .openElementList: ["open-element-list.png"],
        .branchActual: ["branch-actual.png"], .branchDown: ["branch-down.png"],
        .branchDownRight: ["branch-down-right.png"], .activateBranch: ["activate-branch.png"],
        .editBranchComment: ["edit-comment-branch.png"],
        .cursor: ["cursor.gif"], .functionBox: ["function.png", "block.gif"], .arrow: ["arrow.gif", "arrow_a.gif"],
        .tilde: ["tilda.gif"], .text: ["text.gif"], .grid: ["net.png"],
        .goToParent: ["up.gif"], .goToChild: ["down.gif"],
        .externalReference: ["external-reference.gif"], .dataStore: ["data-store.gif"],
        .dfdsRole: ["role.png"], .role: ["role.png"], .roles: ["roles.png"],
        .alignLeft: ["left_aligment.gif"], .alignCenter: ["center_aligment.gif"],
        .alignRight: ["right_aligment.gif"], .alignJustify: ["j_aligment.gif"],
        .sideTop: ["top.png"], .sideBottom: ["bottom.png"], .sideLeft: ["left.png"], .sideRight: ["right.png"],
        .arrowInput: ["in.gif"], .arrowOutput: ["out.gif"], .arrowControl: ["control.gif"], .arrowMechanism: ["main.gif"],
        .dropper: ["dropper.png"], .pen: ["pen-cursor.png"], .note: ["note.png"], .chat: ["chat.png"],
        .build: ["build.png"], .tool: ["tool.gif"], .createDiagram: ["create-diagram.png"],
        .idef0Model: ["idef0-model.png"], .mainDiagram: ["w.gif", "wb.gif"],
        .goBack: ["go_back.png"], .goForward: ["go_forward.png"], .goHome: ["go_home.png"],
        .workspaceClassifiers: ["Workspace.Qualifiers.png"], .workspaceElements: ["Workspace.ElementList.png"],
        .workspaceDiagrams: ["Workspace.IDEF0.png"], .workspaceModels: ["ModelNavigator.png"],
        .workspaceReports: ["workspace.reportEditor.png"], .workspaceCharts: ["Workspace.charts.png"],
        .navigator: ["navigator.png", "navigator16x16.png", "navigator64x64.png"],
        .application: ["application.png", "icon.png", "logo.png", "ramus.png"],
        .reportFormat: ["format.png"], .reportLabel: ["label.png"], .reportTable: ["table.png"],
        .reportInsertColumn: ["table-insert-column.png"],
        .serverStart: ["start.png"], .serverStop: ["stop.png"], .serverRestart: ["restart.png"],
        .addUser: ["add_user.png"], .deleteUser: ["delete_user.png"], .editUser: ["edit_user.png"],
        .addGroup: ["add_group.png"], .deleteGroup: ["delete_group.png"], .log: ["log.png"],
        .wizardBack: ["back.png"], .wizardNext: ["next.png"], .wizardCancel: ["cancel.png"],
        .wizardFinish: ["finish.png"], .wizardConfigure: ["configure.png"],
    ]
}
