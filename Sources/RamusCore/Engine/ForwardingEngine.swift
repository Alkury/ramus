// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Replaces the java.lang.reflect.Proxy machinery of
// com.ramussoft.common.journal.{SuperEngineFactory,SuperInvoker}.

import Foundation

/// An `Engine` that forwards every call to `base`. Subclass it to decorate an engine
/// (Java used dynamic proxies for this). Fully implemented.
open class ForwardingEngine: Engine {
    public let base: Engine

    public init(base: Engine) { self.base = base }

    // IEngine
    open func createQualifier() -> Qualifier { base.createQualifier() }
    open func createQualifier(id: Int) -> Qualifier { base.createQualifier(id: id) }
    open func createSystemQualifier() -> Qualifier { base.createSystemQualifier() }
    open func createSystemQualifier(id: Int) -> Qualifier { base.createSystemQualifier(id: id) }
    open func qualifier(withId id: Int) -> Qualifier? { base.qualifier(withId: id) }
    open func qualifiers() -> [Qualifier] { base.qualifiers() }
    open func systemQualifiers() -> [Qualifier] { base.systemQualifiers() }
    open func systemQualifier(named name: String) -> Qualifier? { base.systemQualifier(named: name) }
    open func qualifier(named name: String) -> Qualifier? { base.qualifier(named: name) }
    open func updateQualifier(_ qualifier: Qualifier) { base.updateQualifier(qualifier) }
    open func deleteQualifier(id: Int) { base.deleteQualifier(id: id) }
    open func createAttribute(_ type: AttributeType) -> Attribute { base.createAttribute(type) }
    open func createAttribute(id: Int, type: AttributeType) -> Attribute { base.createAttribute(id: id, type: type) }
    open func createSystemAttribute(_ type: AttributeType) -> Attribute { base.createSystemAttribute(type) }
    open func attribute(withId id: Int) -> Attribute? { base.attribute(withId: id) }
    open func attributes() -> [Attribute] { base.attributes() }
    open func systemAttributes() -> [Attribute] { base.systemAttributes() }
    open func attribute(named name: String) -> Attribute? { base.attribute(named: name) }
    open func systemAttribute(named name: String) -> Attribute? { base.systemAttribute(named: name) }
    open func updateAttribute(_ attribute: Attribute) { base.updateAttribute(attribute) }
    open func deleteAttribute(id: Int) { base.deleteAttribute(id: id) }
    open func attributeTypes() -> [AttributeType] { base.attributeTypes() }
    open func systemAttributeTypes() -> [AttributeType] { base.systemAttributeTypes() }
    open func createElement(qualifierId: Int) -> Element { base.createElement(qualifierId: qualifierId) }
    open func createElement(qualifierId: Int, elementId: Int) -> Element {
        base.createElement(qualifierId: qualifierId, elementId: elementId)
    }
    open func element(withId id: Int) -> Element? { base.element(withId: id) }
    open func element(named name: String, qualifierId: Int) -> Element? { base.element(named: name, qualifierId: qualifierId) }
    open func elements(qualifierId: Int) -> [Element] { base.elements(qualifierId: qualifierId) }
    open func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        base.elements(qualifierId: qualifierId, attribute: attribute, findObjects: findObjects)
    }
    open func elementCount(qualifierId: Int) -> Int { base.elementCount(qualifierId: qualifierId) }
    open func qualifierId(forElement elementId: Int) -> Int { base.qualifierId(forElement: elementId) }
    open func deleteElement(id: Int) { base.deleteElement(id: id) }
    open func setElementQualifier(elementId: Int, qualifierId: Int) {
        base.setElementQualifier(elementId: elementId, qualifierId: qualifierId)
    }
    open func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        base.binaryElements(qualifierId: qualifierId, attributeIds: attributeIds)
    }
    open func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        base.binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    open func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        base.binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branchId)
    }
    @discardableResult
    open func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        base.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }
    open func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { base.attributeWhatWillBeDeleted(elementId: elementId) }
    open func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        base.attributesWhatWillBeDeleted(elementId: elementId, attributes: attributes)
    }
    open func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        base.attributePropertyWhatWillBeDeleted(attributeId: attributeId)
    }
    open func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        base.attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: attributeId)
    }
    open var id: Int { base.id }
    open func streamNames() -> [String] { base.streamNames() }
    @discardableResult
    open func deleteStream(path: String) -> Bool { base.deleteStream(path: path) }
    open func stream(path: String) -> Data? { base.stream(path: path) }
    open func setStream(path: String, data: Data?) { base.setStream(path: path, data: data) }
    open func nextValue(sequence: String) -> Int { base.nextValue(sequence: sequence) }
    open func setCalculateInfo(_ info: CalculateInfo) { base.setCalculateInfo(info) }
    open func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        base.calculateInfo(elementId: elementId, attributeId: attributeId)
    }
    open func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        base.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculate)
    }
    open func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        base.findCalculateInfos(like: pattern, autoRecalculate: autoRecalculate)
    }
    @discardableResult
    open func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        base.createBranch(parent: parent, reason: reason, type: type, module: module)
    }
    open func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        base.createBranch(parent: parent, branchId: branchId, reason: reason, type: type, module: module)
    }
    open func deleteBranch(_ branchId: Int) { base.deleteBranch(branchId) }
    open var activeBranch: Int { base.activeBranch }
    open func setActiveBranch(_ branchId: Int) { base.setActiveBranch(branchId) }
    open func rootBranch() -> Branch { base.rootBranch() }
    open func updateBranch(_ branch: Branch) { base.updateBranch(branch) }

    // Engine
    open func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        base.elements(qualifier: qualifier, attributes: attributes)
    }
    open func attributeValue(element: Element?, attribute: Attribute) -> Any? {
        base.attributeValue(element: element, attribute: attribute)
    }
    open func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        base.setAttributeValue(element: element, attribute: attribute, value: value)
    }
    open func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any? {
        base.toUserValue(attribute: attribute, element: element, value: value)
    }
    open func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        base.findElements(qualifierId: qualifierId, attribute: attribute, value: value)
    }
    open func replaceElements(_ oldElements: [Element], with newElement: Element) {
        base.replaceElements(oldElements, with: newElement)
    }
    open func addAttributeListener(_ listener: AttributeListener) { base.addAttributeListener(listener) }
    open func removeAttributeListener(_ listener: AttributeListener) { base.removeAttributeListener(listener) }
    open func attributeListeners() -> [AttributeListener] { base.attributeListeners() }
    open func addElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        base.addElementListener(listener, qualifier: qualifier)
    }
    open func removeElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        base.removeElementListener(listener, qualifier: qualifier)
    }
    open func elementListeners(qualifier: Qualifier?) -> [ElementListener] { base.elementListeners(qualifier: qualifier) }
    open func addQualifierListener(_ listener: QualifierListener) { base.addQualifierListener(listener) }
    open func removeQualifierListener(_ listener: QualifierListener) { base.removeQualifierListener(listener) }
    open func qualifierListeners() -> [QualifierListener] { base.qualifierListeners() }
    open func addElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        base.addElementAttributeListener(listener, qualifier: qualifier)
    }
    open func removeElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        base.removeElementAttributeListener(listener, qualifier: qualifier)
    }
    open func elementAttributeListeners(qualifierId: Int) -> [ElementAttributeListener] {
        base.elementAttributeListeners(qualifierId: qualifierId)
    }
    open func addStreamListener(_ listener: StreamListener) { base.addStreamListener(listener) }
    open func removeStreamListener(_ listener: StreamListener) { base.removeStreamListener(listener) }
    open func streamListeners() -> [StreamListener] { base.streamListeners() }
    open func addFormulaListener(_ listener: FormulaListener) { base.addFormulaListener(listener) }
    open func removeFormulaListener(_ listener: FormulaListener) { base.removeFormulaListener(listener) }
    open func formulaListeners() -> [FormulaListener] { base.formulaListeners() }
    open func addBranchListener(_ listener: BranchListener) { base.addBranchListener(listener) }
    open func removeBranchListener(_ listener: BranchListener) { base.removeBranchListener(listener) }
    open func branchListeners() -> [BranchListener] { base.branchListeners() }
    open func setPluginProperty(pluginName: String, key: String, value: Any?) {
        base.setPluginProperty(pluginName: pluginName, key: key, value: value)
    }
    open func pluginProperty(pluginName: String, key: String) -> Any? { base.pluginProperty(pluginName: pluginName, key: key) }
    open func properties(path: String) -> [String: String] { base.properties(path: path) }
    open func setProperties(path: String, _ properties: [String: String]) { base.setProperties(path: path, properties) }
    open func outputStream(path: String) -> EngineOutputStream { base.outputStream(path: path) }
    open func inputStream(path: String) -> InputStream? { base.inputStream(path: path) }
    open func setUndoableStream(path: String, data: Data?) { base.setUndoableStream(path: path, data: data) }
    open var delegate: IEngine? { base.delegate }
    open func functionalInterface(ofType type: Any.Type) -> Any? { base.functionalInterface(ofType: type) }
}

/// The engine handed to the application (Java: the `Proxy` built by
/// `SuperEngineFactory.createTransactionalEngine`). Forwards `Engine` to the wrapped engine,
/// `Journaled` to a `UserTransactional` around the journal, and resolves plugin functional
/// interfaces (`Plugin.functionalInterface`). Fully implemented.
open class TransactionalEngine: ForwardingEngine, Journaled {
    public let userTransactional: UserTransactional
    private let explicitDelegate: IEngine?
    private var interfaces: [(type: Any.Type, object: Any)] = []

    /// - Parameters:
    ///   - plugins: plugins whose `functionalInterface` objects are created eagerly
    ///     (Java did this inside `SuperInvoker`).
    ///   - iEngine: value returned by `delegate` (Java `CallerWithImpl`); nil -> `engine.delegate`.
    public init(engine: Engine, journal: Journaled, plugins: [Plugin], iEngine: IEngine? = nil) {
        self.userTransactional = UserTransactional(journal: journal)
        self.explicitDelegate = iEngine
        super.init(base: engine)
        let ie: IEngine = iEngine ?? engine.delegate ?? engine
        for p in plugins {
            if let t = p.functionalInterface, let o = p.createFunctionalInterfaceObject(engine: engine, iEngine: ie) {
                interfaces.append((t, o))
            }
        }
    }

    open override var delegate: IEngine? { explicitDelegate ?? base.delegate }

    open override func functionalInterface(ofType type: Any.Type) -> Any? {
        if let hit = interfaces.first(where: { $0.type == type }) { return hit.object }
        return base.functionalInterface(ofType: type) ?? (self as Any)
    }

    // Journaled
    open func canUndo() -> Bool { userTransactional.canUndo() }
    open func canRedo() -> Bool { userTransactional.canRedo() }
    open func startUserTransaction() { userTransactional.startUserTransaction() }
    open func commitUserTransaction() { userTransactional.commitUserTransaction() }
    open func rollbackUserTransaction() { userTransactional.rollbackUserTransaction() }
    open func redoUserTransaction() { userTransactional.redoUserTransaction() }
    open func undoUserTransaction() { userTransactional.undoUserTransaction() }
    open func addJournalListener(_ listener: JournalListener) { userTransactional.addJournalListener(listener) }
    open func removeJournalListener(_ listener: JournalListener) { userTransactional.removeJournalListener(listener) }
    open func journalListeners() -> [JournalListener] { userTransactional.journalListeners() }
    open func isUserTransactionStarted() -> Bool { userTransactional.isUserTransactionStarted() }
    open func close() { userTransactional.close() }
    open var isEnabled: Bool {
        get { userTransactional.isEnabled }
        set { userTransactional.isEnabled = newValue }
    }
    open func setNoUndoPoint() { userTransactional.setNoUndoPoint() }
    open var branch: Int { userTransactional.branch }
}

/// Java `SuperEngineFactory`.
public enum SuperEngineFactory {
    /// Java `createTransactionalEngine(Engine, Journaled)`; plugins come from the engine's
    /// `"Core"/"PluginFactory"` property when present, or pass them explicitly.
    public static func createTransactionalEngine(_ engine: Engine, journal: Journaled,
                                                 pluginFactory: PluginFactory? = nil,
                                                 iEngine: IEngine? = nil) -> TransactionalEngine {
        let factory = pluginFactory
            ?? (engine as? AbstractJournaledEngine)?.pluginFactory
            ?? (engine.pluginProperty(pluginName: "Core", key: "PluginFactory") as? PluginFactory)
        return TransactionalEngine(engine: engine, journal: journal, plugins: factory?.plugins ?? [], iEngine: iEngine)
    }
}
