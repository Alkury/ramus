// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Seam for the parts of the engine used by com.ramussoft.core.attribute.standard.EvalPlugin
// (automatic recalculation), plus an in-memory implementation of the `formulas` /
// `formula_dependences` tables of com.ramussoft.core.impl.IEngineImpl.

import Foundation
import RamusCore

/// One record of the system qualifier QUALIFIER_EVAL_FUNCTION_DEPENDENCES: qualifier formula
/// (`qualifierId`, target `attributeId`) reads attribute `sourceAttributeId` of element
/// `sourceElementId` through an `E<id>A<id>` reference.
public struct FunctionDependence: Hashable, Sendable {
    /// Id of the record (the element of the system qualifier in Java).
    public var recordId: Int
    /// ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE
    public var sourceElementId: Int
    /// ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE_SOURCE_ATTRIBUTE
    public var sourceAttributeId: Int
    /// ATTRIBUTE_EVAL_DEPENDENCE_QUALIFIER
    public var qualifierId: Int
    /// ATTRIBUTE_EVAL_DEPENDENCE_ATTRIBUTE (target attribute of the formula; -1 matches all)
    public var attributeId: Int

    public init(recordId: Int, sourceElementId: Int, sourceAttributeId: Int, qualifierId: Int, attributeId: Int) {
        self.recordId = recordId
        self.sourceElementId = sourceElementId
        self.sourceAttributeId = sourceAttributeId
        self.qualifierId = qualifierId
        self.attributeId = attributeId
    }
}

/// Engine operations needed for recalculation (Engine + StandardAttributesPlugin + EvalPlugin
/// storage). Phase 2 implements this over RamusCore.
public protocol FormulaEngine: FormulaModel {
    // --- formulas / formula_dependences (Engine.getCalculateInfo etc.) ---
    func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo?
    /// Engine.setCalculateInfo. The engine must fire its formula-changed event; the wiring then
    /// calls `FormulaRecalculator.formulaChanged`. A nil formula deletes the entry.
    func setCalculateInfo(_ info: CalculateInfo) throws
    /// Engine.getDependences(sourceElementId, sourceAttributeId, autoRecalculateOnly): element
    /// formulas that reference (sourceElementId, sourceAttributeId).
    func dependences(elementId: Int, attributeId: Int, autoRecalculateOnly: Bool) -> [CalculateInfo]
    /// Engine.findCalculateInfos("%" + text + "%", autoRecalculateOnly).
    func findCalculateInfos(containing text: String, autoRecalculateOnly: Bool) -> [CalculateInfo]

    // --- model enumeration ---
    func qualifiers() -> [FormulaQualifier]
    func elements(qualifierId: Int) -> [FormulaElement]

    // --- StandardAttributesPlugin ---
    /// StandardAttributesPlugin.getElement(engine, qualifierId) != null: the qualifier is a
    /// user qualifier that has an element in the qualifiers-qualifier (and so can own formulas).
    func hasQualifierElement(qualifierId: Int) -> Bool
    /// EvalPlugin.getFunctionAttribute(engine, qualifierElement) — qualifier formulas (empty if none).
    func qualifierFunctions(qualifierId: Int) -> [FunctionPersistent]
    /// Engine.setAttribute(qualifierElement, FunctionAttribute, list).
    func setQualifierFunctions(qualifierId: Int, _ functions: [FunctionPersistent]) throws
    func isTableQualifier(_ qualifier: FormulaQualifier) -> Bool
    /// StandardAttributesPlugin.getTableQualifierForAttribute(engine, attributeId)
    func tableQualifier(forAttributeId attributeId: Int) -> FormulaQualifier?
    /// StandardAttributesPlugin.getTableElements(engine, tableAttribute, element) (row order).
    func tableElements(tableAttribute: FormulaAttribute, element: FormulaElement) -> [FormulaElement]
    /// StandardAttributesPlugin.getElementForTableElement(engine, tableElement)
    func parentElement(ofTableElement element: FormulaElement) -> FormulaElement?
    /// StandardAttributesPlugin.getTableElementIdAttribute(engine)
    func tableElementIdAttribute() -> FormulaAttribute?

    // --- QUALIFIER_EVAL_FUNCTION_DEPENDENCES ---
    func functionDependences() -> [FunctionDependence]
    func addFunctionDependence(sourceElementId: Int, sourceAttributeId: Int, qualifierId: Int, attributeId: Int)
    func deleteFunctionDependence(recordId: Int)
}

extension FormulaEngine {
    /// StandardAttributesPlugin.getTableQualifeirName(attribute)
    public func tableQualifierName(of attribute: FormulaAttribute) -> String { "TableQualifier_\(attribute.id)" }
}

/// In-memory equivalent of the `formulas` and `formula_dependences` tables and of the queries
/// IEngineImpl runs on them. Usable as the storage behind `FormulaEngine` until RamusCore
/// provides persistence (and as the reference for it).
public final class FormulaDependencyIndex {
    private var formulas: [CalculateInfo] = []
    private var dependenceRows: [(source: MetaValue, target: MetaValue)] = []

    public init() {}

    public var allCalculateInfos: [CalculateInfo] { formulas }

    /// Rows of formula_dependences (source cell -> formula cell).
    public var allDependences: [(source: MetaValue, target: MetaValue)] { dependenceRows }

    /// Dependency rows a formula produces: one per distinct `E<id>A<id>` reference.
    public static func references(of formula: String) throws -> [MetaValue] {
        let eval = try Eval(formula)
        return try eval.getValues().compactMap { try EvalUtil.toMetaValue($0) }
    }

    /// IEngineImpl.setCalculateInfo: replaces the formula of the cell and its dependency rows.
    /// A nil formula removes both.
    public func setCalculateInfo(_ info: CalculateInfo) throws {
        let target = info.target
        var newDeps: [MetaValue] = []
        if let formula = info.formula { newDeps = try FormulaDependencyIndex.references(of: formula) }
        dependenceRows.removeAll { $0.target == target }
        formulas.removeAll { $0.target == target }
        guard info.formula != nil else { return }
        formulas.append(info)
        for source in newDeps { dependenceRows.append((source, target)) }
    }

    public func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        formulas.first { $0.elementId == elementId && $0.attributeId == attributeId }
    }

    /// IEngineImpl.getDependences: formulas reading (elementId, attributeId).
    public func dependences(elementId: Int, attributeId: Int, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        let source = MetaValue(elementId: elementId, attributeId: attributeId)
        var result: [CalculateInfo] = []
        for dep in dependenceRows where dep.source == source {
            for f in formulas where f.target == dep.target && (!autoRecalculateOnly || f.autoRecalculate) {
                result.append(f)
            }
        }
        return result
    }

    /// IEngineImpl.findCalculateInfos(`%text%`, autoRecalculate).
    public func findCalculateInfos(containing text: String, autoRecalculateOnly: Bool) -> [CalculateInfo] {
        formulas.filter { ($0.formula ?? "").contains(text) && (!autoRecalculateOnly || $0.autoRecalculate) }
    }

    /// IEngineImpl.deleteElement: drops dependency rows sourced from the element and its formulas.
    public func elementDeleted(_ elementId: Int) {
        dependenceRows.removeAll { $0.source.elementId == elementId }
        formulas.removeAll { $0.elementId == elementId }
    }

    /// IEngineImpl qualifier update, for an attribute removed from a qualifier whose elements
    /// are `elementIds`.
    public func attributeRemoved(_ attributeId: Int, fromElements elementIds: Set<Int>) {
        dependenceRows.removeAll { $0.source.attributeId == attributeId && elementIds.contains($0.source.elementId) }
        formulas.removeAll { $0.attributeId == attributeId && elementIds.contains($0.elementId) }
    }
}
