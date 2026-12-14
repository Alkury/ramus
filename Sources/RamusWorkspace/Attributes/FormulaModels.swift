// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.eval.{SetFormulaDialog, FormulaEditor,
// EvalQualifierSetupEditor, EvalGUIPlugin}.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// Result of validating/applying a formula.
public enum FormulaApplyResult: Equatable {
    case applied
    /// Localised messages (`Eval.UnknowValue`, `Eval.UnknowFunction`, `Recursive.Link`, `Eval.Error`).
    case rejected([String])
}

/// Operators of `Eval.operations` (caret logic of `FormulaEditor`).
let formulaOperations = "^*/+-&|=<>!?:"

/// Model of the "Set formula" dialog (`Action.SetFormula`): one text field holding the formula of
/// one cell (element + attribute), filled by clicking cells/attributes elsewhere
/// (`insertReference`). OK compiles and stores it (one undo step); an empty text removes the
/// formula. The dialog is non-modal (Java), half the screen wide.
@Observable
public final class FormulaDialogModel {
    public let engine: Engine
    public let element: Element
    public let attribute: Attribute
    public let language: WorkspaceLanguage
    public let service: WorkspaceFormulaService?

    /// The formula in user form.
    public var text: String
    /// `CalculateInfo.autoRecalculate` (recalculate when sources change).
    public var autoRecalculate: Bool
    public private(set) var messages: [String] = []

    public init(engine: Engine, element: Element, attribute: Attribute, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                service: WorkspaceFormulaService? = nil) {
        self.engine = engine
        self.element = element
        self.attribute = attribute
        self.language = language
        let s = service ?? WorkspaceFormulaServices.service(for: engine)
        self.service = s
        let info = engine.calculateInfo(elementId: element.id, attributeId: attribute.id)
        autoRecalculate = info?.autoRecalculate ?? true
        if let f = info?.formula {
            let decompiled: String? = s.flatMap { try? $0.decompile(formula: f, element: element) }
            text = decompiled ?? f
        } else {
            text = ""
        }
    }

    public var title: String { WorkspaceStrings.string("Action.SetFormula", language: language) }

    /// Functions offered by a function list.
    public var functionNames: [String] { service?.functionNames ?? [] }

    private func s(_ key: String, _ args: Any...) -> String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string(key, language: language), args)
    }

    // MARK: Reference insertion (FormulaEditor)

    private static func addSlashes(_ s: String) -> String {
        var sb = ""
        for c in s {
            if c == "\\" || c == "." { sb.append("\\") }
            sb.append(c)
        }
        return sb
    }

    /// Java `createUserValue`: how a clicked cell is referenced (nil for the formula's own cell).
    public func userReference(element other: Element, attribute otherAttribute: Attribute) -> String? {
        if other.id == element.id {
            if otherAttribute.id == attribute.id { return nil }
            return FormulaDialogModel.addSlashes(otherAttribute.name)
        }
        let name = FormulaDialogModel.addSlashes(other.name)
        if name.isEmpty { return "E\(other.id)." + FormulaDialogModel.addSlashes(otherAttribute.name) }
        if other.qualifierId == element.qualifierId { return name + "." + FormulaDialogModel.addSlashes(otherAttribute.name) }
        let qName = engine.qualifier(withId: other.qualifierId)?.name ?? ""
        return FormulaDialogModel.addSlashes(qName) + "." + name + "." + FormulaDialogModel.addSlashes(otherAttribute.name)
    }

    /// `Util.toCanonicalValue`: `[value]` with `]` escaped.
    public static func canonical(_ value: String) -> String {
        "[" + value.replacingOccurrences(of: "]", with: "\\]") + "]"
    }

    /// Java `isValueSetting()`: whether a click should insert a reference at `caret`.
    public func isValueSetting(caret: Int) -> Bool {
        let t = Array(text)
        if t.isEmpty { return true }
        var pos = caret
        if pos == 0 { return true }
        if pos >= t.count { pos -= 1 }
        if pos == t.count - 1 { return true }
        if t[pos] == "[" || t[pos] == "]" { return true }
        while pos >= 0 && (t[pos].isLetter || t[pos].isNumber || t[pos] == "_") {
            pos -= 1
            if pos >= 0 && t[pos] == "[" { return true }
        }
        return false
    }

    /// Java listener of `ACTIVATE_ATTRIBUTE` / `ACTIVATE_TABLE_ATTRIBUTE`: inserts or replaces
    /// the reference around `caret`; returns the new caret position (nil when nothing inserted).
    @discardableResult
    public func insertReference(element other: Element, attribute otherAttribute: Attribute, caret: Int) -> Int? {
        guard isValueSetting(caret: caret), let user = userReference(element: other, attribute: otherAttribute) else { return nil }
        let value = FormulaDialogModel.canonical(user)
        var t = Array(text)
        var left = caret
        var right = left
        left -= 1
        if left < 0 { left += 1 }
        if !t.isEmpty {
            let probe = min(left, t.count - 1)
            if !formulaOperations.contains(t[probe]) {
                while left >= 0 && left < t.count && t[left] != "[" { left -= 1 }
                while right < t.count && t[right] != "]" { right += 1 }
            } else {
                left += 1
            }
        }
        left = max(0, min(left, t.count))
        right = max(0, min(right, t.count))
        let end = min(right + 1, t.count)
        let start = min(left, end)
        t.replaceSubrange(start..<end, with: Array(value))
        text = String(t)
        return start + value.count
    }

    // MARK: Apply (SetFormulaDialog.onOk)

    /// Validates and stores the formula (one user transaction). Empty text removes it.
    @discardableResult
    public func apply() -> FormulaApplyResult {
        messages = []
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            withAttributeTransaction(engine) {
                engine.setCalculateInfo(CalculateInfo(elementId: element.id, attributeId: attribute.id, formula: nil,
                                                      autoRecalculate: autoRecalculate))
            }
            return .applied
        }
        guard let service = service else {
            messages = [s("Eval.Error", text)]
            return .rejected(messages)
        }
        let compiled: String
        do {
            compiled = try service.compile(text: text, element: element, attribute: attribute)
        } catch WorkspaceFormulaError.unknownValues(let values) {
            messages = values.map { s("Eval.UnknowValue", $0) }
            return .rejected(messages)
        } catch {
            messages = [s("Eval.Error", text)]
            return .rejected(messages)
        }
        do {
            for f in try service.functions(in: compiled) where !service.isFunctionExists(f) {
                messages = [s("Eval.UnknowFunction", f)]
                return .rejected(messages)
            }
            var rec = [service.reference(elementId: element.id, attributeId: attribute.id)]
            if try isRecursive(&rec, compiled, service) {
                messages = [s("Recursive.Link")]
                return .rejected(messages)
            }
        } catch {
            messages = [s("Eval.Error", text)]
            return .rejected(messages)
        }
        withAttributeTransaction(engine) {
            engine.setCalculateInfo(CalculateInfo(elementId: element.id, attributeId: attribute.id, formula: compiled,
                                                  autoRecalculate: autoRecalculate))
        }
        return .applied
    }

    /// Java `recCheck`.
    private func isRecursive(_ rec: inout [String], _ formula: String, _ service: WorkspaceFormulaService) throws -> Bool {
        for value in try service.values(in: formula) {
            if rec.contains(value) { return true }
            guard let meta = service.parseReference(value),
                  let info = engine.calculateInfo(elementId: meta.elementId, attributeId: meta.attributeId),
                  let f = info.formula else { continue }
            rec.append(service.reference(elementId: info.elementId, attributeId: info.attributeId))
            if try isRecursive(&rec, f, service) { return true }
            rec.removeLast()
        }
        return false
    }
}

/// One row of the qualifier "Formulas" tab.
public struct QualifierFormulaRow: Equatable, Sendable, Identifiable {
    /// `[Attribute]` or `[Table.Column]` (canonical).
    public var name: String
    public var attributeId: Int
    public var tableAttributeId: Int?
    /// Formula in user form; nil = none.
    public var function: String?
    /// `Qualifier.Autochange` column.
    public var autochange: Bool
    public var id: String { "\(attributeId)-\(tableAttributeId ?? -1)" }
}

/// Model of the qualifier preferences tab `Qualifier.Formulas` (Java `EvalQualifierSetupEditor`):
/// grid "OtherElement.Attribute" | "Qualifier.Formula" | "Qualifier.Autochange" (check box); one
/// row per attribute, Table attributes expand to one row per column. `errors()` validates
/// (`Eval.Error`, `Eval.UnknowValue`, `Eval.UnknowFunction`, `Recursive.Link`); `save()` stores.
@Observable
public final class QualifierFormulasModel {
    public let engine: Engine
    public let qualifier: Qualifier
    public let language: WorkspaceLanguage
    public let service: WorkspaceFormulaService?
    public var rows: [QualifierFormulaRow] = []

    public init(engine: Engine, qualifier: Qualifier, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                service: WorkspaceFormulaService? = nil) {
        self.engine = engine
        self.qualifier = qualifier
        self.language = language
        self.service = service ?? WorkspaceFormulaServices.service(for: engine)
        load()
    }

    /// Localised name of the current-element variable (`Eval.Element`, e.g. "ITEM").
    public var elementName: String { WorkspaceStrings.string("Eval.Element", language: language) }

    public var columnTitles: [String] {
        ["OtherElement.Attribute", "Qualifier.Formula", "Qualifier.Autochange"].map { WorkspaceStrings.string($0, language: language) }
    }

    public func load() {
        let formulas = service?.qualifierFormulas(qualifier: qualifier, elementName: elementName) ?? []
        var res: [QualifierFormulaRow] = []
        for a in qualifier.attributes {
            if a.attributeType.description == "Core.Table", let t = StandardAttributesPlugin.tableQualifier(engine, forAttribute: a) {
                for ta in t.attributes {
                    let f = formulas.first { $0.qualifierAttributeId == a.id && $0.qualifierTableAttributeId == ta.id }
                    res.append(QualifierFormulaRow(name: FormulaDialogModel.canonical(a.name + "." + ta.name), attributeId: a.id,
                                                   tableAttributeId: ta.id, function: f?.function, autochange: f?.autochange ?? false))
                }
            } else {
                let f = formulas.first { $0.qualifierAttributeId == a.id }
                res.append(QualifierFormulaRow(name: FormulaDialogModel.canonical(a.name), attributeId: a.id, tableAttributeId: nil,
                                               function: f?.function, autochange: f?.autochange ?? false))
            }
        }
        rows = res
    }

    /// Edits the formula cell (empty text removes the formula).
    public func setFunction(_ text: String, row: Int) {
        guard rows.indices.contains(row) else { return }
        rows[row].function = text.isEmpty ? nil : text
        if text.isEmpty { rows[row].autochange = false }
    }

    /// Edits the auto-recalculate check box (creates an empty formula holder like Java).
    public func setAutochange(_ on: Bool, row: Int) {
        guard rows.indices.contains(row) else { return }
        rows[row].autochange = on
        if rows[row].function == nil { rows[row].function = "" }
    }

    private func m(_ key: String, _ args: Any...) -> String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string(key, language: language), args)
    }

    /// Java `getErrors()`.
    public func errors() -> [String] {
        guard let service = service else { return [] }
        var list: [String] = []
        let active = rows.filter { $0.function != nil }
        var parsed: [String: [String]] = [:]
        for r in active {
            do { parsed[r.id] = try service.values(in: r.function ?? "") } catch { list.append(m("Eval.Error", r.function ?? "")) }
        }
        if !list.isEmpty { return list }
        for r in active {
            for value in parsed[r.id] ?? [] where !isKnown(value) { list.append(m("Eval.UnknowValue", value)) }
            if r.autochange { recCheck(r, active: active, parsed: parsed, stack: [], list: &list) }
            for f in (try? service.functions(in: r.function ?? "")) ?? [] where !service.isFunctionExists(f) {
                list.append(m("Eval.UnknowFunction", f))
            }
        }
        return list
    }

    /// Java `check`: attribute names of the qualifier, `Table.Column`, `Qualifier.Element.Attribute`.
    private func isKnown(_ value: String) -> Bool {
        let user = QualifierFormulasModel.userValue(value)
        if user == elementName { return true }
        if qualifier.attributes.contains(where: { $0.name == user }) { return true }
        let parts = user.split(separator: ".").map(String.init)
        if parts.count == 2 {
            for a in qualifier.attributes where a.attributeType.description == "Core.Table" && a.name == parts[0] {
                if let t = StandardAttributesPlugin.tableQualifier(engine, forAttribute: a), t.attributes.contains(where: { $0.name == parts[1] }) {
                    return true
                }
            }
        } else if parts.count == 3, let q = engine.qualifier(named: parts[0]), engine.element(named: parts[1], qualifierId: q.id) != nil {
            return q.attributes.contains { $0.name == parts[2] }
        }
        return false
    }

    /// `Util.toUserValue`: strips `[` `]` and escapes.
    static func userValue(_ value: String) -> String {
        var s = value
        if s.hasPrefix("[") && s.hasSuffix("]") && s.count >= 2 { s = String(s.dropFirst().dropLast()) }
        return s.replacingOccurrences(of: "\\]", with: "]")
    }

    private func recCheck(_ r: QualifierFormulaRow, active: [QualifierFormulaRow], parsed: [String: [String]],
                          stack: [Int], list: inout [String]) {
        if stack.contains(r.attributeId) {
            let msg = m("Recursive.Link")
            if !list.contains(msg) { list.append(msg) }
            return
        }
        let next = stack + [r.attributeId]
        for value in parsed[r.id] ?? [] {
            let user = QualifierFormulasModel.userValue(value)
            for a in qualifier.attributes where a.name == user {
                if let dep = active.first(where: { $0.attributeId == a.id && $0.autochange }) {
                    recCheck(dep, active: active, parsed: parsed, stack: next, list: &list)
                }
            }
        }
    }

    /// Java `save`: stores the formulas (callers run it inside the qualifier preferences
    /// transaction; standalone it is one undo step).
    public func save() throws {
        guard let service = service else { throw WorkspaceFormulaError.unavailable }
        let list = rows.compactMap { r -> QualifierFormula? in
            guard let f = r.function else { return nil }
            return QualifierFormula(qualifierAttributeId: r.attributeId, qualifierTableAttributeId: r.tableAttributeId ?? -1,
                                    function: f, autochange: r.autochange)
        }
        try withAttributeTransaction(engine) {
            try service.setQualifierFormulas(qualifier: qualifier, formulas: list, elementName: elementName)
        }
    }
}
