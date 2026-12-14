// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Seam for the formula engine used by com.ramussoft.gui.eval
// (Util.compile/decompile, Eval values/functions, EvalPlugin function attribute) and by
// DecimalFormatWithFix.parse (numbers typed as expressions).

import Foundation
import RamusCore

/// Errors reported by a formula service.
public enum WorkspaceFormulaError: Error, Equatable {
    /// Java `UnknownValuesException`: names that could not be resolved.
    case unknownValues([String])
    /// The expression could not be parsed or evaluated.
    case syntax(String)
    /// No formula service is installed.
    case unavailable
}

/// One formula of a qualifier (Java `FunctionPersistent` as edited by `EvalQualifierSetupEditor`),
/// in user form (attribute names, `Eval.Element` for the current element).
public struct QualifierFormula: Equatable, Sendable {
    public var qualifierAttributeId: Int
    /// Column of a Table attribute (-1 when the formula targets the attribute itself).
    public var qualifierTableAttributeId: Int
    public var function: String
    /// "Auto recalculate" flag (Java `autochange != 0`).
    public var autochange: Bool
    public init(qualifierAttributeId: Int, qualifierTableAttributeId: Int = -1, function: String, autochange: Bool = false) {
        self.qualifierAttributeId = qualifierAttributeId
        self.qualifierTableAttributeId = qualifierTableAttributeId
        self.function = function
        self.autochange = autochange
    }
}

/// What the attribute editors need from the formula engine (RamusEval). Formula text in the
/// engine (`CalculateInfo.formula`) is the compiled form (`E<id>A<id>` references); users see the
/// decompiled form (`[Qualifier.Element.Attribute]`).
public protocol WorkspaceFormulaService: AnyObject {
    /// Java `DecimalFormatWithFix.parse` → `new Eval(s).calculate().numberValue()`.
    func evaluateNumber(_ expression: String) throws -> Double
    /// Java `Util.decompile(formula, element)`.
    func decompile(formula: String, element: Element?) throws -> String
    /// Java `Util.compile(text, element, attribute)`; throws `.unknownValues`.
    func compile(text: String, element: Element?, attribute: Attribute?) throws -> String
    /// Java `new Eval(formula).getValues()` (variable names, canonical form without brackets).
    func values(in formula: String) throws -> [String]
    /// Java `new Eval(formula).getFunctions()`.
    func functions(in formula: String) throws -> [String]
    /// Java `Util.isFunctionExists(name)`.
    func isFunctionExists(_ name: String) -> Bool
    /// Built-in and script function names (for a function list).
    var functionNames: [String] { get }
    /// Java `Util.toValue(elementId, attributeId)` → `E<e>A<a>`.
    func reference(elementId: Int, attributeId: Int) -> String
    /// Java `Util.toMetaValue(value)`.
    func parseReference(_ value: String) -> (elementId: Int, attributeId: Int)?
    /// Java `Eval.replaceValueNames(...)` + `toString()`.
    func replaceValueNames(in formula: String, _ replacement: (String) -> String?) throws -> String
    /// Qualifier formulas (EvalPlugin function attribute), decompiled, `ELEMENT` shown as `elementName`.
    func qualifierFormulas(qualifier: Qualifier, elementName: String) -> [QualifierFormula]
    /// Compiles (`elementName` → `ELEMENT`) and stores the qualifier formulas.
    func setQualifierFormulas(qualifier: Qualifier, formulas: [QualifierFormula], elementName: String) throws
    /// Recalculates one formula cell (RecalculateDialog / SetFormula OK).
    func recalculate(elementId: Int, attributeId: Int) throws
}

/// Where models find the formula service of an engine (one per engine; RamusEval or a test
/// double installs it). `defaultFactory` is used when nothing was installed for an engine.
public enum WorkspaceFormulaServices {
    private struct Entry {
        weak var engine: AnyObject?
        let service: WorkspaceFormulaService
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var services: [ObjectIdentifier: Entry] = [:]
    /// Factory creating the service for an engine (default: the RamusEval adapter).
    nonisolated(unsafe) public static var defaultFactory: ((Engine) -> WorkspaceFormulaService?)? = { engine in
        RamusEvalFormulaService(engine: engine)
    }

    public static func install(_ service: WorkspaceFormulaService?, for engine: Engine) {
        lock.lock(); defer { lock.unlock() }
        services = services.filter { $0.value.engine != nil }
        services[ObjectIdentifier(engine)] = service.map { Entry(engine: engine, service: $0) }
    }

    public static func service(for engine: Engine) -> WorkspaceFormulaService? {
        lock.lock()
        if let e = services[ObjectIdentifier(engine)], e.engine === engine { lock.unlock(); return e.service }
        lock.unlock()
        guard let s = defaultFactory?(engine) else { return nil }
        install(s, for: engine)
        return s
    }

    /// Drop the service when a document closes.
    public static func remove(for engine: Engine) { install(nil, for: engine) }
}
