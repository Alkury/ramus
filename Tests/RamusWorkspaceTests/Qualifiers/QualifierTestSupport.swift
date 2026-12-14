// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Test helpers for the qualifier view-models.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

/// Base class: an in-memory document per test, closed in tearDown.
class QualifierTestCase: XCTestCase {
    var doc: RamusDocument!
    var engine: TransactionalEngine { doc.engine }
    var rules: AccessRules { doc.accessRules }
    private var sessionsBefore: Set<URL> = []

    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/Enterprise activity.rsf")

    override func setUp() {
        super.setUp()
        RamusAttributes.registerPlugins()
        sessionsBefore = Self.sessionFolders()
        doc = RamusDocument.new(providers: [SimpleAttributePluginSuit()], session: false)
        ElementClipboard.content = nil
    }

    override func tearDown() {
        doc?.close()
        doc = nil
        for url in Self.sessionFolders().subtracting(sessionsBefore) { try? FileManager.default.removeItem(at: url) }
        super.tearDown()
    }

    static func sessionFolders() -> Set<URL> {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: FileIEngineImpl.sessionsPath,
                                                                 includingPropertiesForKeys: nil)) ?? []
        return Set(dirs)
    }

    func openFixture() throws {
        doc.close()
        doc = try RamusDocument.open(url: Self.fixture, providers: [SimpleAttributePluginSuit()],
                                     ignoreFileVersion: true, session: true)
    }

    /// A user catalog created the way the GUI does (an element of the Catalogs qualifier).
    @discardableResult
    func makeQualifier(_ name: String, extra: [AttributeType] = []) -> Qualifier {
        engine.startUserTransaction()
        let q = engine.createQualifier()
        q.name = name
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        a.name = name + " name"
        engine.updateAttribute(a)
        q.attributes.append(a)
        for (i, t) in extra.enumerated() {
            let x = engine.createAttribute(t)
            x.name = "\(name) \(t.typeName) \(i)"
            engine.updateAttribute(x)
            q.attributes.append(x)
        }
        q.attributeForName = a.id
        engine.updateQualifier(q)
        engine.commitUserTransaction()
        return engine.qualifier(withId: q.id)!
    }

    /// Adds `names` as elements (top level, in order) through a model; returns ids.
    @discardableResult
    func addElements(_ model: ElementTableModel, _ names: [String], parent: Int? = nil) -> [Int] {
        var ids: [Int] = []
        for n in names {
            if let p = parent { model.select(elementIds: [p]); ids.append(model.addChildElement()!) } else {
                model.selection = []
                model.leadSelection = nil
                ids.append(model.addElement()!)
            }
            XCTAssertEqual(model.rename(elementId: ids.last!, to: n, allowDuplicateName: true), .applied)
        }
        return ids
    }

    /// Outline "code name" of all rows (expanded fully) of a fresh RowSet.
    func freshOutline(_ q: Qualifier) -> [String] {
        let rs = RowSet(engine: engine, qualifier: q, attributes: q.attributes, readOnly: true)
        defer { rs.close() }
        return rs.allRows().map { "\($0.code) \($0.name)" }
    }

    /// Outline of a model's in-memory RowSet.
    func modelOutline(_ m: ElementTableModel) -> [String] {
        m.rowSet.allRows().map { "\($0.code) \($0.name)" }
    }

    func undo() { engine.undoUserTransaction() }
    func redo() { engine.redoUserTransaction() }
}
