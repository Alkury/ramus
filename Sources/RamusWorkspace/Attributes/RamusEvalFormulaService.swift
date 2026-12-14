// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Adapter of `WorkspaceFormulaService` onto RamusEval
// (com.ramussoft.eval.Eval / Util / EvalPlugin as used by com.ramussoft.gui.eval).

import Foundation
import RamusCore
import RamusEval

/// `WorkspaceFormulaService` backed by RamusEval. Engine-dependent operations (compile,
/// decompile, qualifier formulas, recalculation) need the Eval plugin initialized on the engine
/// (`RamusEval.registerPlugins()` before opening the document); parsing works without it.
public final class RamusEvalFormulaService: WorkspaceFormulaService {
    public unowned let engine: Engine

    public init(engine: Engine) {
        self.engine = engine
    }

    private var util: EvalUtil? { EvalUtil.utils(for: engine) }

    private func requiredUtil() throws -> EvalUtil {
        guard let u = util else { throw WorkspaceFormulaError.unavailable }
        return u
    }

    private func map(_ error: Error) -> WorkspaceFormulaError {
        if let e = error as? WorkspaceFormulaError { return e }
        if let e = error as? UnknownValuesError { return .unknownValues(e.values) }
        return .syntax(String(describing: error))
    }

    public func evaluateNumber(_ expression: String) throws -> Double {
        do {
            let eval = try Eval(expression)
            return try eval.calculate().doubleValue()
        } catch { throw map(error) }
    }

    public func decompile(formula: String, element: Element?) throws -> String {
        do { return try requiredUtil().decompile(formula: formula, element: element) } catch { throw map(error) }
    }

    public func compile(text: String, element: Element?, attribute: Attribute?) throws -> String {
        do { return try requiredUtil().compile(text: text, element: element, attribute: attribute) } catch { throw map(error) }
    }

    public func values(in formula: String) throws -> [String] {
        do { return try Eval(formula).getValues() } catch { throw map(error) }
    }

    public func functions(in formula: String) throws -> [String] {
        do { return try Eval(formula).getFunctions() } catch { throw map(error) }
    }

    public func isFunctionExists(_ name: String) -> Bool {
        if let u = util { return u.isFunctionExists(name) }
        return FunctionFactory.function(named: name) != nil
    }

    public var functionNames: [String] { FunctionFactory.builtinNames }

    public func reference(elementId: Int, attributeId: Int) -> String {
        EvalUtil.elementIdToValue(elementId, attributeId)
    }

    public func parseReference(_ value: String) -> (elementId: Int, attributeId: Int)? {
        guard let m = try? EvalUtil.toMetaValue(value) else { return nil }
        return (m.elementId, m.attributeId)
    }

    public func replaceValueNames(in formula: String, _ replacement: (String) -> String?) throws -> String {
        do {
            let eval = try Eval(formula)
            _ = eval.replaceValueNames { replacement($0) }
            return try eval.formulaText()
        } catch { throw map(error) }
    }

    public func qualifierFormulas(qualifier: Qualifier, elementName: String) -> [QualifierFormula] {
        guard let u = util else { return [] }
        var res: [QualifierFormula] = []
        for fp in EvalPlugin.functions(engine, qualifier: qualifier) {
            guard let f = fp.function else { continue }
            var text = (try? u.decompile(qualifier: qualifier, function: f)) ?? f
            if let replaced = try? replaceValueNames(in: text, { $0 == EvalUtil.elementVariable ? elementName : nil }) {
                text = replaced
            }
            res.append(QualifierFormula(qualifierAttributeId: fp.qualifierAttributeId,
                                        qualifierTableAttributeId: fp.qualifierTableAttributeId,
                                        function: text, autochange: fp.autochange != 0))
        }
        return res
    }

    public func setQualifierFormulas(qualifier: Qualifier, formulas: [QualifierFormula], elementName: String) throws {
        let u = try requiredUtil()
        var list: [FunctionPersistent] = []
        do {
            for f in formulas {
                let text = try replaceValueNames(in: f.function) { $0 == elementName ? EvalUtil.elementVariable : nil }
                let compiled = try u.compile(qualifier: qualifier, userFunction: text)
                list.append(FunctionPersistent(function: compiled, qualifierAttributeId: f.qualifierAttributeId,
                                               qualifierTableAttributeId: f.qualifierTableAttributeId,
                                               autochange: f.autochange ? 1 : 0))
            }
        } catch { throw map(error) }
        EvalPlugin.setFunctions(engine, qualifier: qualifier, list)
    }

    public func recalculate(elementId: Int, attributeId: Int) throws {
        guard let info = engine.calculateInfo(elementId: elementId, attributeId: attributeId),
              let plugin = EvalPlugin.plugin(for: engine), let r = plugin.recalculator else { return }
        do { try r.recalculate(info) } catch { throw map(error) }
    }
}
