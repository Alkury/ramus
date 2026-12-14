// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.common.cached.CachedEngine as used by the Java TCP client
// (TcpLightClient.createCachedEngine): qualifiers are loaded in bulk (all elements with all
// attribute values in one call), then served from memory and kept current by the engine events
// (own and other clients'). RamusCore's `CachedEngine` is still a pass-through, so the client
// carries its own port.

import Foundation
import RamusCore

/// The engine the application uses in multi-user mode: a caching layer over `RemoteEngine`.
public final class ClientCachedEngine: AbstractEngine, Journaled, Cached {
    public let source: RemoteEngine
    /// Java `dirtyUpdate`: skip `setAttributeValue` when the cached value is equal.
    public var dirtyUpdate = false

    private let lock = NSRecursiveLock()
    private var cachedElements: [Int: CachedElement] = [:]
    private var cachedQualifiers: [Int: CachedQualifier] = [:]
    private var attributeData: [Int: CachedAttributeData] = [:]
    private var cachedAttributes: [Int: Attribute] = [:]
    private var attributesLoaded = false
    private var attributesByName: [String: Attribute] = [:]
    private var systemQualifiersByName: [String: Qualifier] = [:]
    private var relay: Relay!

    public init(source: RemoteEngine) {
        self.source = source
        super.init()
        source.publicEngine = self
        relay = Relay(self)
        source.addElementAttributeListener(relay, qualifier: nil)
        source.addElementListener(relay, qualifier: nil)
        source.addQualifierListener(relay)
        source.addAttributeListener(relay)
        source.addBranchListener(relay)
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    // MARK: - event relay (Java anonymous listeners in the CachedEngine constructor)

    private final class Relay: ElementAttributeListener, ElementListener, QualifierListener, AttributeListener, BranchListener {
        weak var owner: ClientCachedEngine?
        init(_ o: ClientCachedEngine) { owner = o }
        func attributeChanged(_ e: AttributeEvent) { owner?.sourceAttributeChanged(e) }
        func elementCreated(_ e: ElementEvent) { owner?.sourceElementCreated(e) }
        func elementDeleted(_ e: ElementEvent) { owner?.sourceElementDeleted(e) }
        func beforeElementDeleted(_ e: ElementEvent) { owner?.beforeElementDeleted(e) }
        func qualifierUpdated(_ e: QualifierEvent) { owner?.sourceQualifierUpdated(e) }
        func qualifierDeleted(_ e: QualifierEvent) { owner?.sourceQualifierDeleted(e) }
        func qualifierCreated(_ e: QualifierEvent) { owner?.fireQualifierCreated(e) }
        func beforeQualifierUpdated(_ e: QualifierEvent) { owner?.fireBeforeQualifierUpdated(e) }
        func beforeAttributeDeleted(_ e: AttributeEvent) { owner?.fireBeforeAttributeDeleted(e) }
        func attributeUpdated(_ e: AttributeEvent) { owner?.sourceAttributeUpdated(e) }
        func attributeDeleted(_ e: AttributeEvent) { owner?.sourceAttributeDeleted(e) }
        func attributeCreated(_ e: AttributeEvent) { owner?.sourceAttributeCreated(e) }
        func branchActivated(_ e: BranchEvent) { owner?.clearCache(); owner?.fireBranchActivated(e) }
        func branchCreated(_ e: BranchEvent) { owner?.fireBranchCreated(e) }
        func branchDeleted(_ e: BranchEvent) { owner?.fireBranchDeleted(e) }
    }

    private func dropQualifierLocked(_ id: Int) {
        if let q = cachedQualifiers.removeValue(forKey: id) {
            for e in q.elements { cachedElements[e.element.id] = nil }
        }
    }

    fileprivate func sourceAttributeChanged(_ event: AttributeEvent) {
        let unknown = (event as? RemoteAttributeEvent)?.newValueUnknown ?? false
        locked {
            if let element = event.element, let attribute = event.attribute {
                guard let e = cachedElements[element.id], let q = e.qualifier else { return }
                if unknown { dropQualifierLocked(q.qualifier.id); return }
                let i = q.index(of: attribute)
                if i >= 0 && i < e.objects.count { e.objects[i] = event.newValue }
                if q.qualifier.attributeForName == attribute.id {
                    e.element.name = event.newValue.map { "\($0)" } ?? ""
                }
            } else if let attribute = event.attribute {
                if unknown { attributeData[attribute.id] = nil }
                else if let a = attributeData[attribute.id] { a.data = event.newValue }
            }
        }
        attributeChanged(event)
    }

    fileprivate func sourceElementCreated(_ event: ElementEvent) {
        if let element = event.newElement {
            locked {
                if let q = cachedQualifiers[element.qualifierId] {
                    let e = CachedElement(element: element, objects: [Any?](repeating: nil, count: q.allAttributes.count), qualifier: q)
                    q.elements.append(e)
                    cachedElements[element.id] = e
                }
            }
        }
        elementCreated(event)
    }

    fileprivate func sourceElementDeleted(_ event: ElementEvent) {
        if let element = event.oldElement {
            locked {
                if let e = cachedElements.removeValue(forKey: element.id) {
                    e.qualifier?.elements.removeAll { $0 === e }
                }
            }
        }
        elementDeleted(event)
    }

    fileprivate func sourceQualifierUpdated(_ event: QualifierEvent) {
        locked {
            if let old = event.oldQualifier, let q = cachedQualifiers[old.id], let n = event.newQualifier {
                let before = q.buildAttributes().map(\.id)
                q.qualifier = n
                if before != q.buildAttributes().map(\.id) { dropQualifierLocked(old.id) }
            } else if let n = event.newQualifier {
                dropQualifierLocked(n.id)
            }
            if let old = event.oldQualifier, old.isSystem, systemQualifiersByName[old.name] != nil {
                systemQualifiersByName[old.name] = event.newQualifier
            }
        }
        fireQualifierUpdated(event)
    }

    fileprivate func sourceQualifierDeleted(_ event: QualifierEvent) {
        if let old = event.oldQualifier {
            locked {
                dropQualifierLocked(old.id)
                if old.isSystem { systemQualifiersByName[old.name] = nil }
            }
        }
        fireQualifierDeleted(event)
    }

    fileprivate func sourceAttributeUpdated(_ event: AttributeEvent) {
        locked {
            if let old = event.oldValue as? Attribute { attributesByName[old.name] = nil }
            if let n = (event.newValue as? Attribute) ?? event.attribute, attributesLoaded { cachedAttributes[n.id] = n }
        }
        fireAttributeUpdated(event)
    }

    fileprivate func sourceAttributeDeleted(_ event: AttributeEvent) {
        locked {
            let a = (event.oldValue as? Attribute) ?? event.attribute
            if let a = a {
                cachedAttributes[a.id] = nil
                attributeData[a.id] = nil
                attributesByName[a.name] = nil
            }
        }
        fireAttributeDeleted(event)
    }

    fileprivate func sourceAttributeCreated(_ event: AttributeEvent) {
        locked {
            if let n = (event.newValue as? Attribute) ?? event.attribute, attributesLoaded { cachedAttributes[n.id] = n }
        }
        fireAttributeCreated(event)
    }

    // MARK: - cache loading (Java getCachedQualifier / getCachedElement / getCachedAttribute)

    private func cachedQualifier(_ id: Int) -> CachedQualifier? {
        lock.lock(); defer { lock.unlock() }
        if let q = cachedQualifiers[id] { return q }
        guard let qualifier = source.qualifier(withId: id) else { return nil }
        let q = CachedQualifier(qualifier: qualifier)
        let attrs = q.buildAttributes()
        q.setAllAttributes(attrs)
        let data = source.elements(qualifier: qualifier, attributes: attrs)
        for (element, values) in data.sorted(by: { $0.key.id < $1.key.id }) {
            let e = CachedElement(element: element, objects: values, qualifier: q)
            q.elements.append(e)
            cachedElements[element.id] = e
        }
        cachedQualifiers[id] = q
        return q
    }

    private func cachedElement(_ id: Int) -> CachedElement? {
        lock.lock(); defer { lock.unlock() }
        if let e = cachedElements[id] { return e }
        guard let element = source.element(withId: id) else { return nil }
        _ = cachedQualifier(element.qualifierId)
        return cachedElements[id]
    }

    private func cachedAttributeData(_ attribute: Attribute) -> CachedAttributeData {
        lock.lock(); defer { lock.unlock() }
        if let a = attributeData[attribute.id] { return a }
        let a = CachedAttributeData(data: source.attributeValue(element: nil, attribute: attribute))
        attributeData[attribute.id] = a
        return a
    }

    private func loadAttributesLocked() {
        guard !attributesLoaded else { return }
        for a in source.attributes() { cachedAttributes[a.id] = a }
        attributesLoaded = true
    }

    /// Java `clearCache()` (the "Refresh" action of the Java client).
    public func clearCache() {
        locked {
            cachedElements.removeAll()
            cachedQualifiers.removeAll()
            attributeData.removeAll()
            cachedAttributes.removeAll()
            attributesLoaded = false
            attributesByName.removeAll()
            systemQualifiersByName.removeAll()
        }
    }

    // MARK: - cached Engine methods

    public override func attributeValue(element: Element?, attribute: Attribute) -> Any? {
        guard let element = element else { return cachedAttributeData(attribute).data }
        if !attribute.attributeType.isLight { return source.attributeValue(element: element, attribute: attribute) }
        return locked {
            guard let e = cachedElement(element.id), let q = e.qualifier else { return nil }
            let i = q.index(of: attribute)
            return i >= 0 && i < e.objects.count ? e.objects[i] : nil
        }
    }

    public override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        guard let q = cachedQualifier(qualifier.id) else { return [:] }
        if attributes.contains(where: { q.index(of: $0) < 0 }) {
            return source.elements(qualifier: qualifier, attributes: attributes)
        }
        return locked { q.dataAsHash(attributes) }
    }

    public override func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        if dirtyUpdate && wireValuesEqual(attributeValue(element: element, attribute: attribute), value) { return }
        locked {
            attributeData[attribute.id] = nil
            if let element = element, attribute.attributeType.isLight, let e = cachedElements[element.id], let q = e.qualifier {
                let i = q.index(of: attribute)
                if i >= 0 && i < e.objects.count { e.objects[i] = value }
            }
        }
        source.setAttributeValue(element: element, attribute: attribute, value: value)
    }

    /// Java `CachedEngine.findElements`: equality scan of the cached values, sorted by id.
    public override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        guard let q = cachedQualifier(qualifierId) else { return [] }
        return locked {
            let i = q.index(of: attribute)
            guard i >= 0 else { return [] }
            return q.elements.filter { i < $0.objects.count && wireValuesEqual($0.objects[i], value) }
                .map(\.element).sorted { $0.id < $1.id }
        }
    }

    public override func attribute(withId id: Int) -> Attribute? {
        if let a = locked({ () -> Attribute? in loadAttributesLocked(); return cachedAttributes[id] }) { return a }
        return source.attribute(withId: id)
    }

    public override func attribute(named name: String) -> Attribute? {
        if let a = locked({ attributesByName[name] }) { return a }
        let a = source.attribute(named: name)
        if let a = a { locked { attributesByName[name] = a } }
        return a
    }

    public override func attributes() -> [Attribute] {
        locked {
            loadAttributesLocked()
            return cachedAttributes.values.sorted { $0.id < $1.id }
        }
    }

    public override func element(withId id: Int) -> Element? { cachedElement(id)?.element }

    public override func elementCount(qualifierId: Int) -> Int {
        guard let q = cachedQualifier(qualifierId) else { return 0 }
        return locked { q.elements.count }
    }

    public override func elements(qualifierId: Int) -> [Element] {
        guard let q = cachedQualifier(qualifierId) else { return [] }
        return locked { q.dataAsList() }
    }

    public override func qualifier(withId id: Int) -> Qualifier? {
        if let q = locked({ cachedQualifiers[id]?.qualifier.createSaveCopy() }) { return q }
        return source.qualifier(withId: id)
    }

    public override func qualifierId(forElement elementId: Int) -> Int {
        cachedElement(elementId)?.element.qualifierId ?? -1
    }

    public override func systemQualifier(named name: String) -> Qualifier? {
        if let q = locked({ systemQualifiersByName[name] }) { return q }
        guard let q = source.systemQualifier(named: name) else { return nil }
        locked { systemQualifiersByName[name] = q }
        return q
    }

    public override func setElementQualifier(elementId: Int, qualifierId: Int) {
        let old = self.qualifierId(forElement: elementId)
        locked {
            dropQualifierLocked(qualifierId)
            dropQualifierLocked(old)
        }
        source.setElementQualifier(elementId: elementId, qualifierId: qualifierId)
    }

    public override func updateQualifier(_ qualifier: Qualifier) {
        locked { dropQualifierLocked(qualifier.id) }
        source.updateQualifier(qualifier)
    }

    // MARK: - forwarded

    public override func createQualifier() -> Qualifier { source.createQualifier() }
    public override func createQualifier(id: Int) -> Qualifier { source.createQualifier(id: id) }
    public override func createSystemQualifier() -> Qualifier { source.createSystemQualifier() }
    public override func createSystemQualifier(id: Int) -> Qualifier { source.createSystemQualifier(id: id) }
    public override func qualifiers() -> [Qualifier] { source.qualifiers() }
    public override func systemQualifiers() -> [Qualifier] { source.systemQualifiers() }
    public override func qualifier(named name: String) -> Qualifier? { source.qualifier(named: name) }
    public override func deleteQualifier(id: Int) { source.deleteQualifier(id: id) }
    public override func createAttribute(_ type: AttributeType) -> Attribute { source.createAttribute(type) }
    public override func createAttribute(id: Int, type: AttributeType) -> Attribute { source.createAttribute(id: id, type: type) }
    public override func createSystemAttribute(_ type: AttributeType) -> Attribute { source.createSystemAttribute(type) }
    public override func systemAttributes() -> [Attribute] { source.systemAttributes() }
    public override func systemAttribute(named name: String) -> Attribute? { source.systemAttribute(named: name) }
    public override func updateAttribute(_ attribute: Attribute) { source.updateAttribute(attribute) }
    public override func deleteAttribute(id: Int) { source.deleteAttribute(id: id) }
    public override func attributeTypes() -> [AttributeType] { source.attributeTypes() }
    public override func systemAttributeTypes() -> [AttributeType] { source.systemAttributeTypes() }
    public override func createElement(qualifierId: Int) -> Element { source.createElement(qualifierId: qualifierId) }
    public override func createElement(qualifierId: Int, elementId: Int) -> Element {
        source.createElement(qualifierId: qualifierId, elementId: elementId)
    }
    public override func element(named name: String, qualifierId: Int) -> Element? { source.element(named: name, qualifierId: qualifierId) }
    public override func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        source.elements(qualifierId: qualifierId, attribute: attribute, findObjects: findObjects)
    }
    public override func deleteElement(id: Int) { source.deleteElement(id: id) }
    public override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        source.binaryElements(qualifierId: qualifierId, attributeIds: attributeIds)
    }
    public override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        source.binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    public override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        source.binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branchId)
    }
    @discardableResult
    public override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        source.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }
    public override func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] { source.attributeWhatWillBeDeleted(elementId: elementId) }
    public override func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        source.attributesWhatWillBeDeleted(elementId: elementId, attributes: attributes)
    }
    public override func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        source.attributePropertyWhatWillBeDeleted(attributeId: attributeId)
    }
    public override func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        source.attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: attributeId)
    }
    public override var id: Int { source.id }
    public override func streamNames() -> [String] { source.streamNames() }
    @discardableResult
    public override func deleteStream(path: String) -> Bool { source.deleteStream(path: path) }
    public override func stream(path: String) -> Data? { source.stream(path: path) }
    public override func setStream(path: String, data: Data?) { source.setStream(path: path, data: data) }
    public override func setUndoableStream(path: String, data: Data?) { source.setUndoableStream(path: path, data: data) }
    public override func nextValue(sequence: String) -> Int { source.nextValue(sequence: sequence) }
    public override func setCalculateInfo(_ info: CalculateInfo) { source.setCalculateInfo(info) }
    public override func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        source.calculateInfo(elementId: elementId, attributeId: attributeId)
    }
    public override func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        source.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculate)
    }
    public override func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        source.findCalculateInfos(like: pattern, autoRecalculate: autoRecalculate)
    }
    @discardableResult
    public override func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        source.createBranch(parent: parent, reason: reason, type: type, module: module)
    }
    public override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        source.createBranch(parent: parent, branchId: branchId, reason: reason, type: type, module: module)
        clearCache()
    }
    public override func deleteBranch(_ branchId: Int) { source.deleteBranch(branchId) }
    public override var activeBranch: Int { source.activeBranch }
    public override func setActiveBranch(_ branchId: Int) {
        source.setActiveBranch(branchId)
        clearCache()
    }
    public override func rootBranch() -> Branch { source.rootBranch() }
    public override func updateBranch(_ branch: Branch) { source.updateBranch(branch) }
    public override func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any? {
        source.toUserValue(attribute: attribute, element: element, value: value)
    }
    public override func replaceElements(_ oldElements: [Element], with newElement: Element) {
        source.replaceElements(oldElements, with: newElement)
    }
    public override var delegate: IEngine? { source.delegate }
    public override func functionalInterface(ofType type: Any.Type) -> Any? { source.functionalInterface(ofType: type) }

    // Stream/formula listeners live on the source (Java CachedEngine did the same).
    public override func addStreamListener(_ listener: StreamListener) { source.addStreamListener(listener) }
    public override func removeStreamListener(_ listener: StreamListener) { source.removeStreamListener(listener) }
    public override func streamListeners() -> [StreamListener] { source.streamListeners() }
    public override func addFormulaListener(_ listener: FormulaListener) { source.addFormulaListener(listener) }
    public override func removeFormulaListener(_ listener: FormulaListener) { source.removeFormulaListener(listener) }
    public override func formulaListeners() -> [FormulaListener] { source.formulaListeners() }

    // MARK: - Journaled (forwarded)

    public func canUndo() -> Bool { source.canUndo() }
    public func canRedo() -> Bool { source.canRedo() }
    public func startUserTransaction() { source.startUserTransaction() }
    public func commitUserTransaction() { source.commitUserTransaction() }
    public func rollbackUserTransaction() { source.rollbackUserTransaction() }
    public func redoUserTransaction() { source.redoUserTransaction() }
    public func undoUserTransaction() { source.undoUserTransaction() }
    public func addJournalListener(_ listener: JournalListener) { source.addJournalListener(listener) }
    public func removeJournalListener(_ listener: JournalListener) { source.removeJournalListener(listener) }
    public func journalListeners() -> [JournalListener] { source.journalListeners() }
    public func isUserTransactionStarted() -> Bool { source.isUserTransactionStarted() }
    public func close() { source.close() }
    public var isEnabled: Bool {
        get { source.isEnabled }
        set { source.isEnabled = newValue }
    }
    public func setNoUndoPoint() { source.setNoUndoPoint() }
    public var branch: Int { source.branch }
}
