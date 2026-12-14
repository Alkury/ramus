// Part of Ramus for macOS, GPL-3.0.
// The main window: sidebar (workspaces + outline), tabbed diagram canvas with a floating glass
// tool palette, and the attribute inspector. Driven entirely by `ShellModel`.

import SwiftUI

@Observable
public final class ShellModel {
    public var workspace: Workspace = .models
    public var tree: [Workspace: [TreeNode]] = [:]
    /// Changes whenever another document is attached. Node ids are element ids, which repeat between
    /// files; without a fresh list the outline would reuse rows of the previous file (ghost rows).
    public var treeGeneration = 0
    public var selectedNode: String?
    public var openDiagrams: [DiagramScene] = []
    public var activeDiagramID: String?
    public var tool: DiagramTool = .cursor
    public var selection: Set<String> = []
    public var zoom: CGFloat = 1
    public var showsGrid = false
    public var showsInspector = true
    public var inspectorTitle = ""
    public var inspectorFields: [InspectorField] = []
    public var description = ""
    public var canUndo = false
    public var canRedo = false
    public var searchText = ""
    /// Name of the open document (window subtitle).
    public var documentTitle = ""
    /// Non-nil while working on a server model (status text shown in the sidebar).
    public var connectionStatus: String?

    /// Intent hooks the backend adapter fills in.
    public var onUndo: () -> Void = {}
    public var onRedo: () -> Void = {}
    public var onGoToParent: () -> Void = {}
    public var onGoToChild: () -> Void = {}
    public var onOpenNode: (String) -> Void = { _ in }
    public var onCloseDiagram: (String) -> Void = { _ in }
    public var onAdd: () -> Void = {}
    public var onToolChange: (DiagramTool) -> Void = { _ in }
    /// Shows the diagrams in the original Ramus look (for teachers).
    public var onClassicPreview: (() -> Void)?
    /// Share menu: "print", "pdf", "svg", "excel".
    public var onShare: (String) -> Void = { _ in }
    /// Interactive canvas for a diagram tab (supplied by the app layer). nil = static preview.
    public var diagramContent: ((DiagramScene) -> AnyView)?
    /// Non-diagram content for the detail area (classifier tables, reports, charts…), supplied
    /// by the app layer. When non-nil it replaces the diagram canvas.
    public var customDetail: AnyView?
    public var customDetailTitle = ""
    /// Real attribute inspector supplied by the app layer; replaces the sample inspector.
    public var customInspector: AnyView?

    public init() {}

    public var activeDiagram: DiagramScene? {
        openDiagrams.first { $0.id == activeDiagramID } ?? openDiagrams.first
    }
}

public struct RamusShellView: View {
    @Bindable var model: ShellModel
    @Namespace private var glass

    public init(model: ShellModel) { self.model = model }

    public var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 240, ideal: 300, max: 420)
        } detail: {
            detail
                .inspector(isPresented: $model.showsInspector) {
                    Group {
                        if let custom = model.customInspector { custom } else { InspectorPane(model: model) }
                    }
                        .inspectorColumnWidth(min: 240, ideal: 280, max: 420)
                }
        }
        .toolbar { toolbar }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search")
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            WorkspaceSwitcher(selection: $model.workspace)
                .padding(.horizontal, RamusTheme.Space.m)
                .padding(.bottom, RamusTheme.Space.s)

            List(model.tree[model.workspace] ?? [], children: \.children, selection: $model.selectedNode) { node in
                SidebarNodeRow(node: node).tag(node.id)
            }
            .id("\(model.treeGeneration)-\(model.workspace.rawValue)")
            .listStyle(.sidebar)
            .onChange(of: model.selectedNode) { _, id in if let id { model.onOpenNode(id) } }
        }
        .navigationTitle(model.workspace.title)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let status = model.connectionStatus {
                Label(status, systemImage: "network")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, RamusTheme.Space.s)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button(action: model.onAdd) { RamusIconView(.add) }
                    .help("Add")
                Spacer()
                Menu {
                    Button { } label: { Label("Expand All", ramus: .expand) }
                    Button { } label: { Label("Collapse All", ramus: .collapse) }
                    Divider()
                    Button { } label: { Label("Sort", ramus: .sortAscending) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
            .buttonStyle(.borderless)
            .padding(RamusTheme.Space.m)
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let custom = model.customDetail {
            custom.navigationTitle(model.customDetailTitle)
        } else if let scene = model.activeDiagram {
            ZStack(alignment: .bottom) {
                if let content = model.diagramContent {
                    content(scene)
                } else {
                GeometryReader { geo in
                    let page = CGSize(width: scene.size.width,
                                      height: scene.size.height + DiagramCanvas.headerHeight + DiagramCanvas.footerHeight)
                    // zoom == 1 means "fit": the page fills the viewport with a comfortable margin.
                    let fit = max(0.1, min((geo.size.width - 64) / page.width, (geo.size.height - 120) / page.height))
                    let scale = fit * model.zoom
                    ScrollView([.horizontal, .vertical]) {
                        DiagramCanvas(scene: scene, selection: model.selection, showsGrid: model.showsGrid)
                            .scaleEffect(scale, anchor: .center)
                            .frame(width: max(geo.size.width, page.width * scale + 64),
                                   height: max(geo.size.height, page.height * scale + 120))
                    }
                    .defaultScrollAnchor(.center)
                }
                .background(.background.secondary)
                }

                ToolPalette(model: model)
                    .padding(.bottom, RamusTheme.Space.l)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.openDiagrams.count > 1 { tabStrip }
            }
            .navigationTitle(scene.sheet.title)
            .navigationSubtitle(scene.sheet.node)
        } else {
            ContentUnavailableView {
                Label { Text("No Diagram Open") } icon: { RamusIconView(.idef0Model) }
            } description: {
                Text("Choose a model in the sidebar, or create a new one.")
            } actions: {
                Button("New Model", action: model.onAdd).buttonStyle(.glassProminent)
            }
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(model.openDiagrams) { d in
                        let active = d.id == model.activeDiagram?.id
                        HStack(spacing: 6) {
                            Text(d.sheet.node).font(RamusTheme.Typography.nodeNumber).foregroundStyle(.secondary)
                            Text(d.sheet.title).lineLimit(1)
                            Button { model.onCloseDiagram(d.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .opacity(active ? 1 : 0.5)
                        }
                        .font(.callout)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .glassEffect(active ? .regular.tint(RamusTheme.Palette.accent.opacity(0.35)).interactive()
                                            : .regular.interactive(), in: .capsule)
                        .contentShape(.capsule)
                        .onTapGesture { withAnimation(RamusTheme.Motion.quick) { model.activeDiagramID = d.id } }
                    }
                }
                .padding(.horizontal, RamusTheme.Space.m)
                .padding(.vertical, RamusTheme.Space.s)
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(action: model.onUndo) { Label("Undo", ramus: .undo) }
                .disabled(!model.canUndo)
            Button(action: model.onRedo) { Label("Redo", ramus: .redo) }
                .disabled(!model.canRedo)
        }
        ToolbarItemGroup {
            Button(action: model.onGoToParent) { Label("Parent Diagram", ramus: .goToParent) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(action: model.onGoToChild) { Label("Decompose", ramus: .goToChild) }
                .keyboardShortcut(.downArrow, modifiers: .command)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Menu {
                Button("Zoom to Fit") { model.zoom = 1 }.keyboardShortcut("0")
                Divider()
                ForEach([50, 75, 100, 125, 150, 200, 400], id: \.self) { pct in
                    Button("\(pct)%") { withAnimation(RamusTheme.Motion.standard) { model.zoom = CGFloat(pct) / 100 } }
                }
                Divider()
                Toggle("Show Grid", isOn: $model.showsGrid)
            } label: {
                Text(model.zoom == 1 ? "Fit" : "\(Int((model.zoom * 100).rounded()))%").monospacedDigit()
            }
            .help("Zoom")
        }
        ToolbarSpacer(.flexible)
        if let preview = model.onClassicPreview, model.activeDiagram != nil, model.customDetail == nil {
            ToolbarItem {
                Button(action: preview) { Label("Classic Preview", systemImage: "eye") }
                    .help("Show the diagrams as in the original Ramus")
                    .keyboardShortcut("y", modifiers: [.command, .shift])
            }
        }
        ToolbarItemGroup {
            Menu {
                Button { model.onShare("print") } label: { Label("Print…", ramus: .print) }
                Button { model.onShare("pdf") } label: { Label("Export as PDF…", ramus: .exportPDF) }
                Button { model.onShare("svg") } label: { Label("Export Diagram as SVG…", ramus: .exportHTML) }
                Button { model.onShare("excel") } label: { Label("Export to Excel…", ramus: .exportExcel) }
            } label: { Label("Share", ramus: .exportFile) }
            Button { model.showsInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.trailing")
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }
}

// MARK: - Workspace switcher

struct WorkspaceSwitcher: View {
    @Binding var selection: Workspace
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Workspace.allCases) { ws in
                let active = ws == selection
                Button {
                    withAnimation(RamusTheme.Motion.quick) { selection = ws }
                } label: {
                    RamusIconView(ws.icon)
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background {
                            if active {
                                Capsule().fill(RamusTheme.Palette.accent).matchedGeometryEffect(id: "ws", in: ns)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(ws.title)
                .accessibilityLabel(Text(ws.title))
            }
        }
        .padding(3)
        .background(.quaternary.opacity(0.6), in: .capsule)
    }
}

// MARK: - Floating tool palette

struct ToolPalette: View {
    @Bindable var model: ShellModel
    @Namespace private var ns

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(DiagramTool.allCases) { tool in
                    if tool == .externalReference { Divider().frame(height: 22).padding(.horizontal, 6) }
                    let active = model.tool == tool
                    Button {
                        withAnimation(RamusTheme.Motion.quick) { model.tool = tool }
                        model.onToolChange(tool)
                    } label: {
                        RamusIconView(tool.icon)
                            .font(.system(size: 16, weight: .medium))
                            .frame(width: 38, height: 34)
                            .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background {
                                if active {
                                    Capsule().fill(RamusTheme.Palette.accent)
                                        .matchedGeometryEffect(id: "tool", in: ns)
                                }
                            }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(tool.shortcut, modifiers: [])
                    .help(tool.title)
                }
            }
            .padding(5)
            .glassEffect(.regular, in: .capsule)
        }
    }
}

// MARK: - Inspector

struct InspectorPane: View {
    @Bindable var model: ShellModel

    var body: some View {
        Form {
            Section {
                ForEach(model.inspectorFields) { field in
                    InspectorRow(field: field)
                }
            } header: {
                Text(model.inspectorTitle.isEmpty ? "Attributes" : model.inspectorTitle)
            }
            Section("Description") {
                TextEditor(text: $model.description)
                    .font(.body)
                    .frame(minHeight: 120)
                    .scrollContentBackground(.hidden)
            }
        }
        .formStyle(.grouped)
    }
}

struct InspectorRow: View {
    let field: InspectorField

    var body: some View {
        switch field.value {
        case .text(let s):
            LabeledContent(field.title) { TextField("", text: .constant(s)).multilineTextAlignment(.trailing) }
        case .multiline(let s):
            VStack(alignment: .leading) {
                Text(field.title)
                Text(s).foregroundStyle(.secondary)
            }
        case .color(let c):
            ColorPicker(field.title, selection: .constant(c))
        case .font(let name):
            LabeledContent(field.title) {
                Button(name) { }.buttonStyle(.bordered).controlSize(.small)
            }
        case .choice(let current, let options):
            Picker(field.title, selection: .constant(current)) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        case .toggle(let on):
            Toggle(field.title, isOn: .constant(on))
        case .number(let n):
            LabeledContent(field.title) {
                TextField("", value: .constant(n), format: .number).multilineTextAlignment(.trailing)
            }
        case .reference(let s):
            LabeledContent(field.title) {
                HStack(spacing: 4) {
                    Text(s.isEmpty ? "None" : s).foregroundStyle(s.isEmpty ? .tertiary : .primary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}


/// One row of the sidebar tree. On a selected (prominent) row the green icon and the grey node
/// number turn white like the title, instead of sitting green-on-blue.
private struct SidebarNodeRow: View {
    let node: TreeNode
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let selected = prominence == .increased
        HStack(spacing: RamusTheme.Space.s) {
            RamusIconView(node.icon)
                .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                .frame(width: 20)
            Text(node.title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if !node.number.isEmpty {
                Text(node.number)
                    .font(RamusTheme.Typography.nodeNumber)
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
        }
        .help(node.number.isEmpty ? node.title : "\(node.number) \(node.title)")
    }
}
