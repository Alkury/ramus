// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Test support of the attribute editor models.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

/// Base class: one in-memory document (no session folder) per test, closed in tearDown.
class AttributeEditorTestCase: XCTestCase {
    var doc: RamusDocument!
    var engine: TransactionalEngine { doc.engine }
    let language = WorkspaceLanguage.en
    private var sessionsBefore: Set<URL> = []

    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/Enterprise activity.rsf")

    override func setUp() {
        super.setUp()
        RamusAttributes.registerPlugins()
        sessionsBefore = Self.sessionFolders()
        doc = RamusDocument.new(session: false)
        WorkspaceStrings.defaultLanguage = .en
    }

    override func tearDown() {
        if let d = doc { WorkspaceFormulaServices.remove(for: d.engine) }
        doc?.close()
        doc = nil
        for url in Self.sessionFolders().subtracting(sessionsBefore) { try? FileManager.default.removeItem(at: url) }
        super.tearDown()
    }

    static func sessionFolders() -> Set<URL> {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Ramus/sessions")
        return Set((try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [])
    }

    func openFixture() throws {
        doc?.close()
        doc = try RamusDocument.open(url: Self.fixture, providers: [SimpleAttributePluginSuit()], ignoreFileVersion: true, session: false)
    }

    /// Creates (one transaction) a qualifier with a name attribute plus attributes of `types`.
    @discardableResult
    func makeQualifier(_ name: String, types: [String] = []) -> (Qualifier, [Attribute]) {
        engine.startUserTransaction()
        let q = engine.createQualifier()
        q.name = name
        let nameAttr = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        nameAttr.name = name + " name"
        engine.updateAttribute(nameAttr)
        var attrs = [nameAttr]
        for (i, t) in types.enumerated() {
            let parts = t.split(separator: ".")
            let a = engine.createAttribute(AttributeType(pluginName: String(parts[0]), typeName: String(parts[1])))
            a.name = "\(name) \(parts[1]) \(i)"
            engine.updateAttribute(a)
            attrs.append(a)
        }
        q.attributes = attrs
        q.attributeForName = nameAttr.id
        engine.updateQualifier(q)
        engine.commitUserTransaction()
        return (engine.qualifier(withId: q.id)!, attrs)
    }

    func makeElement(_ q: Qualifier, name: String) -> Element {
        engine.startUserTransaction()
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: q.attributes[0], value: name)
        engine.commitUserTransaction()
        return engine.element(withId: e.id)!
    }

    func context(_ a: Attribute, _ e: Element?) -> AttributeEditingContext {
        AttributeEditingContext(engine: engine, attribute: a, element: e, language: language)
    }

    func editor(_ a: Attribute) -> AttributeEditorModel { AttributeEditorRegistry.shared.editor(for: a.attributeType) }

    /// Parses `text` with the attribute's editor and applies it in one transaction.
    func applyText(_ text: String, _ a: Attribute, _ e: Element, file: StaticString = #filePath, line: UInt = #line) {
        let ctx = context(a, e)
        let ed = editor(a)
        let original = ed.fieldValue(from: engine.attributeValue(element: e, attribute: a), context: ctx)
        guard case .value(let v) = ed.parse(text, original: original, context: ctx) else {
            XCTFail("could not parse \(text)", file: file, line: line); return
        }
        withAttributeTransaction(engine) { ed.apply(v, context: ctx) }
    }

    func display(_ a: Attribute, _ e: Element) -> String {
        editor(a).displayText(engine.attributeValue(element: e, attribute: a), context: context(a, e))
    }

    func undo() { engine.undoUserTransaction() }
    func redo() { engine.redoUserTransaction() }
}

/// A formula service double: references are `[name]` of attributes of the same element,
/// compiled to `E<e>A<a>`.
final class StubFormulaService: WorkspaceFormulaService {
    let engine: Engine
    var storedQualifierFormulas: [Int: [QualifierFormula]] = [:]
    init(engine: Engine) { self.engine = engine }

    func evaluateNumber(_ expression: String) throws -> Double {
        let e = NSExpression(format: expression)
        guard let n = e.expressionValue(with: nil, context: nil) as? NSNumber else { throw WorkspaceFormulaError.syntax(expression) }
        return n.doubleValue
    }

    private func tokens(_ formula: String) -> [String] {
        var res: [String] = []
        var cur: String?
        for c in formula {
            if c == "[" { cur = "" } else if c == "]" { if let s = cur { res.append(s) }; cur = nil } else if cur != nil { cur!.append(c) }
        }
        return res
    }

    func decompile(formula: String, element: Element?) throws -> String {
        var s = formula
        for t in tokens(formula) {
            if let m = parseReference(t), let a = engine.attribute(withId: m.attributeId) { s = s.replacingOccurrences(of: "[\(t)]", with: "[\(a.name)]") }
        }
        return s
    }

    func compile(text: String, element: Element?, attribute: Attribute?) throws -> String {
        guard let element = element, let q = engine.qualifier(withId: element.qualifierId) else { throw WorkspaceFormulaError.unavailable }
        var s = text
        var unknown: [String] = []
        for t in tokens(text) {
            if let a = q.attributes.first(where: { $0.name == t }) {
                s = s.replacingOccurrences(of: "[\(t)]", with: "[E\(element.id)A\(a.id)]")
            } else { unknown.append(t) }
        }
        if !unknown.isEmpty { throw WorkspaceFormulaError.unknownValues(unknown) }
        if s.filter({ $0 == "(" }).count != s.filter({ $0 == ")" }).count { throw WorkspaceFormulaError.syntax(s) }
        return s
    }

    func values(in formula: String) throws -> [String] { tokens(formula) }

    func functions(in formula: String) throws -> [String] {
        let r = try NSRegularExpression(pattern: "([A-Za-z_]+)\\(")
        let ns = formula as NSString
        return r.matches(in: formula, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    func isFunctionExists(_ name: String) -> Bool { ["sum", "max", "min"].contains(name) }
    var functionNames: [String] { ["max", "min", "sum"] }
    func reference(elementId: Int, attributeId: Int) -> String { "E\(elementId)A\(attributeId)" }

    func parseReference(_ value: String) -> (elementId: Int, attributeId: Int)? {
        guard value.hasPrefix("E"), let a = value.firstIndex(of: "A"),
              let e = Int(value[value.index(after: value.startIndex)..<a]), let at = Int(value[value.index(after: a)...]) else { return nil }
        return (e, at)
    }

    func replaceValueNames(in formula: String, _ replacement: (String) -> String?) throws -> String {
        var s = formula
        for t in tokens(formula) { if let r = replacement(t) { s = s.replacingOccurrences(of: "[\(t)]", with: "[\(r)]") } }
        return s
    }

    func qualifierFormulas(qualifier: Qualifier, elementName: String) -> [QualifierFormula] { storedQualifierFormulas[qualifier.id] ?? [] }
    func setQualifierFormulas(qualifier: Qualifier, formulas: [QualifierFormula], elementName: String) throws {
        storedQualifierFormulas[qualifier.id] = formulas
    }
    func recalculate(elementId: Int, attributeId: Int) throws {}
}
