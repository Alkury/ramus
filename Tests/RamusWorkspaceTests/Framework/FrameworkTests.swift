// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Tests of the application framework models (strings, preferences,
// action catalog, recent files, print math, new-project wizard).

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class FrameworkTests: XCTestCase {
    var doc: RamusDocument?

    override func tearDown() {
        doc?.close()
        doc = nil
        super.tearDown()
    }

    func testStringsAllLanguages() {
        XCTAssertEqual(WorkspaceStrings.string("Menu.File", language: .en), "File")
        XCTAssertEqual(WorkspaceStrings.string("AttributeType.Core.Double", language: .en), "Number")
        XCTAssertNotEqual(WorkspaceStrings.string("Menu.File", language: .ru), "File")
        XCTAssertNotEqual(WorkspaceStrings.string("AttributeType.Core.Text", language: .uk), WorkspaceStrings.string("AttributeType.Core.Text", language: .en))
        XCTAssertEqual(WorkspaceStrings.string("no.such.key", language: .uk), "no.such.key")
        XCTAssertEqual(WorkspaceStrings.format("PageOf", 1, 3, language: .en), "Page 1 of 3")
        XCTAssertEqual(WorkspaceStrings.string("Next", language: .en, table: .wizard), "Next")
        XCTAssertEqual(WorkspaceStrings.string("project options", language: .en, table: .wizard), "Project options")
        XCTAssertEqual(WorkspaceStrings.string("en_GB", language: .en, table: .languages), "English")
        // Every key of the English table has ru and uk entries or falls back.
        let en = WorkspaceStrings.table(.global, language: .en)
        XCTAssertEqual(en.count, 272, "all keys of global.properties")
        XCTAssertEqual(WorkspaceStrings.table(.global, language: .ru).count, 272)
        XCTAssertEqual(WorkspaceStrings.messageFormat("it''s {0}", ["x"]), "it's x")
    }

    func testJavaPropertiesRoundTrip() {
        let props = ["a key": "v=1\nline2", "unicode": "\u{0420}\u{0430}\u{043C}\u{0443}\u{0441}", "k": " lead"]
        let text = JavaProperties.serialize(props, comment: "c")
        XCTAssertTrue(text.contains("\\u0420"))
        XCTAssertEqual(JavaProperties.parse(text), props)
        XCTAssertEqual(JavaProperties.parse("x = 1 \\\n   2\n# c\n!c\ny:3"), ["x": "1 2", "y": "3"])
    }

    func testApplicationPreferencesJavaEncoding() {
        let store = InMemoryPreferenceStore()
        let m = ApplicationPreferencesModel(store: store, language: .en)
        let main = ApplicationPreferencePages.main
        let showLauncher = main.items[1]
        XCTAssertEqual(m.value(showLauncher), .bool(true))
        m.setValue(.bool(false), for: showLauncher)
        m.setValue(.string("uk"), for: main.items[2])
        let bg = ApplicationPreferencePages.idef0View.items[0]
        m.setValue(.color(RGBAColor(red: 1, green: 2, blue: 3)), for: bg)
        m.save()
        XCTAssertEqual(store.string(forKey: "DO_NOT_ASK_AGAIN_FIRST_LOAD"), "1", "inverted, stored as integer like Options.setBoolean")
        XCTAssertEqual(store.string(forKey: "EXIT_IF_NO_FILE"), "1")
        XCTAssertEqual(store.string(forKey: "LANG"), "uk")
        XCTAssertEqual(store.string(forKey: "DEFAULT_BACKGROUND.GREEN"), "2")
        XCTAssertEqual(store.string(forKey: "DEFAULT_BACKGROUND.ALFA"), "255")
        let reread = ApplicationPreferencesModel(store: store, language: .en)
        XCTAssertEqual(reread.value(showLauncher), .bool(false))
        XCTAssertEqual(reread.uiLanguage, .uk)
        XCTAssertFalse(StartupLauncherModel.shouldShow(store: store))
        XCTAssertTrue(main.items[3].isHidden)
    }

    func testJavaOptionsFileAndUserDefaults() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-opts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("options.conf")
        let java = JavaOptionsFileStore(url: url)
        java.set("/tmp/a b.rsf", forKey: "LAST_FILE")
        java.setBool(true, forKey: "X")
        try java.save()
        let reread = JavaOptionsFileStore(url: url)
        XCTAssertEqual(reread.string(forKey: "LAST_FILE"), "/tmp/a b.rsf")
        XCTAssertTrue(reread.bool("X", default: false))
        let suite = "ramus-ws-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ud = UserDefaultsPreferenceStore(defaults: defaults)
        ud.importJavaOptions(from: url)
        XCTAssertEqual(ud.string(forKey: "LAST_FILE"), "/tmp/a b.rsf")
        XCTAssertEqual(ud.allKeys(), ["LAST_FILE", "X"])
    }

    func testRecentFiles() {
        let store = InMemoryPreferenceStore()
        let r = RecentFilesModel(store: store)
        for i in 0..<15 { r.noteOpened(URL(fileURLWithPath: "/tmp/f\(i).rsf")) }
        XCTAssertEqual(r.paths.first, "/tmp/f14.rsf")
        XCTAssertEqual(r.paths.count, 12)
        r.noteOpened(URL(fileURLWithPath: "/tmp/f3.rsf"))
        XCTAssertEqual(r.paths.first, "/tmp/f3.rsf")
        XCTAssertEqual(Set(r.paths).count, r.paths.count)
        XCTAssertEqual(store.string(forKey: "LastFile_0"), "/tmp/f3.rsf")
        XCTAssertEqual(store.string(forKey: "LAST_FILE"), "/tmp/f3.rsf")
        XCTAssertEqual(RecentFilesModel(store: store).paths, r.paths)
        r.clear()
        XCTAssertNil(store.string(forKey: "LastFile_0"))
    }

    func testPageSetupPersistenceAndOrientation() {
        let store = InMemoryPreferenceStore()
        var p = PageSetup.a4
        p.orientation = .landscape
        p.save(name: "idef0-page-format", store: store)
        XCTAssertEqual(store.string(forKey: "idef0-page-format/orientation"), "LANDSCAPE")
        let back = PageSetup.load(name: "idef0-page-format", store: store)
        XCTAssertEqual(back, p)
        XCTAssertEqual(back.pageWidth, p.paperHeight)
        XCTAssertEqual(back.imageableY, p.paperImageableX)
        XCTAssertEqual(back.imageableX, p.paperHeight - (p.paperImageableY + p.paperImageableHeight))
        XCTAssertEqual(PageSetup.load(name: "missing", store: store), .javaDefault)
    }

    final class FakePrintable: WorkspacePrintable {
        var pageCount: Int
        var pageSetup = PageSetup.javaDefault
        init(_ n: Int) { pageCount = n }
        var exportTargets: [ExportTarget] { [.html] }
    }

    func testPrintPreviewLayout() {
        let store = InMemoryPreferenceStore()
        let pv = PrintPreviewModel(printable: FakePrintable(5), store: store)
        pv.viewportSize = (1400, 800)
        pv.setZoom(0.5)
        XCTAssertEqual(pv.layout, .grid)
        XCTAssertGreaterThan(pv.columnCount, 1)
        pv.setLayout(.column)
        XCTAssertEqual(pv.columnCount, 1)
        XCTAssertEqual(store.string(forKey: "PREVIW_LAYOUT"), "1")
        pv.setZoom(50)
        XCTAssertEqual(pv.zoom, 10)
        XCTAssertTrue(pv.setZoomText("75 %"))
        XCTAssertEqual(pv.zoomText, "75 %")
        XCTAssertFalse(pv.setZoomText("abc"))
        XCTAssertEqual(pv.pageOfText(visiblePage: 1, language: .en), "Page 2 of 5")
        let f = pv.pageFrame(1)
        XCTAssertEqual(f.y, (792 + 40 / 0.75) * 0.75, accuracy: 0.001)
        pv.fitAll()
        XCTAssertGreaterThanOrEqual(pv.columnCount, 1)
        XCTAssertTrue(pv.toolbarCommands.contains("Action.ExportToHTML"))
        XCTAssertEqual(PrintPreviewModel(printable: FakePrintable(1), store: store).layout, .column, "layout remembered")
    }

    func testPaginationMath() {
        // client height = 70 / 0.7 = 100.
        let starts = Pagination.htmlPageStarts(blocks: [(0, 40), (40, 40), (80, 40), (120, 30), (150, 250)], imageableHeight: 70)
        XCTAssertEqual(starts, [0, 80, 180, 280, 380], "a box taller than a page is printed across pages")
        XCTAssertEqual(Pagination.tablePages(rowHeights: [10, 10, 10, 10, 10], headerHeight: 5, pageHeight: 26), [0..<2, 2..<4, 4..<5])
        XCTAssertEqual(Pagination.tableColumnBands(columnWidths: [10, 30, 30, 30], pageWidth: 75, repeatFirst: 1), [[0, 1, 2], [0, 3]])
        XCTAssertEqual(Pagination.partCount(pageSize: "A4x3"), 3)
        XCTAssertEqual(Pagination.partCount(pageSize: "A4"), 1)
        let portrait = Pagination.diagramSheets(partCounts: [1, 2], orientation: .portrait)
        XCTAssertEqual(portrait.count, 2)
        XCTAssertEqual(portrait[0].map(\.diagram), [0, 1])
        XCTAssertEqual(portrait[1].map(\.part), [1])
        XCTAssertEqual(Pagination.diagramSheets(partCounts: [1, 2], orientation: .landscape).count, 3)
    }

    func testExportCoordinator() throws {
        final class Writer: ExportHandler {
            func export(_ printable: WorkspacePrintable?, to url: URL) throws { try Data("x".utf8).write(to: url) }
        }
        let store = InMemoryPreferenceStore()
        let c = ExportCoordinator(store: store)
        c.register(Writer(), for: .html)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-exp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try c.export(nil, target: .html, to: dir.appendingPathComponent("report"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("report.html").path))
        XCTAssertEqual(c.suggestedURL(for: .html)?.lastPathComponent, "report.html")
        XCTAssertThrowsError(try c.export(nil, target: .docx, to: dir.appendingPathComponent("r")))
    }

    func testActionCatalogConsistency() {
        let c = AppActionCatalog.standard
        XCTAssertEqual(c.menus.map(\.name), ["File", "Edit", "View", "IDEF0", "Tools", "Help"])
        XCTAssertEqual(Set(c.actions.map(\.command)).count, c.actions.count, "unique commands")
        func referenced(_ items: [AppMenuItem]) -> [String] {
            items.flatMap { item -> [String] in
                switch item {
                case .action(let a): return [a]
                case .submenu(let m): return referenced(m.items)
                default: return []
                }
            }
        }
        for m in c.menus { for a in referenced(m.items) { XCTAssertNotNil(c.action(a), a) } }
        for t in c.toolbars { for a in referenced(t.items) { XCTAssertNotNil(c.action(a), a) } }
        for a in c.actions where a.stringTable == .global {
            XCTAssertNotNil(WorkspaceStrings.lookup(a.command, language: .en), "missing string \(a.command)")
        }
        for m in c.menus where m.stringTable == .global {
            XCTAssertNotNil(WorkspaceStrings.lookup(m.titleKey, language: .en), m.titleKey)
        }
        XCTAssertEqual(c.action("FileSave")?.shortcut, "Cmd+S")
        XCTAssertEqual(c.action("Action.Print")?.level, .view)
        XCTAssertEqual(c.workspaces.first?.shortcut, "Cmd+Shift+1")
        XCTAssertEqual(c.views(in: "Workspace.Qualifiers").first { $0.id == "AttributePullView" }?.swiftModel, "AttributeListModel")
    }

    func testCommandStateUndoRedo() {
        RamusAttributes.registerPlugins()
        let d = RamusDocument.new(session: false)
        doc = d
        let state = AppCommandState(engine: d.engine)
        defer { state.close() }
        XCTAssertFalse(state.canUndo)
        d.engine.startUserTransaction()
        let q = d.engine.createQualifier(); q.name = "Q"; d.engine.updateQualifier(q)
        d.engine.commitUserTransaction()
        XCTAssertTrue(state.canUndo)
        XCTAssertTrue(state.isEnabled(AppActionCatalog.standard.action("Undo")!))
        XCTAssertFalse(state.isEnabled(AppActionCatalog.standard.action("Action.Print")!))
        state.activeViewCommands = ["Action.Print"]
        XCTAssertTrue(state.isEnabled(AppActionCatalog.standard.action("Action.Print")!))
        state.undo()
        XCTAssertNil(d.engine.qualifier(withId: q.id))
        XCTAssertTrue(state.canRedo)
        state.redo()
        XCTAssertNotNil(d.engine.qualifier(withId: q.id))
    }

    func testUndoViewHistory() {
        RamusAttributes.registerPlugins()
        let d = RamusDocument.new(session: false)
        doc = d
        var current = UndoViewLocation(openCommand: "OpenQualifier", objectId: 1, workspace: "Workspace.Qualifiers")
        let h = UndoViewHistory(engine: d.engine) { current }
        defer { h.close() }
        var navigated: [UndoViewLocation] = []
        h.onNavigate = { navigated.append($0) }
        d.engine.startUserTransaction()
        let q = d.engine.createQualifier(); q.name = "A"; d.engine.updateQualifier(q)
        d.engine.commitUserTransaction()
        current = UndoViewLocation(openCommand: "OpenIDEF0Diagram", objectId: 2, workspace: "Workspace.IDEF0")
        d.engine.undoUserTransaction()
        XCTAssertEqual(navigated.last?.openCommand, "OpenQualifier")
        d.engine.redoUserTransaction()
        XCTAssertEqual(navigated.last?.workspace, "Workspace.Qualifiers")
    }

    func testProjectPreferencesPersistAndUndo() throws {
        RamusAttributes.registerPlugins()
        let d = RamusDocument.new(session: false)
        doc = d
        let e = d.engine
        e.startUserTransaction()
        let a = e.createAttribute(AttributeType(pluginName: "Core", typeName: "Text")); a.name = "Name"; e.updateAttribute(a)
        let b = e.createAttribute(AttributeType(pluginName: "Core", typeName: "Double")); b.name = "Cost"; e.updateAttribute(b)
        let q = e.createQualifier(); q.name = "Owners"; e.updateQualifier(q)
        e.commitUserTransaction()
        let m = ProjectPreferencesModel(engine: e, language: .en)
        XCTAssertTrue(m.spellCheck)
        XCTAssertEqual(m.dictionaryId, "en_GB")
        XCTAssertFalse(m.showsOwnersPage)
        m.spellCheck = false
        m.dictionaryId = "uk_UA"
        m.setAutoAdd(a.id, selected: true)
        m.setAutoAdd(b.id, selected: true)
        XCTAssertEqual(m.attributeForNameOptions.map(\.attributeId), [a.id], "only text attributes can be the name")
        m.attributeForNameId = a.id
        m.save()
        let ps = e.properties(path: SpellSettings.path)
        XCTAssertEqual(ps["SPELL_CHECK"], "0")
        XCTAssertEqual(ps["LANGUAGE"], "Ukrainian")
        let auto = e.properties(path: AutochangePlugin.AUTO_ADD_ATTRIBUTES)
        XCTAssertEqual(auto["AUTO_ADD_ATTRIBUTE_IDS"], "\(a.id) \(b.id) ")
        XCTAssertEqual(auto["ATTRIBUTE_FOR_NAME"], String(a.id))
        let again = ProjectPreferencesModel(engine: e, language: .ru)
        XCTAssertFalse(again.spellCheck)
        XCTAssertEqual(again.dictionaryId, "uk_UA", "display name stored by an English UI is recognised in Russian")
        e.undoUserTransaction()
        XCTAssertTrue(SpellSettings.isSpellCheck(engine: e))
        XCTAssertNil(e.properties(path: AutochangePlugin.AUTO_ADD_ATTRIBUTES)["ATTRIBUTE_FOR_NAME"])
    }

    func testNewProjectWizard() throws {
        final class Creator: NewProjectCreator {
            var received: NewProjectData?
            func createProject(_ data: NewProjectData, engine: Engine) throws -> Int {
                received = data
                let q = engine.createQualifier(); q.name = data.modelName; engine.updateQualifier(q)
                return q.id
            }
        }
        RamusAttributes.registerPlugins()
        let d = RamusDocument.new(session: false)
        doc = d
        let w = NewProjectWizardModel(language: .en)
        XCTAssertEqual(w.title, "Master \"Project options\"")
        XCTAssertEqual(w.stepText, "Step 1 Of 5")
        XCTAssertFalse(w.canGoBack)
        w.setValue("Me", for: "autor:")
        w.setValue(" Docs ", for: "clasificator1:")
        w.setValue("Docs", for: "clasificator2:")
        w.setValue("People", for: "clasificator3:")
        w.diagramType = .dfd
        for _ in 0..<10 { w.next() }
        XCTAssertTrue(w.isOwnersStep)
        XCTAssertEqual(w.catalogs, ["Docs", "People"])
        w.setOwner("People", true)
        let c = Creator()
        let id = try w.finish(engine: d.engine, creator: c)
        XCTAssertEqual(c.received?.modelName, "Activity boxes")
        XCTAssertEqual(c.received?.owners, ["People"])
        XCTAssertEqual(c.received?.diagramType, .dfd)
        XCTAssertEqual(d.engine.qualifier(withId: id)?.name, "Activity boxes")
    }
}
