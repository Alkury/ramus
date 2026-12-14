// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.AbstractEngine.

import Foundation

/// Java `AbstractEngine`: listener bookkeeping, event dispatch, plugin properties,
/// properties/streams helpers. Fully implemented.
///
/// The storage (`IEngine`) part and the typed-value part are *abstract*: subclasses
/// (`AbstractJournaledEngine`, `JournaledEngine`, test doubles) must override every method in
/// the "Abstract" section — the base implementations trap with "abstract method".
open class AbstractEngine: Engine {
    private let lock = NSRecursiveLock()

    public private(set) var attributeListenerList: [AttributeListener] = []
    private var nullElementListeners: [ElementListener] = []
    private var elementListenerMap: [Int: [ElementListener]] = [:]
    private var nullElementAttributeListeners: [ElementAttributeListener] = []
    private var elementAttributeListenerMap: [Int: [ElementAttributeListener]] = [:]
    public private(set) var streamListenerList: [StreamListener] = []
    public private(set) var qualifierListenerList: [QualifierListener] = []
    public private(set) var formulaListenerList: [FormulaListener] = []
    public private(set) var branchListenerList: [BranchListener] = []
    /// Java `pluginProperties`, keyed `"/plugin/key"`.
    public var pluginProperties: [String: Any] = [:]

    public init() {}

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    // MARK: - Event dispatch (Java public helpers used by engine implementations)

    /// Java `attributeChanged(AttributeEvent)`: qualifier-specific listeners, then the "all" list.
    open func attributeChanged(_ event: AttributeEvent) {
        guard let element = event.element else {
            for l in locked({ nullElementAttributeListeners }) { l.attributeChanged(event) }
            return
        }
        for l in locked({ elementAttributeListenerMap[element.qualifierId] ?? [] }) { l.attributeChanged(event) }
        for l in locked({ nullElementAttributeListeners }) { l.attributeChanged(event) }
    }

    /// Java `elementCreated(ElementEvent)`: "all" listeners first, then qualifier listeners.
    open func elementCreated(_ event: ElementEvent) {
        guard let e = event.newElement else { return }
        for l in locked({ nullElementListeners }) { l.elementCreated(event) }
        for l in locked({ elementListenerMap[e.qualifierId] ?? [] }) { l.elementCreated(event) }
    }

    /// Java `beforeElementDeleted(ElementEvent)`.
    open func beforeElementDeleted(_ event: ElementEvent) {
        guard let e = event.oldElement else { return }
        for l in locked({ nullElementListeners }) { l.beforeElementDeleted(event) }
        for l in locked({ elementListenerMap[e.qualifierId] ?? [] }) { l.beforeElementDeleted(event) }
    }

    /// Java `elementDeleted(ElementEvent)`.
    open func elementDeleted(_ event: ElementEvent) {
        guard let e = event.oldElement else { return }
        for l in locked({ nullElementListeners }) { l.elementDeleted(event) }
        for l in locked({ elementListenerMap[e.qualifierId] ?? [] }) { l.elementDeleted(event) }
    }

    /// Java `formulaChanged(FormulaEvent)`.
    open func formulaChanged(_ event: FormulaEvent) {
        for l in locked({ formulaListenerList }) { l.formulaChanged(event) }
    }

    // Convenience dispatchers (Java engines looped over the arrays inline).
    open func fireQualifierCreated(_ e: QualifierEvent) { for l in qualifierListeners() { l.qualifierCreated(e) } }
    open func fireQualifierDeleted(_ e: QualifierEvent) { for l in qualifierListeners() { l.qualifierDeleted(e) } }
    open func fireQualifierUpdated(_ e: QualifierEvent) { for l in qualifierListeners() { l.qualifierUpdated(e) } }
    open func fireBeforeQualifierUpdated(_ e: QualifierEvent) { for l in qualifierListeners() { l.beforeQualifierUpdated(e) } }
    open func fireAttributeCreated(_ e: AttributeEvent) { for l in attributeListeners() { l.attributeCreated(e) } }
    open func fireAttributeUpdated(_ e: AttributeEvent) { for l in attributeListeners() { l.attributeUpdated(e) } }
    open func fireAttributeDeleted(_ e: AttributeEvent) { for l in attributeListeners() { l.attributeDeleted(e) } }
    open func fireBeforeAttributeDeleted(_ e: AttributeEvent) { for l in attributeListeners() { l.beforeAttributeDeleted(e) } }
    open func fireStreamUpdated(_ e: StreamEvent) { for l in streamListeners() { l.streamUpdated(e) } }
    open func fireStreamDeleted(_ e: StreamEvent) { for l in streamListeners() { l.streamDeleted(e) } }
    open func fireBranchCreated(_ e: BranchEvent) { for l in branchListeners() { l.branchCreated(e) } }
    open func fireBranchDeleted(_ e: BranchEvent) { for l in branchListeners() { l.branchDeleted(e) } }
    open func fireBranchActivated(_ e: BranchEvent) { for l in branchListeners() { l.branchActivated(e) } }

    // MARK: - Listener registration (Engine)

    open func addAttributeListener(_ listener: AttributeListener) {
        locked { attributeListenerList.append(listener) }
    }
    open func removeAttributeListener(_ listener: AttributeListener) {
        locked { attributeListenerList = ListenerList.removing(attributeListenerList, listener) }
    }
    open func attributeListeners() -> [AttributeListener] { locked { attributeListenerList } }

    open func addElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        locked {
            if let q = qualifier { elementListenerMap[q.id, default: []].append(listener) }
            else { nullElementListeners.append(listener) }
        }
    }
    open func removeElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        locked {
            if let q = qualifier {
                elementListenerMap[q.id] = ListenerList.removing(elementListenerMap[q.id] ?? [], listener)
            } else {
                nullElementListeners = ListenerList.removing(nullElementListeners, listener)
            }
        }
    }
    open func elementListeners(qualifier: Qualifier?) -> [ElementListener] {
        locked {
            guard let q = qualifier else { return nullElementListeners }
            return elementListenerMap[q.id] ?? []
        }
    }

    open func addQualifierListener(_ listener: QualifierListener) {
        locked { qualifierListenerList.append(listener) }
    }
    open func removeQualifierListener(_ listener: QualifierListener) {
        locked { qualifierListenerList = ListenerList.removing(qualifierListenerList, listener) }
    }
    open func qualifierListeners() -> [QualifierListener] { locked { qualifierListenerList } }

    open func addElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        locked {
            if let q = qualifier { elementAttributeListenerMap[q.id, default: []].append(listener) }
            else { nullElementAttributeListeners.append(listener) }
        }
    }
    open func removeElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        locked {
            if let q = qualifier {
                elementAttributeListenerMap[q.id] = ListenerList.removing(elementAttributeListenerMap[q.id] ?? [], listener)
            } else {
                nullElementAttributeListeners = ListenerList.removing(nullElementAttributeListeners, listener)
            }
        }
    }
    open func elementAttributeListeners(qualifierId: Int) -> [ElementAttributeListener] {
        locked {
            if qualifierId == -1 { return nullElementAttributeListeners }
            return elementAttributeListenerMap[qualifierId] ?? []
        }
    }

    open func addStreamListener(_ listener: StreamListener) { locked { streamListenerList.append(listener) } }
    open func removeStreamListener(_ listener: StreamListener) {
        locked { streamListenerList = ListenerList.removing(streamListenerList, listener) }
    }
    open func streamListeners() -> [StreamListener] { locked { streamListenerList } }

    open func addFormulaListener(_ listener: FormulaListener) { locked { formulaListenerList.append(listener) } }
    open func removeFormulaListener(_ listener: FormulaListener) {
        locked { formulaListenerList = ListenerList.removing(formulaListenerList, listener) }
    }
    open func formulaListeners() -> [FormulaListener] { locked { formulaListenerList } }

    open func addBranchListener(_ listener: BranchListener) { locked { branchListenerList.append(listener) } }
    open func removeBranchListener(_ listener: BranchListener) {
        locked { branchListenerList = ListenerList.removing(branchListenerList, listener) }
    }
    open func branchListeners() -> [BranchListener] { locked { branchListenerList } }

    // MARK: - Plugin properties

    open func setPluginProperty(pluginName: String, key: String, value: Any?) {
        let k = "/" + pluginName + "/" + key
        locked {
            if let v = value { pluginProperties[k] = v } else { _ = pluginProperties.removeValue(forKey: k) }
        }
    }

    open func pluginProperty(pluginName: String, key: String) -> Any? {
        locked { pluginProperties["/" + pluginName + "/" + key] }
    }

    // MARK: - Streams / properties helpers

    open func properties(path: String) -> [String: String] {
        guard let d = stream(path: path) else { return [:] }
        return PropertiesXml.load(d)
    }

    open func setProperties(path: String, _ properties: [String: String]) {
        let out = outputStream(path: path)
        // Java wrapped IOExceptions into RuntimeException; invalid control chars are a programming error.
        guard let data = try? PropertiesXml.store(properties, comment: "Path: " + path) else {
            preconditionFailure("Properties for \(path) contain characters XML 1.0 forbids")
        }
        out.write(data)
        out.close()
    }

    open func outputStream(path: String) -> EngineOutputStream {
        EngineOutputStream { [unowned self] data in self.setStream(path: path, data: data) }
    }

    open func inputStream(path: String) -> InputStream? {
        stream(path: path).map { InputStream(data: $0) }
    }

    open var delegate: IEngine? { nil }

    open func functionalInterface(ofType type: Any.Type) -> Any? {
        nil
    }

    // MARK: - Abstract (override in subclasses)

    private func abstract(_ function: String = #function) -> Never {
        preconditionFailure("\(Swift.type(of: self)).\(function) is abstract and must be overridden")
    }

    open func createQualifier() -> Qualifier { abstract() }
    open func createQualifier(id: Int) -> Qualifier { abstract() }
    open func createSystemQualifier() -> Qualifier { abstract() }
    open func createSystemQualifier(id: Int) -> Qualifier { abstract() }
    open func qualifier(withId id: Int) -> Qualifier? { abstract() }
    open func qualifiers() -> [Qualifier] { abstract() }
    open func systemQualifiers() -> [Qualifier] { abstract() }
    open func systemQualifier(named name: String) -> Qualifier? { abstract() }
    open func qualifier(named name: String) -> Qualifier? { abstract() }
    open func updateQualifier(_ qualifier: Qualifier) { abstract() }
    open func deleteQualifier(id: Int) { abstract() }
    open func createAttribute(_ type: AttributeType) -> Attribute { abstract() }
    open func createAttribute(id: Int, type: AttributeType) -> Attribute { abstract() }
    open func createSystemAttribute(_ type: AttributeType) -> Attribute { abstract() }
    open func attribute(withId id: Int) -> Attribute? { abstract() }
    open func attributes() -> [Attribute] { abstract() }
    open func systemAttributes() -> [Attribute] { abstract() }
    open func attribute(named name: String) -> Attribute? { abstract() }
    open func systemAttribute(named name: String) -> Attribute? { abstract() }
    open func updateAttribute(_ attribute: Attribute) { abstract() }
    open func deleteAttribute(id: Int) { abstract() }
    open func attributeTypes() -> [AttributeType] { abstract() }
    open func systemAttributeTypes() -> [AttributeType] { abstract() }
    open func createElement(qualifierId: Int) -> Element { abstract() }
    open func createElement(qualifierId: Int, elementId: Int) -> Element { abstract() }
    open func element(withId id: Int) -> Element? { abstract() }
    open func element(named name: String, qualifierId: Int) -> Element? { abstract() }
    open func elements(qualifierId: Int) -> [Element] { abstract() }
    open func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] { abstract() }
    open func elementCount(qualifierId: Int) -> Int { abstract() }
    open func qualifierId(forElement elementId: Int) -> Int { abstract() }
    open func deleteElement(id: Int) { abstract() }
    open func setElementQualifier(elementId: Int, qualifierId: Int) { abstract() }
    open func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] { abstract() }
    open func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] { abstract() }
    open func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] { abstract() }
    @discardableResult
    open func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool { abstract() }
    open func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { abstract() }
    open func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] { abstract() }
    open func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction { abstract() }
    open func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] { abstract() }
    open var id: Int { abstract() }
    open func streamNames() -> [String] { abstract() }
    @discardableResult
    open func deleteStream(path: String) -> Bool { abstract() }
    open func stream(path: String) -> Data? { abstract() }
    open func setStream(path: String, data: Data?) { abstract() }
    open func nextValue(sequence: String) -> Int { abstract() }
    open func setCalculateInfo(_ info: CalculateInfo) { abstract() }
    open func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? { abstract() }
    open func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] { abstract() }
    open func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] { abstract() }
    @discardableResult
    open func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int { abstract() }
    open func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) { abstract() }
    open func deleteBranch(_ branchId: Int) { abstract() }
    open var activeBranch: Int { abstract() }
    open func setActiveBranch(_ branchId: Int) { abstract() }
    open func rootBranch() -> Branch { abstract() }
    open func updateBranch(_ branch: Branch) { abstract() }

    open func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] { abstract() }
    open func attributeValue(element: Element?, attribute: Attribute) -> Any? { abstract() }
    open func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) { abstract() }
    open func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any? { abstract() }
    open func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] { abstract() }
    open func replaceElements(_ oldElements: [Element], with newElement: Element) { abstract() }
    open func setUndoableStream(path: String, data: Data?) { abstract() }
}
