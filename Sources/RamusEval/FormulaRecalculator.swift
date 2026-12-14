// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of the recalculation logic of com.ramussoft.core.attribute.standard.EvalPlugin
// (listeners on attribute/element/qualifier/formula/script changes, qualifier formula
// calculation, delete warnings and element replacement). The engine events are delivered by the
// phase-2 wiring calling the corresponding methods; everything else goes through `FormulaEngine`.
//
// Recalculation order is depth-first and event driven, exactly as in Java: writing a result
// through `setAttributeValue` makes the engine fire attribute-changed, which (via the wiring)
// re-enters `attributeChanged` for the written cell. A per-thread stack of cells being
// recalculated stops cycles: a cell already on the stack is not recalculated again, so a cycle
// A -> B -> A evaluates A, then B, then A once more and stops.

import Foundation
import RamusCore

public final class FormulaRecalculator {
    public let engine: FormulaEngine
    public let util: EvalUtil
    /// EvalPlugin.DISABLE_RECALC
    public var disableRecalc = false

    private let stackKey: String

    public init(engine: FormulaEngine, util: EvalUtil? = nil) {
        self.engine = engine
        self.util = util ?? EvalUtil(model: engine)
        self.stackKey = "RamusEval.FormulaRecalculator.\(UUID().uuidString)"
    }

    private final class Stack { var items: [MetaValue] = [] }

    private var currentStack: Stack {
        let dict = Thread.current.threadDictionary
        if let s = dict[stackKey] as? Stack { return s }
        let s = Stack()
        dict[stackKey] = s
        return s
    }

    // MARK: event handlers (wired to engine listeners in phase 2)

    /// ElementAttributeListener.attributeChanged for all qualifiers. `element == nil` means the
    /// attribute changed for every element (all elements of qualifiers having it are rechecked).
    /// Errors of auto-recalculated qualifier formulas propagate (after the error text has been
    /// written), as in Java.
    public func attributeChanged(element: FormulaElement?, attribute: FormulaAttribute, isJournaled: Bool = false) throws {
        if isJournaled || disableRecalc { return }
        if let element {
            try recalculateElement(element, attribute)
            return
        }
        var allElements: [FormulaElement] = []
        for qualifier in engine.qualifiers() where qualifier.formulaAttributes.contains(where: { $0.id == attribute.id }) {
            allElements += engine.elements(qualifierId: qualifier.id)
        }
        for e in allElements { try recalculateElement(e, attribute) }
    }

    private func recalculateElement(_ element: FormulaElement, _ attribute: FormulaAttribute) throws {
        let metaValue = MetaValue(elementId: element.id, attributeId: attribute.id)
        let stack = currentStack
        if stack.items.contains(metaValue) { return }
        stack.items.append(metaValue)
        defer { stack.items.removeLast() }

        for info in engine.dependences(elementId: element.id, attributeId: attribute.id, autoRecalculateOnly: true) {
            try recalculate(info)
        }

        for dep in engine.functionDependences() where dep.sourceElementId == element.id {
            if let qualifier = engine.qualifier(id: dep.qualifierId), engine.attribute(id: dep.attributeId) != nil {
                if engine.hasQualifierElement(qualifierId: qualifier.id) {
                    for child in engine.elements(qualifierId: qualifier.id) {
                        try recalculateInQualifier(
                            attributeValue: EvalUtil.elementIdToValue(element.id, attribute.id),
                            tableElement: nil, functionsQualifierId: qualifier.id, resElement: child)
                    }
                }
            }
        }

        if !engine.hasQualifierElement(qualifierId: element.qualifierId) {
            guard let qualifier = engine.qualifier(id: element.qualifierId),
                  engine.isTableQualifier(qualifier) else { return }
            guard let parent = engine.parentElement(ofTableElement: element) else { return }
            guard let main = engine.qualifier(id: parent.qualifierId) else { return }
            guard let tableAttribute = main.formulaAttributes.first(where: { engine.tableQualifierName(of: $0) == qualifier.name })
            else { return }
            if engine.hasQualifierElement(qualifierId: parent.qualifierId) {
                if let idAttribute = engine.tableElementIdAttribute(), idAttribute.id == attribute.id {
                    try recalculateInQualifier(attributeValue: nil, tableElement: element,
                                               functionsQualifierId: parent.qualifierId, resElement: parent)
                } else {
                    try recalculateInQualifier(
                        attributeValue: EvalUtil.tableAttributeToValue(tableAttribute.id, attribute.id),
                        tableElement: element, functionsQualifierId: parent.qualifierId, resElement: parent)
                }
            }
            return
        }

        try recalculateInQualifier(attributeValue: EvalUtil.attributeIdToValue(attribute.id), tableElement: nil,
                                   functionsQualifierId: element.qualifierId, resElement: element)
    }

    /// ElementListener.elementCreated: applies auto-change qualifier formulas to a new element.
    public func elementCreated(_ newElement: FormulaElement, isJournaled: Bool = false) throws {
        if isJournaled { return }
        if !engine.hasQualifierElement(qualifierId: newElement.qualifierId) { return }
        let qualifier = try required(engine.qualifier(id: newElement.qualifierId))
        for fp in engine.qualifierFunctions(qualifierId: newElement.qualifierId) where fp.autochange != 0 {
            let eval = try Eval(try required(fp.function))
            do {
                try util.fillAttributes(eval, qualifier: qualifier, element: newElement, tableAttribute: nil,
                                        tableQualifier: nil, tableElement: nil, toUserValue: true)
                try util.fillResult(attributeId: fp.qualifierAttributeId, eval: eval, element: newElement)
            } catch {
                try util.fillResult(attributeId: fp.qualifierAttributeId, error: error, element: newElement)
                throw error
            }
        }
    }

    /// ElementListener.beforeElementDeleted (only for real deletions, not replacements):
    /// references to the element in element formulas become NULL, its own formulas are removed,
    /// and qualifier formulas referencing it get `NULL` instead.
    public func beforeElementDeleted(_ oldElement: FormulaElement, isJournaled: Bool = false, isReplacement: Bool = false) throws {
        if isJournaled || isReplacement { return }
        let qualifier = try required(engine.qualifier(id: oldElement.qualifierId))
        for attribute in qualifier.formulaAttributes {
            try removeAttributeFromCalculateInfo(element: oldElement, attribute: attribute)
            if var info = engine.calculateInfo(elementId: oldElement.id, attributeId: attribute.id) {
                info.formula = nil
                try engine.setCalculateInfo(info)
            }
        }

        var qualifiers: [Int] = []
        // Java: startsWith("E" + id), which also matches longer ids with the same prefix.
        let start = EvalUtil.elementPrefix + String(oldElement.id)
        for dep in engine.functionDependences() where dep.sourceElementId == oldElement.id {
            let q = dep.qualifierId
            if qualifiers.contains(q) { continue }
            qualifiers.append(q)
            let fpl = engine.qualifierFunctions(qualifierId: q)
            for i in fpl.indices {
                do {
                    let eval = try Eval(try required(fpl[i].function))
                    eval.replaceValueNames { $0.hasPrefix(start) ? "NULL" : $0 }
                    fpl[i].function = try eval.formulaText()
                } catch {
                    // Java printed the stack trace and kept the formula.
                }
            }
            try engine.setQualifierFunctions(qualifierId: q, fpl)
        }
    }

    /// QualifierListener.beforeQualifierUpdated: attributes removed from a qualifier are dropped
    /// from element formulas (NULL) and qualifier formulas referencing them.
    public func beforeQualifierUpdated(old: FormulaQualifier, new: FormulaQualifier) throws {
        let rem = old.formulaAttributes.filter { a in !new.formulaAttributes.contains { $0.id == a.id } }
        if rem.isEmpty { return }
        let list = engine.elements(qualifierId: old.id)
        for attribute in rem {
            for element in list {
                try removeAttributeFromCalculateInfo(element: element, attribute: attribute)
                if var info = engine.calculateInfo(elementId: element.id, attributeId: attribute.id) {
                    info.formula = nil
                    try engine.setCalculateInfo(info)
                }
            }
            let end = EvalUtil.attributePrefix + String(attribute.id)
            for dep in engine.functionDependences() where dep.sourceAttributeId == attribute.id {
                guard engine.element(id: dep.sourceElementId)?.qualifierId == new.id else { continue }
                let fpl = engine.qualifierFunctions(qualifierId: dep.qualifierId)
                for i in fpl.indices {
                    let eval = try Eval(try required(fpl[i].function))
                    eval.replaceValueNames { $0.hasSuffix(end) ? "NULL" : $0 }
                    fpl[i].function = try eval.formulaText()
                }
                try engine.setQualifierFunctions(qualifierId: dep.qualifierId, fpl)
            }
        }
    }

    /// QualifierListener.qualifierDeleted: drops the qualifier's function dependence records.
    public func qualifierDeleted(_ qualifier: FormulaQualifier) {
        for dep in engine.functionDependences() where dep.qualifierId == qualifier.id {
            engine.deleteFunctionDependence(recordId: dep.recordId)
        }
    }

    /// Attribute listener on the qualifiers-qualifier for the FunctionAttribute: the qualifier's
    /// formula list changed. Rebuilds the function dependence records and recalculates every
    /// auto-change formula for all elements.
    public func qualifierFunctionsChanged(qualifierId: Int, newFunctions: [FunctionPersistent]?,
                                          isJournaled: Bool = false) throws {
        if isJournaled { return }
        let q = try required(engine.qualifier(id: qualifierId))
        let deps = engine.functionDependences()
        var deleted = Set<Int>()
        for qa in q.formulaAttributes {
            for dep in deps where (dep.attributeId == qa.id || dep.attributeId == -1) && dep.qualifierId == q.id {
                if deleted.insert(dep.recordId).inserted {
                    engine.deleteFunctionDependence(recordId: dep.recordId)
                }
            }
        }
        guard let newFunctions else { return }
        for fp in newFunctions where fp.autochange != 0 {
            let eval = try Eval(try required(fp.function))
            for value in try util.toMetaValues(eval.getValues()) {
                guard let value else { continue }
                engine.addFunctionDependence(sourceElementId: value.elementId, sourceAttributeId: value.attributeId,
                                             qualifierId: q.id, attributeId: fp.qualifierAttributeId)
            }
            try recalculateQualifierAttribute(q, fp)
        }
    }

    /// FormulaListener.formulaChanged.
    public func formulaChanged(_ newFormula: CalculateInfo, isJournaled: Bool = false) throws {
        if isJournaled { return }
        try recalculate(newFormula)
    }

    /// FunctionsChangeListener (project scripts changed): recalculates auto-change qualifier
    /// formulas and element formulas whose text mentions one of the functions.
    public func functionsChanged(_ event: FunctionsChangeEvent) throws {
        for function in event.functionNames {
            for q in engine.qualifiers() where engine.hasQualifierElement(qualifierId: q.id) {
                for fp in engine.qualifierFunctions(qualifierId: q.id) where fp.autochange == 1 && (fp.function ?? "").contains(function) {
                    try recalculateQualifierAttribute(q, fp)
                }
            }
        }
        for function in event.functionNames {
            for info in engine.findCalculateInfos(containing: function, autoRecalculateOnly: true) {
                try recalculate(info)
            }
        }
    }

    // MARK: calculation

    /// EvalPlugin.recalculate(engine, CalculateInfo): evaluates an element formula and stores
    /// the result (or the error message for Text attributes). Compile errors propagate.
    public func recalculate(_ info: CalculateInfo) throws {
        guard info.formula != nil else { return }
        let element = try required(engine.element(id: info.elementId))
        let eval = try util.createAndFillEval(info, toUserValue: true)
        do {
            try util.fillResult(attributeId: info.attributeId, eval: eval, element: element)
        } catch {
            try util.fillResult(attributeId: info.attributeId, error: error, element: element)
        }
    }

    private func recalculateQualifierAttribute(_ q: FormulaQualifier, _ fp: FunctionPersistent) throws {
        let eval = try Eval(try required(fp.function))
        let attributes = util.getAttributes(qualifier: q, eval: eval)
        for element in engine.elements(qualifierId: q.id) {
            for attribute in attributes {
                eval.setValue(util.toValue(attributeId: attribute.id),
                              EObject(any: engine.attributeValue(element: element, attribute: attribute),
                                      element: element, attribute: attribute, model: engine))
            }
            try util.fillMetaValues(eval)
            if fp.qualifierTableAttributeId == -1 {
                do {
                    try util.fillResult(attributeId: fp.qualifierAttributeId, eval: eval, element: element)
                } catch {
                    try util.fillResult(attributeId: fp.qualifierAttributeId, error: error, element: element)
                }
            } else {
                let tableQualifier = engine.tableQualifier(forAttributeId: fp.qualifierAttributeId)
                let tableAttribute = try required(engine.attribute(id: fp.qualifierAttributeId))
                let table = engine.tableElements(tableAttribute: tableAttribute, element: element)
                let tableAttributes = try util.getTableAttributes(tableQualifier: tableQualifier,
                                                                  qualifierAttributeId: fp.qualifierAttributeId, eval: eval)
                for tableElement in table {
                    do {
                        for ta in tableAttributes {
                            eval.setValue(EvalUtil.tableAttributeToValue(fp.qualifierAttributeId, ta.id),
                                          EObject(any: engine.attributeValue(element: tableElement, attribute: ta),
                                                  element: tableElement, attribute: ta, model: engine))
                        }
                        try util.fillResult(attributeId: fp.qualifierTableAttributeId, eval: eval, element: tableElement)
                    } catch {
                        try util.fillResult(attributeId: fp.qualifierTableAttributeId, error: error, element: tableElement)
                    }
                }
            }
        }
    }

    private func recalculateInQualifier(attributeValue: String?, tableElement tableElement2: FormulaElement?,
                                        functionsQualifierId: Int, resElement: FormulaElement) throws {
        for fp in engine.qualifierFunctions(qualifierId: functionsQualifierId) where fp.autochange != 0 {
            let eval = try Eval(try required(fp.function))
            guard attributeValue == nil || eval.isValuePresent(attributeValue!)
                    || eval.isValuePresent(EvalUtil.elementVariable) else { continue }
            let resQualifier = try required(engine.qualifier(id: resElement.qualifierId))
            if fp.qualifierTableAttributeId == -1 {
                do {
                    try util.fillAttributes(eval, qualifier: resQualifier, element: resElement, tableAttribute: nil,
                                            tableQualifier: nil, tableElement: nil, toUserValue: true)
                    try util.fillResult(attributeId: fp.qualifierAttributeId, eval: eval, element: resElement)
                } catch {
                    try util.fillResult(attributeId: fp.qualifierAttributeId, error: error, element: resElement)
                    throw error
                }
            } else {
                let tableAttribute = try required(engine.attribute(id: fp.qualifierAttributeId))
                let tableQualifier = engine.tableQualifier(forAttributeId: tableAttribute.id)
                for tableElement in engine.tableElements(tableAttribute: tableAttribute, element: resElement)
                where tableElement2 == nil || tableElement2!.id == tableElement.id {
                    do {
                        try util.fillAttributes(eval, qualifier: resQualifier, element: resElement,
                                                tableAttribute: tableAttribute, tableQualifier: tableQualifier,
                                                tableElement: tableElement, toUserValue: true)
                        try util.fillResult(attributeId: fp.qualifierTableAttributeId, eval: eval, element: tableElement)
                    } catch {
                        // Java writes the error into qualifierAttributeId (not the table column).
                        try util.fillResult(attributeId: fp.qualifierAttributeId, error: error, element: tableElement)
                        throw error
                    }
                }
            }
        }
    }

    /// EvalPlugin.calculate(engine, qualifier, functions): runs the given qualifier formulas for
    /// every element, in dependency order (Util.sort). Results of earlier formulas are fed to
    /// later ones in the same pass (as the raw EObject, like Java). `functions` is reordered.
    public func calculate(qualifier: FormulaQualifier, functions: inout [FunctionPersistent]) throws {
        let evals = try util.sort(&functions)
        var sources: [FormulaAttribute] = []
        for eval in evals { util.addAttributes(sources: &sources, eval: eval, attributes: qualifier.formulaAttributes) }
        for element in engine.elements(qualifierId: qualifier.id) {
            var values: [Any?] = sources.map { engine.attributeValue(element: element, attribute: $0) }
            for (i, eval) in evals.enumerated() {
                try util.fillAttributes(eval, element: element, sources: sources, values: values, toUserValue: true)
                let fp = functions[i]
                if fp.qualifierTableAttributeId == -1 {
                    do {
                        let object = try util.fillResult(attributeId: fp.qualifierAttributeId, eval: eval, element: element)
                        for j in 0..<values.count where sources[j].id == fp.qualifierAttributeId {
                            values[j] = object
                        }
                    } catch {
                        try util.fillResult(attributeId: fp.qualifierAttributeId, error: error, element: element)
                    }
                } else {
                    let tableAttribute = try required(engine.attribute(id: fp.qualifierAttributeId))
                    let tableQualifier = engine.tableQualifier(forAttributeId: tableAttribute.id)
                    let tableElements = engine.tableElements(tableAttribute: tableAttribute, element: element)
                    let tableAttributes = try util.getTableAttributes(tableQualifier: tableQualifier,
                                                                      qualifierAttributeId: fp.qualifierAttributeId, eval: eval)
                    for tableElement in tableElements {
                        for attr in tableAttributes {
                            eval.setValue(EvalUtil.tableAttributeToValue(fp.qualifierAttributeId, attr.id),
                                          EObject(any: engine.attributeValue(element: tableElement, attribute: attr),
                                                  element: tableElement, attribute: attr, model: engine))
                        }
                        do {
                            try util.fillResult(attributeId: fp.qualifierTableAttributeId, eval: eval, element: tableElement)
                        } catch {
                            try util.fillResult(attributeId: fp.qualifierTableAttributeId, error: error, element: tableElement)
                        }
                    }
                }
            }
        }
    }

    /// Replaces references to (element, attribute) in element formulas with NULL.
    private func removeAttributeFromCalculateInfo(element: FormulaElement, attribute: FormulaAttribute) throws {
        let value = EvalUtil.elementIdToValue(element.id, attribute.id)
        for var info in engine.dependences(elementId: element.id, attributeId: attribute.id, autoRecalculateOnly: false) {
            do {
                let eval = try Eval(info.formula ?? "")
                if eval.replaceValueNames({ $0 == value ? "NULL" : nil }) {
                    info.formula = try eval.formulaText()
                    try engine.setCalculateInfo(info)
                }
            } catch {
                // Java printed the stack trace and continued.
            }
        }
    }

    // MARK: delete / replace support

    /// Warning shown before deleting elements whose values are used by other elements'
    /// formulas (EvalPlugin.getElementsDeleteStatus). Returns nil when nothing depends on them.
    /// `answer` is the HTML with "{...}" localisation keys, as in Java (DeleteStatus WARNING,
    /// plugin "Core").
    public func elementsDeleteWarning(elementIds: [Int]) throws -> (pluginName: String, answer: String)? {
        guard let first = elementIds.first else { return nil }
        let qualifier = try required(engine.qualifier(id: try required(engine.element(id: first)).qualifierId))
        var sb = ""
        var list: [MetaValue] = []
        for elementId in elementIds {
            for attr in qualifier.formulaAttributes {
                for info in engine.dependences(elementId: elementId, attributeId: attr.id, autoRecalculateOnly: false)
                where info.elementId != elementId {
                    let value = MetaValue(elementId: info.elementId, attributeId: info.attributeId)
                    if list.contains(value) { continue }
                    list.append(value)
                    let element = try required(engine.element(id: info.elementId))
                    let qualifier2 = element.qualifierId != qualifier.id
                        ? try required(engine.qualifier(id: element.qualifierId)) : qualifier
                    let attribute = try required(engine.attribute(id: info.attributeId))
                    sb += "<tr><td>\(qualifier2.name)</td><td>\(element.name)</td><td>\(attribute.name)</td></tr>"
                }
            }
        }
        if sb.isEmpty { return nil }
        let answer = "{Eval.Function.Warning}<br><table>"
            + "<tr><td><b>{OtherElement.Qualifier}</b></td><td><b>{AttributeType.Core.OtherElement}</b></td><td><b>{OtherElement.Attribute}</b></td></tr>"
            + sb + "</table>"
        return ("Core", answer)
    }

    /// EvalPlugin.replaceElements: element formulas referencing the old elements are relinked to
    /// `newElement` (or NULL when its qualifier lacks the attribute).
    public func replaceElements(_ oldElements: [FormulaElement], with newElement: FormulaElement) throws {
        let main = try required(engine.qualifier(id: newElement.qualifierId))
        for element in oldElements {
            let qualifier = try required(engine.qualifier(id: element.qualifierId))
            for attr in qualifier.formulaAttributes {
                for var info in engine.dependences(elementId: element.id, attributeId: attr.id, autoRecalculateOnly: false) {
                    let eval = try Eval(info.formula ?? "")
                    let old = EvalUtil.elementIdToValue(element.id, attr.id)
                    let newValue = main.formulaAttributes.contains { $0.id == attr.id }
                        ? EvalUtil.elementIdToValue(newElement.id, attr.id) : "NULL"
                    eval.replaceValueNames { $0 == old ? newValue : nil }
                    info.formula = try eval.formulaText()
                    try engine.setCalculateInfo(info)
                }
            }
        }
    }
}
