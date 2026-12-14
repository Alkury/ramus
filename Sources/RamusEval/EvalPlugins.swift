// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Ports of com.ramussoft.eval.FunctionPlugin and com.ramussoft.core.attribute.standard.EvalPlugin
// (system objects, listener wiring, delete status, element replacement) plus the module entry
// point `RamusEval.registerPlugins()`.

import Foundation
import RamusCore
import RamusAttributes

/// Module entry point of RamusEval.
public enum RamusEval {
    /// Installs the Eval plugins into RamusAttributes' `SimpleAttributePluginSuit` (Java's
    /// `FunctionPlugin` among the system attribute plugins and `EvalPlugin` last among plugins)
    /// and the formula dependency resolver of `IEngineImpl` (so `formula_dependences` rows are
    /// written when formulas are stored). Idempotent.
    ///
    /// Call order: at start-up, before any engine/document is created. It may be called before
    /// or after `RamusAttributes.registerPlugins()` (the suit reads the factories lazily on each
    /// `plugins()` call); the conventional order is `RamusAttributes.registerPlugins()` then
    /// `RamusEval.registerPlugins()`. Documents opened before this call have no Eval plugins.
    public static func registerPlugins() {
        SimpleAttributePluginSuit.functionPluginFactory = { FunctionPlugin() }
        SimpleAttributePluginSuit.evalPluginFactory = { EvalPlugin() }
        IEngineImpl.formulaDependencyResolver = { formula in
            // Java parsed the formula inside IEngineImpl.setCalculateInfo and threw on errors;
            // here an unparsable formula is stored without dependences.
            ((try? FormulaDependencyIndex.references(of: formula)) ?? []).map { ($0.elementId, $0.attributeId) }
        }
    }

    /// Script runtime used for "/script/..." streams. Defaults to JavaScriptCore.
    nonisolated(unsafe) public static var scriptRuntimeFactory: () -> ScriptRuntime = { JavaScriptCoreRuntime() }
}

// MARK: - FunctionPlugin

/// Port of com.ramussoft.eval.FunctionPlugin: system attribute type "Eval"/"Function" whose
/// value is `[FunctionPersistent]` (the formulas of a qualifier).
public final class FunctionPlugin: AbstractAttributePlugin {
    public override init() { super.init() }
    public override var name: String { "Eval" }
    public override var typeName: String { "Function" }
    public override var isComparable: Bool { true }
    public override var isSystem: Bool { true }
    public override var isLight: Bool { false }
    public override var attributePersistents: [Persistent.Type] { [FunctionPersistent.self] }
    public override var attributeConverter: AttributeConverter { Converter() }

    final class Converter: AbstractAttributeConverter {
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            (persistents.first ?? []).compactMap { $0 as? FunctionPersistent }
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            guard let list = object as? [FunctionPersistent] else { return [[]] }
            return [list]
        }
    }
}

// MARK: - EvalPlugin

/// EvalPlugin's system attributes/qualifier.
struct EvalSystemObjects {
    let function: Attribute
    let functionDependences: Qualifier
    let functionDependence: Attribute
    let functionDependenceSourceAttribute: Attribute
    let functionDependenceQualifier: Attribute
    let functionDependenceAttribute: Attribute
}

/// Port of com.ramussoft.core.attribute.standard.EvalPlugin: creates the formula system objects
/// and keeps formula results up to date by forwarding engine events to `FormulaRecalculator`.
public final class EvalPlugin: AbstractPlugin {
    public static let EVAL = "Eval"
    public static let FUNCTION_ATTRIBUTE = "FunctionAttribute"
    public static let QUALIFIER_EVAL_FUNCTION_DEPENDENCES = "QUALIFIER_EVAL_FUNCTION_DEPENDENCES"
    public static let ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE = "ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE"
    public static let ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE_SOURCE_ATTRIBUTE = "ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE_SOURCE_ATTRIBUTE"
    public static let ATTRIBUTE_EVAL_DEPENDENCE_QUALIFIER = "ATTRIBUTE_EVAL_DEPENDENCE_QUALIFIER"
    public static let ATTRIBUTE_EVAL_DEPENDENCE_ATTRIBUTE = "ATTRIBUTE_EVAL_DEPENDENCE_ATTRIBUTE"

    private(set) var objects: EvalSystemObjects!
    public private(set) var util: EvalUtil!
    public private(set) var recalculator: FormulaRecalculator?
    public private(set) var formulaEngine: CoreFormulaEngine!
    private var listeners: [AnyObject] = []

    public override init() { super.init() }
    public override var name: String { EvalPlugin.EVAL }

    /// The "FunctionAttribute" system attribute of the qualifiers-qualifier.
    public var functionAttribute: Attribute { objects.function }

    public override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        let qualifier = StandardAttributesPlugin.qualifiersQualifier(engine)
        engine.setPluginProperty(pluginName: name, key: "Plugin", value: self)

        var function = qualifier.systemAttributes.first { $0.name == EvalPlugin.FUNCTION_ATTRIBUTE }
        if function == nil {
            let f = engine.createSystemAttribute(AttributeType(pluginName: EvalPlugin.EVAL, typeName: "Function",
                                                               isComparable: false))
            f.name = EvalPlugin.FUNCTION_ATTRIBUTE
            engine.updateAttribute(f)
            qualifier.systemAttributes.append(f)
            engine.updateQualifier(qualifier)
            function = f
        }
        objects = Self.loadOrCreateDependenceObjects(engine, function: function!)

        formulaEngine = CoreFormulaEngine(engine: engine, objects: objects)
        util = EvalUtil(model: formulaEngine)
        engine.setPluginProperty(pluginName: EvalUtil.EVAL, key: EvalUtil.UTILS, value: util)

        if !StandardAttributesPlugin.isDisableAutoupdate(engine) {
            installScripts(engine)
            let recalculator = FormulaRecalculator(engine: formulaEngine, util: util)
            self.recalculator = recalculator
            installListeners(engine, recalculator)
        }
    }

    private static func loadOrCreateDependenceObjects(_ engine: Engine, function: Attribute) -> EvalSystemObjects {
        if let q = engine.systemQualifier(named: QUALIFIER_EVAL_FUNCTION_DEPENDENCES),
           let d = engine.systemAttribute(named: ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE),
           let dq = engine.systemAttribute(named: ATTRIBUTE_EVAL_DEPENDENCE_QUALIFIER),
           let da = engine.systemAttribute(named: ATTRIBUTE_EVAL_DEPENDENCE_ATTRIBUTE),
           let ds = engine.systemAttribute(named: ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE_SOURCE_ATTRIBUTE) {
            return EvalSystemObjects(function: function, functionDependences: q, functionDependence: d,
                                     functionDependenceSourceAttribute: ds, functionDependenceQualifier: dq,
                                     functionDependenceAttribute: da)
        }
        // createEvalObjects
        func long(_ name: String) -> Attribute {
            let a = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
            a.name = name
            engine.updateAttribute(a)
            return a
        }
        let d = long(ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE)
        let dq = long(ATTRIBUTE_EVAL_DEPENDENCE_QUALIFIER)
        let da = long(ATTRIBUTE_EVAL_DEPENDENCE_ATTRIBUTE)
        let ds = long(ATTRIBUTE_EVAL_FUNCTION_DEPENDENCE_SOURCE_ATTRIBUTE)
        let q = engine.createSystemQualifier()
        q.name = QUALIFIER_EVAL_FUNCTION_DEPENDENCES
        q.attributes.append(d)
        q.attributes.append(dq)
        q.attributes.append(da)
        q.attributes.append(ds)
        engine.updateQualifier(q)
        return EvalSystemObjects(function: function, functionDependences: q, functionDependence: d,
                                 functionDependenceSourceAttribute: ds, functionDependenceQualifier: dq,
                                 functionDependenceAttribute: da)
    }

    private func installScripts(_ engine: Engine) {
        let streams = EngineScriptStreams(engine: engine)
        let holders = ScriptHolders(streams: streams, runtime: RamusEval.scriptRuntimeFactory(),
                                    scriptsDisabled: util.isDisableScripts)
        util.scriptHolders = holders
        let streamListener = StreamAdapter()
        streamListener.onUpdated = { [weak holders] e in holders?.streamUpdated(e.path) }
        streamListener.onDeleted = { [weak holders] e in holders?.streamDeleted(e.path) }
        engine.addStreamListener(streamListener)
        listeners.append(streamListener)
    }

    private func installListeners(_ engine: Engine, _ recalculator: FormulaRecalculator) {
        // Java let RuntimeExceptions of formulas propagate to the caller of setAttribute; Swift
        // engine listeners cannot throw, so they are reported here.
        func guarded(_ what: String, _ body: () throws -> Void) {
            do { try body() } catch {
                FileHandle.standardError.write(Data("RamusEval: \(what): \(error)\n".utf8))
            }
        }

        final class FunctionsListener: FunctionsChangeListener {
            let body: (FunctionsChangeEvent) -> Void
            init(_ body: @escaping (FunctionsChangeEvent) -> Void) { self.body = body }
            func functionsChanged(_ event: FunctionsChangeEvent) { body(event) }
        }
        let fl = FunctionsListener { [weak recalculator] e in
            guarded("functionsChanged") { try recalculator?.functionsChanged(e) }
        }
        util.scriptHolders?.addFunctionsChangeListener(fl)
        listeners.append(fl)

        let attributeListener = ElementAttributeAdapter()
        attributeListener.onChanged = { [weak recalculator] e in
            guard !e.isJournaled, let attribute = e.attribute else { return }
            guarded("attributeChanged") { try recalculator?.attributeChanged(element: e.element, attribute: attribute) }
        }
        engine.addElementAttributeListener(attributeListener, qualifier: nil)
        listeners.append(attributeListener)

        let elementListener = ElementAdapter()
        elementListener.onCreated = { [weak recalculator] e in
            guard !e.isJournaled, let element = e.newElement else { return }
            guarded("elementCreated") { try recalculator?.elementCreated(element) }
        }
        elementListener.onBeforeDeleted = { [weak recalculator] e in
            guard !e.isJournaled, e.newElement == nil, let old = e.oldElement else { return }
            guarded("beforeElementDeleted") { try recalculator?.beforeElementDeleted(old) }
        }
        engine.addElementListener(elementListener, qualifier: nil)
        listeners.append(elementListener)

        let qualifierListener = QualifierAdapter()
        qualifierListener.onBeforeUpdated = { [weak recalculator] e in
            guard let old = e.oldQualifier, let new = e.newQualifier else { return }
            guarded("beforeQualifierUpdated") { try recalculator?.beforeQualifierUpdated(old: old, new: new) }
        }
        qualifierListener.onDeleted = { [weak recalculator] e in
            guard let old = e.oldQualifier else { return }
            recalculator?.qualifierDeleted(old)
        }
        engine.addQualifierListener(qualifierListener)
        listeners.append(qualifierListener)

        let function = objects.function
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        let functionListener = ElementAttributeAdapter()
        functionListener.onChanged = { [weak recalculator, unowned engine] e in
            guard !e.isJournaled, let attribute = e.attribute, attribute == function, let element = e.element,
                  let q = StandardAttributesPlugin.qualifier(engine, element: element) else { return }
            let list = e.newValue as? [FunctionPersistent]
            guarded("qualifierFunctionsChanged") {
                try recalculator?.qualifierFunctionsChanged(qualifierId: q.id, newFunctions: list?.map { $0.detachedCopy() })
            }
        }
        engine.addElementAttributeListener(functionListener, qualifier: qq)
        listeners.append(functionListener)

        let formulaListener = FormulaAdapter()
        formulaListener.onChanged = { [weak recalculator] e in
            guard !e.isJournaled, let info = e.newFormula else { return }
            guarded("formulaChanged") { try recalculator?.formulaChanged(info) }
        }
        engine.addFormulaListener(formulaListener)
        listeners.append(formulaListener)
    }

    // MARK: delete status / replace

    /// EvalPlugin.getElementsDeleteStatus: warns when other elements' formulas read the values.
    public override func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus? {
        guard let first = elementIds.first,
              let qualifier = engine.qualifier(withId: engine.qualifierId(forElement: first)) else { return nil }
        var sb = ""
        var list: [MetaValue] = []
        for elementId in elementIds {
            for attr in qualifier.attributes {
                for info in engine.dependences(elementId: elementId, attributeId: attr.id, autoRecalculate: false)
                where info.elementId != elementId {
                    let value = MetaValue(elementId: info.elementId, attributeId: info.attributeId)
                    if list.contains(value) { continue }
                    list.append(value)
                    guard let element = engine.element(withId: info.elementId),
                          let attribute = engine.attribute(withId: info.attributeId) else { continue }
                    let qualifier2 = element.qualifierId != qualifier.id ? engine.qualifier(withId: element.qualifierId) : qualifier
                    sb += "<tr><td>\(qualifier2?.name ?? "")</td><td>\(element.name)</td><td>\(attribute.name)</td></tr>"
                }
            }
        }
        if sb.isEmpty { return nil }
        let answer = "{Eval.Function.Warning}<br><table>"
            + "<tr><td><b>{OtherElement.Qualifier}</b></td><td><b>{AttributeType.Core.OtherElement}</b></td><td><b>{OtherElement.Attribute}</b></td></tr>"
            + sb + "</table>"
        return DeleteStatus(pluginName: "Core", delete: .warning, pluginAnswer: answer)
    }

    /// EvalPlugin.replaceElements: relinks element formulas to the replacing element.
    public override func replaceElements(engine: Engine, oldElements: [Element], newElement: Element) {
        let recalculator = self.recalculator ?? FormulaRecalculator(engine: formulaEngine, util: util)
        do { try recalculator.replaceElements(oldElements, with: newElement) } catch {
            FileHandle.standardError.write(Data("RamusEval: replaceElements: \(error)\n".utf8))
        }
    }

    // MARK: static API (Java EvalPlugin static methods)

    /// The EvalPlugin initialized for `engine`.
    public static func plugin(for engine: Engine) -> EvalPlugin? {
        engine.pluginProperty(pluginName: EVAL, key: "Plugin") as? EvalPlugin
    }

    /// `EvalPlugin.getFunctionAttribute(engine)`.
    public static func functionAttribute(_ engine: Engine) -> Attribute? { plugin(for: engine)?.functionAttribute }

    static func functionAttributeValue(_ engine: Engine, element: Element, attribute: Attribute) -> [FunctionPersistent] {
        let v = engine.attributeValue(element: element, attribute: attribute) as? [FunctionPersistent] ?? []
        return v.map { $0.detachedCopy() }
    }

    /// `EvalPlugin.getFunctions(engine, qualifier)`: formulas of a qualifier (detached copies).
    public static func functions(_ engine: Engine, qualifier: Qualifier) -> [FunctionPersistent] {
        guard let a = functionAttribute(engine), let e = StandardAttributesPlugin.element(engine, qualifierId: qualifier.id) else { return [] }
        return functionAttributeValue(engine, element: e, attribute: a)
    }

    /// `EvalPlugin.setFunctionAttribute`: stores the formulas of a qualifier (triggers their
    /// recalculation and the dependence records).
    public static func setFunctions(_ engine: Engine, qualifier: Qualifier, _ functions: [FunctionPersistent]) {
        guard let a = functionAttribute(engine), let e = StandardAttributesPlugin.element(engine, qualifierId: qualifier.id) else { return }
        engine.setAttributeValue(element: e, attribute: a, value: functions)
    }

    /// `EvalPlugin.calculate(engine, qualifier, functions)`: runs qualifier formulas once for all
    /// elements in dependency order (manual "recalculate"). `functions` is reordered.
    public static func calculate(_ engine: Engine, qualifier: Qualifier, functions: inout [FunctionPersistent]) throws {
        guard let p = plugin(for: engine) else { return }
        let r = p.recalculator ?? FormulaRecalculator(engine: p.formulaEngine, util: p.util)
        try r.calculate(qualifier: qualifier, functions: &functions)
    }
}

extension EvalUtil {
    /// `Util.getUtils(engine)`: the EvalUtil of an engine with the Eval plugin initialized.
    public static func utils(for engine: Engine) -> EvalUtil? {
        engine.pluginProperty(pluginName: EVAL, key: UTILS) as? EvalUtil
    }
}

/// `ScriptStreamSource` over engine streams.
final class EngineScriptStreams: ScriptStreamSource {
    unowned let engine: Engine
    init(engine: Engine) { self.engine = engine }
    var streamNames: [String] { engine.streamNames() }
    func stream(_ path: String) -> Data? { engine.stream(path: path) }
}
