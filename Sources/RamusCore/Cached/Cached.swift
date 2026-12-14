// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.cached.*.

import Foundation

/// Java `Cached`.
public protocol Cached: AnyObject {
    func clearCache()
}

/// Java `CachedData`: cache storage shareable between several `CachedEngine`s of one
/// model (server sessions), one `CacheHolder` per branch, reference counted.
public final class CachedData {
    public final class CacheHolder {
        public var elements: [Int: CachedElement] = [:]
        public var qualifiers: [Int: CachedQualifier] = [:]
        public var attributeData: [Int: CachedAttributeData] = [:]
        public var systemQualifiers: [String: Qualifier] = [:]
        public var systemAttributes: [String: Attribute] = [:]
        public var attributes: [Int: Attribute] = [:]
        var count = 0
    }

    private let lock = NSLock()
    private var branchHolders: [Int: CacheHolder] = [:]

    public init() {}

    /// Java `getCacheHolder(Long)` (increments the reference count).
    public func cacheHolder(branchId: Int) -> CacheHolder {
        lock.lock(); defer { lock.unlock() }
        let h = branchHolders[branchId] ?? CacheHolder()
        branchHolders[branchId] = h
        h.count += 1
        return h
    }

    /// Java `removeCacheHolder(Long)`.
    public func removeCacheHolder(branchId: Int) {
        lock.lock(); defer { lock.unlock() }
        guard let h = branchHolders[branchId] else { return }
        h.count -= 1
        if h.count <= 0 { branchHolders[branchId] = nil }
    }
}

/// Java `CachedAttributeData`.
public final class CachedAttributeData {
    public var data: Any?
    public init(data: Any? = nil) { self.data = data }
}

/// Java `CachedElement`.
public final class CachedElement {
    public var objects: [Any?]
    public var element: Element
    public weak var qualifier: CachedQualifier?
    public init(element: Element, objects: [Any?], qualifier: CachedQualifier?) {
        self.element = element
        self.objects = objects
        self.qualifier = qualifier
    }
}

/// Java `CachedQualifier`.
public final class CachedQualifier {
    public var qualifier: Qualifier
    public private(set) var allAttributes: [Attribute] = []
    public var elements: [CachedElement] = []
    private var indexes: [Int: Int] = [:]

    public init(qualifier: Qualifier) { self.qualifier = qualifier }

    /// Java `buildAttributes()`.
    public func buildAttributes() -> [Attribute] { qualifier.attributes + qualifier.systemAttributes }

    /// Java `setAllAttributes(Attribute[])`.
    public func setAllAttributes(_ attributes: [Attribute]) {
        allAttributes = attributes
        indexes = [:]
        for (i, a) in attributes.enumerated() { indexes[a.id] = i }
    }

    /// Java `getIndex(Attribute)`; -1 if missing.
    public func index(of attribute: Attribute) -> Int { indexes[attribute.id] ?? -1 }

    /// Java `getDataAsHash(List<Attribute>)`.
    public func dataAsHash(_ attributes: [Attribute]) -> [Element: [Any?]] {
        let idx = attributes.map(index(of:))
        var res: [Element: [Any?]] = [:]
        for e in elements {
            res[e.element] = idx.map { $0 >= 0 && $0 < e.objects.count ? e.objects[$0] : nil }
        }
        return res
    }

    /// Java `getDataAsList()`.
    public func dataAsList() -> [Element] { elements.map { $0.element } }
}

/// Java `CachedEngine`: read-through cache over an `Engine` (usually the `JournaledEngine`).
/// Qualifiers are loaded with all their elements and light attribute values on first use and
/// kept current through the source engine's events, which are then re-dispatched to this
/// engine's own listeners (so listeners always see an up-to-date cache).
open class CachedEngine: ForwardingEngine, Cached {
    public let cachedData: CachedData
    /// Java `dirtyUpdate`: skip `setAttributeValue` when the value did not change.
    public let dirtyUpdate: Bool
    private var holder: CachedData.CacheHolder
    private let hub = AbstractEngine()
    private let lock = NSRecursiveLock()
    private var sourceListeners: [AnyObject] = []

    /// Java `CachedEngine(Engine deligate)` / `(Engine, CachedData)`.
    public convenience init(source: Engine, cachedData: CachedData = CachedData()) {
        self.init(source: source, addListeners: true, dirtyUpdate: false, cachedData: cachedData)
    }

    /// Java `CachedEngine(Engine, boolean addListeners, boolean dirtyUpdate[, CachedData])`.
    public init(source: Engine, addListeners: Bool, dirtyUpdate: Bool, cachedData: CachedData = CachedData()) {
        self.cachedData = cachedData
        self.dirtyUpdate = dirtyUpdate
        self.holder = cachedData.cacheHolder(branchId: source.activeBranch)
        super.init(base: source)
        reloadAttributes()
        if addListeners { installSourceListeners() }
    }

    /// Java `getSource()`.
    public var source: Engine { base }

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    private func reloadAttributes() {
        holder.attributes = [:]
        for a in base.attributes() { holder.attributes[a.id] = a }
    }

    // MARK: source listeners

    private func installSourceListeners() {
        let eal = ElementAttributeAdapter { [weak self] event in
            guard let self = self else { return }
            self.locked {
                if let element = event.element {
                    if let e = self.holder.elements[element.id], let q = e.qualifier, let attr = event.attribute {
                        let i = q.index(of: attr)
                        if i >= 0 && i < e.objects.count { e.objects[i] = event.newValue }
                        if q.qualifier.attributeForName == attr.id {
                            e.element.name = event.newValue.map { "\($0)" } ?? ""
                        }
                    }
                } else if let attr = event.attribute, let a = self.holder.attributeData[attr.id] {
                    a.data = event.newValue
                }
            }
            self.hub.attributeChanged(event)
        }
        base.addElementAttributeListener(eal, qualifier: nil)

        let el = ElementAdapter(elementCreated: { [weak self] event in
            guard let self = self, let element = event.newElement else { return }
            self.locked {
                if let q = self.holder.qualifiers[element.qualifierId] {
                    let e = CachedElement(element: element, objects: Array(repeating: nil, count: q.allAttributes.count), qualifier: q)
                    q.elements.append(e)
                    self.holder.elements[element.id] = e
                }
            }
            self.hub.elementCreated(event)
        }, elementDeleted: { [weak self] event in
            guard let self = self else { return }
            if let element = event.oldElement {
                self.locked {
                    if let e = self.holder.elements.removeValue(forKey: element.id) {
                        e.qualifier?.elements.removeAll { $0 === e }
                    }
                }
            }
            self.hub.elementDeleted(event)
        }, beforeElementDeleted: { [weak self] event in
            self?.hub.beforeElementDeleted(event)
        })
        base.addElementListener(el, qualifier: nil)

        let ql = QualifierAdapter(qualifierCreated: { [weak self] e in
            self?.hub.fireQualifierCreated(e)
        }, qualifierDeleted: { [weak self] event in
            guard let self = self else { return }
            if let old = event.oldQualifier {
                self.locked {
                    self.dropQualifier(old.id)
                    if old.isSystem { self.holder.systemQualifiers[old.name] = nil }
                }
            }
            self.hub.fireQualifierDeleted(event)
        }, qualifierUpdated: { [weak self] event in
            guard let self = self else { return }
            if let old = event.oldQualifier {
                self.locked {
                    if let q = self.holder.qualifiers[old.id], let n = event.newQualifier {
                        let before = q.buildAttributes()
                        q.qualifier = n
                        if before != q.buildAttributes() { self.dropQualifier(old.id) }
                    }
                    if old.isSystem, self.holder.systemQualifiers[old.name] != nil {
                        self.holder.systemQualifiers[old.name] = event.newQualifier
                    }
                }
            }
            self.hub.fireQualifierUpdated(event)
        }, beforeQualifierUpdated: { [weak self] e in
            self?.hub.fireBeforeQualifierUpdated(e)
        })
        base.addQualifierListener(ql)

        let al = AttributeAdapter(attributeUpdated: { [weak self] event in
            guard let self = self else { return }
            self.locked {
                if let old = event.oldValue as? Attribute { self.holder.systemAttributes[old.name] = nil }
                if let a = event.attribute { self.holder.attributes[a.id] = event.newValue as? Attribute }
            }
            self.hub.fireAttributeUpdated(event)
        }, attributeCreated: { [weak self] event in
            guard let self = self else { return }
            self.locked { if let a = event.attribute { self.holder.attributes[a.id] = event.newValue as? Attribute } }
            self.hub.fireAttributeCreated(event)
        }, attributeDeleted: { [weak self] event in
            guard let self = self else { return }
            self.locked {
                if let a = (event.oldValue as? Attribute) ?? event.attribute {
                    self.holder.attributes[a.id] = nil
                    self.holder.attributeData[a.id] = nil
                    self.holder.systemAttributes[a.name] = nil
                }
            }
            self.hub.fireAttributeDeleted(event)
        }, beforeAttributeDeleted: { [weak self] e in
            self?.hub.fireBeforeAttributeDeleted(e)
        })
        base.addAttributeListener(al)

        let bl = BranchAdapter(branchCreated: { [weak self] e in
            self?.hub.fireBranchCreated(e)
        }, branchDeleted: { [weak self] e in
            self?.hub.fireBranchDeleted(e)
        }, branchActivated: { [weak self] e in
            self?.clearCache()
            self?.hub.fireBranchActivated(e)
        })
        base.addBranchListener(bl)
        sourceListeners = [eal, el, ql, al, bl]
    }

    /// Removes the listeners this cache installed on the source engine.
    public func detachFromSource() {
        for l in sourceListeners {
            if let x = l as? ElementAttributeListener { base.removeElementAttributeListener(x, qualifier: nil) }
            if let x = l as? ElementListener { base.removeElementListener(x, qualifier: nil) }
            if let x = l as? QualifierListener { base.removeQualifierListener(x) }
            if let x = l as? AttributeListener { base.removeAttributeListener(x) }
            if let x = l as? BranchListener { base.removeBranchListener(x) }
        }
        sourceListeners = []
    }

    private func dropQualifier(_ id: Int) {
        if let q = holder.qualifiers.removeValue(forKey: id) {
            for e in q.elements { holder.elements[e.element.id] = nil }
        }
    }

    // MARK: own listeners (Java: CachedEngine extends AbstractEngine)

    open override func addAttributeListener(_ listener: AttributeListener) { hub.addAttributeListener(listener) }
    open override func removeAttributeListener(_ listener: AttributeListener) { hub.removeAttributeListener(listener) }
    open override func attributeListeners() -> [AttributeListener] { hub.attributeListeners() }
    open override func addElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        hub.addElementListener(listener, qualifier: qualifier)
    }
    open override func removeElementListener(_ listener: ElementListener, qualifier: Qualifier?) {
        hub.removeElementListener(listener, qualifier: qualifier)
    }
    open override func elementListeners(qualifier: Qualifier?) -> [ElementListener] { hub.elementListeners(qualifier: qualifier) }
    open override func addQualifierListener(_ listener: QualifierListener) { hub.addQualifierListener(listener) }
    open override func removeQualifierListener(_ listener: QualifierListener) { hub.removeQualifierListener(listener) }
    open override func qualifierListeners() -> [QualifierListener] { hub.qualifierListeners() }
    open override func addElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        hub.addElementAttributeListener(listener, qualifier: qualifier)
    }
    open override func removeElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?) {
        hub.removeElementAttributeListener(listener, qualifier: qualifier)
    }
    open override func elementAttributeListeners(qualifierId: Int) -> [ElementAttributeListener] {
        hub.elementAttributeListeners(qualifierId: qualifierId)
    }
    open override func addBranchListener(_ listener: BranchListener) { hub.addBranchListener(listener) }
    open override func removeBranchListener(_ listener: BranchListener) { hub.removeBranchListener(listener) }
    open override func branchListeners() -> [BranchListener] { hub.branchListeners() }

    // MARK: cache loading

    /// Java `getCachedAttribute(Attribute)` (attribute property value).
    open func cachedAttribute(_ attribute: Attribute) -> CachedAttributeData {
        locked {
            if let a = holder.attributeData[attribute.id] { return a }
            let a = CachedAttributeData(data: base.attributeValue(element: nil, attribute: attribute))
            holder.attributeData[attribute.id] = a
            return a
        }
    }

    private func cachedQualifier(_ id: Int) -> CachedQualifier? {
        locked {
            if let q = holder.qualifiers[id] { return q }
            guard let qualifier = base.qualifier(withId: id) else { return nil }
            let q = CachedQualifier(qualifier: qualifier)
            let attributes = q.buildAttributes()
            q.setAllAttributes(attributes)
            for (element, values) in base.elements(qualifier: qualifier, attributes: attributes) {
                let e = CachedElement(element: element, objects: values, qualifier: q)
                q.elements.append(e)
                holder.elements[element.id] = e
            }
            q.elements.sort { $0.element.id < $1.element.id }
            holder.qualifiers[id] = q
            return q
        }
    }

    private func cachedElement(_ id: Int) -> CachedElement? {
        locked {
            if let e = holder.elements[id] { return e }
            guard let element = base.element(withId: id) else { return nil }
            _ = cachedQualifier(element.qualifierId)
            return holder.elements[id]
        }
    }

    // MARK: cached reads

    open override func attributeValue(element: Element?, attribute: Attribute) -> Any? {
        guard let element = element else { return cachedAttribute(attribute).data }
        if !attribute.attributeType.isLight { return base.attributeValue(element: element, attribute: attribute) }
        guard let e = cachedElement(element.id), let q = e.qualifier else { return nil }
        let i = q.index(of: attribute)
        return i >= 0 && i < e.objects.count ? e.objects[i] : nil
    }

    open override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        guard let q = cachedQualifier(qualifier.id) else { return [:] }
        if attributes.contains(where: { q.index(of: $0) < 0 }) { return base.elements(qualifier: qualifier, attributes: attributes) }
        return locked { q.dataAsHash(attributes) }
    }

    open override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        guard let q = cachedQualifier(qualifierId) else { return [] }
        let i = q.index(of: attribute)
        guard i >= 0 else { return [] }
        return locked {
            q.elements.filter { JournaledEngine.objectEquals(value, i < $0.objects.count ? $0.objects[i] : nil) }
                .map { $0.element }.sorted { $0.id < $1.id }
        }
    }

    open override func attribute(withId id: Int) -> Attribute? {
        locked { holder.attributes[id] } ?? base.attribute(withId: id)
    }

    /// Java caches name lookups in `systemAttributes` (sic).
    open override func attribute(named name: String) -> Attribute? {
        if let a = locked({ holder.systemAttributes[name] }) { return a }
        let a = base.attribute(named: name)
        if let a = a { locked { holder.systemAttributes[name] = a } }
        return a
    }

    /// Java returned the cached map's values; Swift keeps the source order (by name).
    open override func attributes() -> [Attribute] {
        locked { holder.attributes.values.sorted { JavaFormat.compareUTF16($0.name, $1.name) < 0 } }
    }

    open override func element(withId id: Int) -> Element? { cachedElement(id)?.element }

    open override func elementCount(qualifierId: Int) -> Int { cachedQualifier(qualifierId).map { q in locked { q.elements.count } } ?? 0 }

    open override func elements(qualifierId: Int) -> [Element] {
        guard let q = cachedQualifier(qualifierId) else { return [] }
        return locked { q.dataAsList() }
    }

    open override func qualifier(withId id: Int) -> Qualifier? {
        if let q = locked({ holder.qualifiers[id] }) { return q.qualifier.createSaveCopy() }
        return base.qualifier(withId: id)
    }

    open override func qualifierId(forElement elementId: Int) -> Int { element(withId: elementId)?.qualifierId ?? -1 }

    open override func systemQualifier(named name: String) -> Qualifier? {
        if let q = locked({ holder.systemQualifiers[name] }) { return q }
        guard let q = base.systemQualifier(named: name) else { return nil }
        locked { holder.systemQualifiers[name] = q }
        return q
    }

    // MARK: writes

    open override func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        if dirtyUpdate && JournaledEngine.objectEquals(attributeValue(element: element, attribute: attribute), value) { return }
        locked {
            holder.attributeData[attribute.id] = nil
            if let element = element, attribute.attributeType.isLight,
               let e = holder.elements[element.id], let q = e.qualifier {
                let i = q.index(of: attribute)
                if i >= 0 && i < e.objects.count { e.objects[i] = value }
            }
        }
        aSetAttribute(element: element, attribute: attribute, value: value)
    }

    /// Java `aSetAttribute` (AsyncCachedEngine overrides it).
    open func aSetAttribute(element: Element?, attribute: Attribute, value: Any?) {
        base.setAttributeValue(element: element, attribute: attribute, value: value)
    }

    open override func setElementQualifier(elementId: Int, qualifierId: Int) {
        let oldQ = base.qualifierId(forElement: elementId)
        locked {
            dropQualifier(qualifierId)
            dropQualifier(oldQ)
        }
        aSetElementQualifier(elementId: elementId, qualifierId: qualifierId)
    }

    /// Java `aSetElementQualifier`.
    open func aSetElementQualifier(elementId: Int, qualifierId: Int) {
        base.setElementQualifier(elementId: elementId, qualifierId: qualifierId)
    }

    open override func updateQualifier(_ qualifier: Qualifier) {
        locked { dropQualifier(qualifier.id) }
        aUpdateQualifier(qualifier)
    }

    /// Java `aUpdateQualifier`.
    open func aUpdateQualifier(_ qualifier: Qualifier) { base.updateQualifier(qualifier) }

    /// Drops all cached data of the current branch.
    open func clearCache() {
        locked {
            holder.elements = [:]
            holder.qualifiers = [:]
            holder.attributeData = [:]
            holder.systemAttributes = [:]
            holder.systemQualifiers = [:]
            reloadAttributes()
        }
    }

    // MARK: branches (switch cache holders)

    private func switchHolder(from old: Int) {
        cachedData.removeCacheHolder(branchId: old)
        locked {
            holder = cachedData.cacheHolder(branchId: base.activeBranch)
            reloadAttributes()
        }
    }

    open override func setActiveBranch(_ branchId: Int) {
        let old = base.activeBranch
        base.setActiveBranch(branchId)
        switchHolder(from: old)
    }

    /// Java called `deleteAttribute(branch)` here (a bug); Swift deletes the branch.
    open override func deleteBranch(_ branchId: Int) {
        let old = base.activeBranch
        base.deleteBranch(branchId)
        switchHolder(from: old)
    }

    open override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        let old = base.activeBranch
        base.createBranch(parent: parent, branchId: branchId, reason: reason, type: type, module: module)
        switchHolder(from: old)
    }

    /// Java `removeBranchCache()`.
    public func removeBranchCache() { cachedData.removeCacheHolder(branchId: base.activeBranch) }
}

/// Java `AsyncCachedEngine`: writes are queued on `queue` (Java `BlockingQueue<Runnable>`
/// consumed by a worker thread); cache misses and `clearCache` wait for the queue.
open class AsyncCachedEngine: CachedEngine {
    public let queue: DispatchQueue?
    private let key = DispatchSpecificKey<UInt8>()

    /// Java `AsyncCachedEngine(Engine, BlockingQueue<Runnable>)` (dirty updates on).
    public init(source: Engine, queue: DispatchQueue) {
        self.queue = queue
        queue.setSpecific(key: key, value: 1)
        super.init(source: source, addListeners: true, dirtyUpdate: true)
    }

    public override init(source: Engine, addListeners: Bool, dirtyUpdate: Bool, cachedData: CachedData = CachedData()) {
        self.queue = nil
        super.init(source: source, addListeners: addListeners, dirtyUpdate: dirtyUpdate, cachedData: cachedData)
    }

    /// Java `syncCall(Runnable)`.
    public func syncCall<R>(_ body: () -> R) -> R {
        guard let q = queue, DispatchQueue.getSpecific(key: key) == nil else { return body() }
        return q.sync(execute: body)
    }

    /// Java `asyncCall(Runnable)`.
    public func asyncCall(_ body: @escaping () -> Void) {
        guard let q = queue else { body(); return }
        q.async(execute: body)
    }

    open override func clearCache() { syncCall { super.clearCache() } }

    open override func replaceElements(_ oldElements: [Element], with newElement: Element) {
        syncCall { super.replaceElements(oldElements, with: newElement) }
    }

    open override func cachedAttribute(_ attribute: Attribute) -> CachedAttributeData {
        syncCall { super.cachedAttribute(attribute) }
    }

    open override func aSetAttribute(element: Element?, attribute: Attribute, value: Any?) {
        asyncCall { [weak self] in self?.callSuperSetAttribute(element, attribute, value) }
    }
    private func callSuperSetAttribute(_ e: Element?, _ a: Attribute, _ v: Any?) { super.aSetAttribute(element: e, attribute: a, value: v) }

    open override func aSetElementQualifier(elementId: Int, qualifierId: Int) {
        asyncCall { [weak self] in self?.callSuperSetElementQualifier(elementId, qualifierId) }
    }
    private func callSuperSetElementQualifier(_ e: Int, _ q: Int) { super.aSetElementQualifier(elementId: e, qualifierId: q) }

    open override func aUpdateQualifier(_ qualifier: Qualifier) {
        asyncCall { [weak self] in self?.callSuperUpdateQualifier(qualifier) }
    }
    private func callSuperUpdateQualifier(_ q: Qualifier) { super.aUpdateQualifier(q) }
}
