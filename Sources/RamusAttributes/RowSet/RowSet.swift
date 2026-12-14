// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.common.RowSet.

import Foundation
import RamusCore

/// Java `RowSet`: the elements of one qualifier as a tree of `Row`s (ordered by the
/// `HierarchicalPersistent` parent/previous chain), with cached values of the given attributes,
/// kept in sync with the engine through element / element-attribute / qualifier listeners.
///
/// ```swift
/// let rs = RowSet(engine: engine, qualifier: q, attributes: q.attributes)
/// for row in rs.allRows() { print(row.code, row.name, row.attribute(at: 0) ?? "") }
/// let child = rs.createRow(rs.root.childAt(0))   // one undo step (user transaction)
/// rs.close()                                    // unregisters the listeners
/// ```
///
/// Threading: like the engine, confine a RowSet to the engine's thread.
open class RowSet {
    /// Java `RowSet.RowCreater` (sic): factory for (subclassed) rows; `element == nil` -> root.
    public typealias RowCreater = (_ element: Element?, _ rowSet: RowSet, _ attributes: [Attribute], _ objects: [Any?]) -> Row

    /// Java `RowSet.RootRow`: the invisible root; named after the qualifier.
    open class RootRow: Row {
        public let qualifier: Qualifier

        public init(qualifier: Qualifier, rowSet: RowSet, attributes: [Attribute], objects: [Any?]) {
            self.qualifier = qualifier
            super.init(element: nil, rowSet: rowSet, attributes: attributes, objects: objects)
        }

        open override var name: String { qualifier.name }

        open override func hash(into hasher: inout Hasher) { hasher.combine(qualifier) }

        open override func isEqual(to other: Row) -> Bool {
            if let o = other as? RootRow { return qualifier == o.qualifier }
            return super.isEqual(to: other)
        }
    }

    // MARK: Element load filters (Java static ServiceLoader block)

    private static let filtersLock = NSLock()
    nonisolated(unsafe) private static var _elementLoadFilters: [ElementLoadFilter]?

    /// Java static `elementLoadFilters`: loaded once from
    /// `ServiceRegistry.services(of: ElementLoadFilter.self)` on first use (Java: class load).
    public static var elementLoadFilters: [ElementLoadFilter] {
        get {
            filtersLock.lock(); defer { filtersLock.unlock() }
            if let f = _elementLoadFilters { return f }
            let f = AdditionalPluginLoader.loadProviders(ElementLoadFilter.self)
            _elementLoadFilters = f
            return f
        }
        set {
            filtersLock.lock(); _elementLoadFilters = newValue; filtersLock.unlock()
        }
    }

    // MARK: State

    /// Java protected `engine`.
    public let engine: Engine
    /// Java `getAttributes()`: the attributes given at construction (without the hierarchy one).
    public private(set) var attributes: [Attribute]
    /// Java `getQualifier()` (replaced when the engine reports a qualifier update).
    public private(set) var qualifier: Qualifier
    /// Java protected `rowHash` (element id -> row), iterated in `java.util.Hashtable` order.
    public var rowHashTable = JavaHashtable<Int, Row>(hash: JavaHash.long)
    /// Java protected `root` (nil after `close()` or for the uninitialized 2-argument init).
    public var root: Row!
    /// Java `getHAttribute()`: the `HierarchicalAttribute`.
    public private(set) var hAttribute: Attribute!
    /// Java `getAttributesWithH()`: `[hAttribute] + attributes`.
    public private(set) var attributesWithH: [Attribute] = []
    private var attributeIndexes: [Int: Int] = [:]
    private let readOnly: Bool
    private var listenerList = EventListenerList()
    /// Java protected `rowCreater`.
    public var rowCreater: RowCreater?

    private static let staticLock = NSLock()
    nonisolated(unsafe) private static var currentThread: Thread?

    private var qualifierListener: QualifierAdapter!
    private var attributeListener: ElementAttributeAdapter!
    private var elementListener: ElementAdapter!

    /// Java `RowSet(Engine, Qualifier, Attribute[], RowCreater, boolean readOnly)` (and the
    /// shorter overloads). `readOnly` row sets don't listen to the engine.
    public init(engine: Engine, qualifier: Qualifier, attributes: [Attribute], rowCreater: RowCreater? = nil,
                readOnly: Bool = false) {
        self.readOnly = readOnly
        self.qualifier = qualifier
        self.attributes = attributes
        self.engine = engine
        self.rowCreater = rowCreater
        makeListeners()
        initRows()
    }

    /// Java `RowSet(Engine, Qualifier)`: does **not** load rows (for subclasses that build their
    /// own tree).
    public init(engine: Engine, qualifier: Qualifier) {
        self.qualifier = qualifier
        self.engine = engine
        self.readOnly = false
        self.attributes = []
        makeListeners()
    }

    /// Java `setRowCreater(RowCreater)`.
    open func setRowCreater(_ rowCreater: RowCreater?) {
        self.rowCreater = rowCreater
    }

    private func makeListeners() {
        qualifierListener = QualifierAdapter(qualifierUpdated: { [weak self] event in
            guard let self = self, let newQualifier = event.newQualifier, newQualifier.id == self.qualifier.id else { return }
            guard let qualifier2 = self.engine.qualifier(withId: self.qualifier.id) else { return }
            if qualifier2.attributeForName != self.qualifier.attributeForName {
                for row in self.allRows() { row.updateElement() }
            }
            self.qualifier = qualifier2
        })
        attributeListener = ElementAttributeAdapter { [weak self] event in
            self?.attributeChanged(event)
        }
        elementListener = ElementAdapter(
            elementCreated: { [weak self] event in self?.elementCreated(event) },
            elementDeleted: { [weak self] event in self?.elementDeleted(event) })
    }

    /// Java default `rowCreater`.
    private func makeRow(_ element: Element?, _ attributes: [Attribute], _ objects: [Any?]) -> Row {
        if let creater = rowCreater {
            return creater(element, self, attributes, objects)
        }
        if element == nil {
            return RootRow(qualifier: qualifier, rowSet: self, attributes: attributes, objects: objects)
        }
        return Row(element: element, rowSet: self, attributes: attributes, objects: objects)
    }

    // MARK: Loading (Java private init())

    private func initRows() {
        rowHashTable.removeAll()
        guard let h = engine.pluginProperty(pluginName: "Core", key: HierarchicalPlugin.HIERARHICAL_ATTRIBUTE) as? Attribute else {
            preconditionFailure("RowSet requires HierarchicalPlugin (RamusAttributes.registerPlugins())")
        }
        hAttribute = h
        let attributeList = [h] + attributes
        attributesWithH = attributeList
        for (i, a) in attributesWithH.enumerated() { attributeIndexes[a.id] = i }
        root = makeRow(nil, attributesWithH, [Any?](repeating: nil, count: attributesWithH.count))

        // Non-light attributes are not loaded (their slots stay nil).
        let lightIndexes = attributeList.indices.filter { attributeList[$0].attributeType.isLight }
        let lightAttributes = lightIndexes.map { attributeList[$0] }
        let hash = engine.elements(qualifier: qualifier, attributes: lightAttributes)

        var rootCandidate: Row?
        for (element, objects) in RowSet.javaIterationOrder(hash) {
            var objects2: [Any?]
            if lightIndexes.count == attributeList.count {
                objects2 = objects
            } else {
                objects2 = [Any?](repeating: nil, count: attributeList.count)
                for (k, i) in lightIndexes.enumerated() where k < objects.count { objects2[i] = objects[k] }
            }
            let row = makeRow(element, attributesWithH, objects2)
            rowHashTable.put(element.id, row)
            if let p = objects.first as? HierarchicalPersistent, p.parentElementId == -1, p.previousElementId == -1 {
                rootCandidate = row
            }
        }

        for (_, row) in rowHashTable.entries {
            var p: HierarchicalPersistent! = row.hierarchicalPersistent
            if p == nil {
                p = HierarchicalPersistent()
                p.parentElementId = -1
                p.previousElementId = rootCandidate?.elementId ?? -1
                let start = isUserTransactionStarted()
                if !start { startUserTransaction() }
                row.setAttribute(attributeList[0], p)
                if !start { commitUserTransaction() }
                row.setNativeHierarchicalPersistent(p)
                if rootCandidate == nil { rootCandidate = row }
            }
            var parent: Row! = findRow(p.parentElementId)
            if parent == nil {
                parent = root
            } else if parent.elementId == row.elementId {
                parent = root
            }
            parent.children.append(row)
            row.setNativeParent(parent)
        }
        RowSet.resort(&root.children)
        for (_, row) in rowHashTable.entries {
            RowSet.resort(&row.children)
        }
        filterChildren(root)
        if !readOnly {
            engine.addElementAttributeListener(attributeListener, qualifier: qualifier)
            engine.addElementListener(elementListener, qualifier: qualifier)
            engine.addQualifierListener(qualifierListener)
        }
        postInit()
    }

    /// Order in which Java visited `engine.getElements(...)`: `IEngineImpl` filled a Hashtable in
    /// `ORDER BY ELEMENT_ID` order, `AbstractJournaledEngine` copied it into a second Hashtable.
    static func javaIterationOrder(_ hash: [Element: [Any?]]) -> [(key: Element, value: [Any?])] {
        func elementHash(_ e: Element) -> Int32 { JavaHash.element(id: e.id, qualifierId: e.qualifierId) }
        var a = JavaHashtable<Element, [Any?]>(hash: elementHash)
        for e in hash.keys.sorted(by: { $0.id < $1.id }) { a.put(e, hash[e]!) }
        var b = JavaHashtable<Element, [Any?]>(hash: elementHash)
        for (k, v) in a.entries { b.put(k, v) }
        return b.entries
    }

    private func filterChildren(_ parent: Row) {
        var i = 0
        while i < parent.children.count {
            let row = parent.children[i]
            if filter(row.element) {
                parent.children.remove(at: i)
            } else {
                i += 1
            }
            filterChildren(row)
        }
    }

    /// Java `filter(Element)`: true = hide the element.
    open func filter(_ element: Element?) -> Bool {
        for f in RowSet.elementLoadFilters where !f.load(element, rowSet: self) {
            return true
        }
        return false
    }

    /// Java `postInit()` hook.
    open func postInit() {}

    /// Java `resort(List<Row>)`: orders siblings along the previous-element chain.
    static func resort(_ list: inout [Row]) {
        if list.isEmpty { return }
        replace(&list, 0, -1)
        var i = 1
        while i < list.count {
            replace(&list, i, list[i - 1].elementId)
            i += 1
        }
    }

    private static func replace(_ list: inout [Row], _ pos: Int, _ prev: Int) {
        var i = pos
        while i < list.count {
            if list[i].hierarchicalPersistent?.previousElementId == prev {
                let row = list.remove(at: i)
                list.insert(row, at: pos)
            }
            i += 1
        }
    }

    // MARK: Transactions

    /// Java `commitUserTransaction()`.
    open func commitUserTransaction() {
        (engine as? Journaled)?.commitUserTransaction()
    }

    /// Java `startUserTransaction()`.
    open func startUserTransaction() {
        (engine as? Journaled)?.startUserTransaction()
    }

    private func isUserTransactionStarted() -> Bool {
        (engine as? Journaled)?.isUserTransactionStarted() ?? false
    }

    // MARK: Lifecycle

    /// Java `close()`: unregisters the listeners and drops the rows.
    open func close() {
        if !readOnly {
            engine.removeElementAttributeListener(attributeListener, qualifier: qualifier)
            engine.removeElementListener(elementListener, qualifier: qualifier)
            engine.removeQualifierListener(qualifierListener)
        }
        rowHashTable.removeAll()
        root?.children.removeAll()
        root = nil
    }

    /// Java `refresh()`.
    open func refresh() {
        close()
        initRows()
    }

    // MARK: Lookup

    /// Java `findRow(long)`.
    open func findRow(_ elementId: Int) -> Row? { rowHashTable[elementId] }

    /// Java `findRow(String)`: first row (pre-order) whose name equals `name`.
    open func findRow(named name: String) -> Row? {
        allRows().first { $0.name == name }
    }

    /// Java `getRowHash()` (unordered view; use `rowHashTable` for Java's order).
    public var rowHash: [Int: Row] { rowHashTable.dictionary }

    /// Java `getAttributeIndex(Attribute)`: index into `attributesWithH`, -1 if absent.
    open func attributeIndex(_ attribute: Attribute) -> Int {
        attributeIndexes[attribute.id] ?? -1
    }

    /// Java `getAllRows()`: every row in tree pre-order.
    open func allRows() -> [Row] {
        var res: [Row] = []
        if let root = root { addChildren(&res, root.children) }
        return res
    }

    private func addChildren(_ res: inout [Row], _ children: [Row]) {
        for row in children {
            res.append(row)
            addChildren(&res, row.children)
        }
    }

    // MARK: Editing

    /// Java `createRow(Row)`: new element appended as last child of `parent` (root if nil).
    @discardableResult
    open func createRow(_ parent: Row?) -> Row {
        createRow(parent, callback: { _ in })
    }

    /// Java `createRow(Row, ElementCreationCallback)`.
    @discardableResult
    open func createRow(_ parent: Row?, callback: ElementCreationCallback) -> Row {
        let parent: Row = parent ?? root
        let started = isUserTransactionStarted()
        if !started { startUserTransaction() }
        defer { if !started { commitUserTransaction() } }
        let element = engine.createElement(qualifierId: qualifier.id)
        callback(element)
        let row = rowHashTable[element.id] ?? createNativeRow(element)!
        row.setParent(parent)
        for listener in rowChildListeners() {
            listener.addedByThisRowSet(row)
        }
        return row
    }

    /// Java `createRow(Row, Element)`: adds an existing element as last child of `parent`.
    @discardableResult
    open func createRow(_ parent: Row?, element: Element) -> Row {
        let parent: Row = parent ?? root
        let started = isUserTransactionStarted()
        if !started { startUserTransaction() }
        defer { if !started { commitUserTransaction() } }
        let row = rowHashTable[element.id] ?? createNativeRow(element)!
        row.setParent(parent)
        for listener in rowChildListeners() {
            listener.addedByThisRowSet(row)
        }
        return row
    }

    /// Java `deleteRow(Row)`: re-links the next sibling, then deletes the element.
    open func deleteRow(_ row: Row) {
        let start = isUserTransactionStarted()
        if !start { startUserTransaction() }
        if let parent = row.parent {
            let index = parent.index(of: row) + 1
            if index < parent.childCount {
                let row2 = parent.childAt(index)
                if let persistent = row.hierarchicalPersistent {
                    let p = row2.hierarchicalPersistent ?? HierarchicalPersistent()
                    p.previousElementId = persistent.previousElementId
                    row2.setAttribute(hAttribute, p)
                }
            }
        }
        engine.deleteElement(id: row.elementId)
        if !start { commitUserTransaction() }
    }

    /// Java `sortByName()`.
    open func sortByName() {
        root.sortByName()
    }

    /// Java `setRowQualifier(Row, Qualifier)`: moves an element to another qualifier, appending
    /// it at the end of that qualifier's top level.
    open func setRowQualifier(_ row: Row, _ qualifier: Qualifier) {
        let rs = RowSet(engine: engine, qualifier: qualifier, attributes: [])
        let rows = rs.allRows()
        engine.setElementQualifier(elementId: row.elementId, qualifierId: qualifier.id)
        let hp = HierarchicalPersistent()
        hp.parentElementId = -1
        hp.previousElementId = -1
        if let last = rows.last {
            hp.previousElementId = last.elementId
        }
        rs.close()
        guard let element = row.element else { return }
        element.qualifierId = qualifier.id
        engine.setAttributeValue(element: element, attribute: hAttribute, value: hp)
    }

    // MARK: Engine events

    /// Java `attributeChanged(AttributeEvent)`: moves rows on hierarchy changes and refreshes the
    /// cached values.
    open func attributeChanged(_ event: AttributeEvent) {
        RowSet.staticLock.lock()
        let blocked = RowSet.currentThread === Thread.current
        RowSet.staticLock.unlock()
        if blocked { return }
        guard let eventAttribute = event.attribute, let e = event.element else { return }

        if eventAttribute == hAttribute {
            let old = event.oldValue as? HierarchicalPersistent
            let p = event.newValue as? HierarchicalPersistent
            guard let row = findRow(e.id) else {
                javaWarning("Warning! Unregister with current rowset row where changed. Element id: \(e.id), Name: \(e.name)")
                return
            }
            if old != nil, let parent = row.parent {
                if let index = parent.removeChild(row) {
                    removedFromChildren(parent, row, index)
                } else {
                    removedFromChildren(parent, row, -1)
                }
            }
            guard let np = p else { return }
            let parent: Row = findRow(np.parentElementId) ?? root
            parent.removeChild(row)
            row.setNativeParent(parent)
            var index = 0
            for (i, row2) in parent.children.enumerated() where row2.elementId == np.previousElementId {
                index = i + 1
                break
            }
            if !filter(row.element) {
                parent.children.insert(row, at: index)
                added(parent, row, index)
            }
        }

        for (i, a) in attributesWithH.enumerated() where a == eventAttribute {
            guard let row = findRow(e.id) else { return }
            row.updateObject(i, event.newValue)
            attributeChanged(row, eventAttribute, newValue: event.newValue, oldValue: event.oldValue,
                             journaled: event.isJournaled)
        }

        if eventAttribute.id == qualifier.attributeForName {
            findRow(e.id)?.updateElement()
        }
    }

    /// Java protected hook `attributeChanged(Row, Attribute, Object newValue, Object oldValue, boolean)`.
    open func attributeChanged(_ row: Row, _ attribute: Attribute, newValue: Any?, oldValue: Any?, journaled: Bool) {}

    /// Java protected `added(Row parent, Row row, int index)`: notifies `RowChildListener`s.
    open func added(_ parent: Row, _ row: Row, _ index: Int) {
        for listener in rowChildListeners() {
            listener.added(parent: parent, row: row, index: index)
        }
    }

    /// Java protected hook `removedFromChildren(Row parent, Row row, int index)`.
    open func removedFromChildren(_ parent: Row, _ row: Row, _ index: Int) {}

    /// Java protected `elementCreated(ElementEvent)`: registers the row (not yet in the tree; its
    /// hierarchy value places it) and forwards the event to the RowSet's element listeners.
    open func elementCreated(_ event: ElementEvent) {
        if let element = event.newElement {
            createNativeRow(element)
        }
        for l in elementListeners() {
            l.elementCreated(event)
        }
    }

    /// Java private `createNativeRow(Element)`: nil if the row already exists.
    @discardableResult
    private func createNativeRow(_ element: Element) -> Row? {
        var objects = [Any?](repeating: nil, count: attributesWithH.count)
        for i in 0..<objects.count {
            objects[i] = engine.attributeValue(element: element, attribute: attributesWithH[i])
        }
        if rowHashTable[element.id] == nil {
            let row = makeRow(element, attributesWithH, objects)
            rowHashTable.put(element.id, row)
            return row
        }
        return nil
    }

    /// Java protected `elementDeleted(ElementEvent)`.
    open func elementDeleted(_ event: ElementEvent) {
        RowSet.staticLock.lock()
        RowSet.currentThread = Thread.current
        RowSet.staticLock.unlock()
        defer {
            RowSet.staticLock.lock()
            RowSet.currentThread = nil
            RowSet.staticLock.unlock()
        }
        guard let old = event.oldElement else { return }
        if let row = findRow(old.id) {
            rowHashTable.remove(row.elementId)
            // Java threw (and the listener swallowed) a NullPointerException for parentless rows.
            guard let parent = row.parent else { return }
            removedFromChildren(parent, row, parent.index(of: row))
            parent.removeChild(row)
        } else {
            javaWarning("Warning! Uregister with current rowset row where deleted. Element id: \(old.id), Name: \(old.name)")
        }
    }

    // MARK: RowSet listeners (Java EventListenerList: last added is notified first)

    /// Java `addElementListener(ElementListener)`.
    open func addElementListener(_ listener: ElementListener) {
        listenerList.add(ElementListener.self, listener)
    }

    /// Java `removeElementListener(ElementListener)`.
    open func removeElementListener(_ listener: ElementListener) {
        listenerList.remove(ElementListener.self, listener)
    }

    /// Java `getElementListeners()`.
    open func elementListeners() -> [ElementListener] {
        listenerList.listeners(of: ElementListener.self)
    }

    /// Java `addRowChildListener(RowChildListener)`.
    open func addRowChildListener(_ listener: RowChildListener) {
        listenerList.add(RowChildListener.self, listener)
    }

    /// Java `removeRowChildListener(RowChildListener)`.
    open func removeRowChildListener(_ listener: RowChildListener) {
        listenerList.remove(RowChildListener.self, listener)
    }

    /// Java `getRowChildListeners()`.
    open func rowChildListeners() -> [RowChildListener] {
        listenerList.listeners(of: RowChildListener.self)
    }
}
