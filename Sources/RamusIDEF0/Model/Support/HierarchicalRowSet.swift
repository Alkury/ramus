// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.common.{Row,RowSet,HierarchicalRowChildListener,
// ElementCreationCallback} (module data-framework-common).
//
// GAP ISOLATION: Java's pb data layer subclasses `com.ramussoft.database.common.Row` and uses
// `RowSet` directly. Their Swift port belongs to `RamusAttributes`, which does not exist yet, so this
// file is a faithful local port under different names (`HierarchicalRowSet`, `HierarchicalRow`) to
// avoid clashing with the future `RamusAttributes.RowSet/Row`. Only the behaviour the IDEF0 model
// needs is included (ElementLoadFilter service hooks are reduced to the overridable `filter(_:)`).

import Foundation
import RamusAttributes
import RamusCore

/// Java `HierarchicalRowChildListener`.
public protocol HierarchicalRowChildListener: AnyObject {
    func added(parent: HierarchicalRow, row: HierarchicalRow, index: Int)
    func addedByThisRowSet(_ row: HierarchicalRow)
}

public extension HierarchicalRowChildListener {
    func added(parent: HierarchicalRow, row: HierarchicalRow, index: Int) {}
    func addedByThisRowSet(_ row: HierarchicalRow) {}
}

/// Java `com.ramussoft.database.common.Row`: an element of a qualifier placed in its
/// Core.Hierarchical tree, with cached values of the row set's attributes.
/// `objects[0]` is always the hierarchical value.
open class HierarchicalRow: CustomStringConvertible {
    public internal(set) var element: Element?
    public let engine: Engine
    /// Java `getRowAttributes()`: hierarchical attribute first, then the row set's attributes.
    public let rowAttributes: [Attribute]
    public internal(set) var objects: [Any?]
    /// Strong like Java; `HierarchicalRowSet.close()` breaks the row <-> row set cycle.
    public let rowSet: HierarchicalRowSet
    /// Java `children` (ordered).
    public var children: [HierarchicalRow] = []
    /// Java `parent` (strong in Java; weak here to avoid cycles — the row set owns all rows).
    public internal(set) weak var nativeParent: HierarchicalRow?

    public required init(element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute], objects: [Any?]) {
        self.element = element
        self.engine = rowSet.engine
        self.rowAttributes = attributes
        self.objects = objects
        self.rowSet = rowSet
    }

    open var description: String { name }

    /// Java `getName()`.
    open var name: String {
        guard let element = element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id {
            if let n = attributeValue(attr) { return "\(n)" }
        }
        return element.name
    }

    /// Java `setName(String)`: only for Core.Text name attributes.
    open func setName(_ value: String) {
        guard let element = element,
              let attribute = engine.attribute(withId: rowSet.qualifier.attributeForName),
              attribute.attributeType.typeName == "Text", attribute.attributeType.pluginName == "Core" else { return }
        engine.setAttributeValue(element: element, attribute: attribute, value: value)
    }

    /// Java `getNameObject()`.
    open func nameObject() -> Any? {
        guard let element = element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id { return attributeValue(attr) }
        if let attribute = engine.attribute(withId: id) {
            return engine.attributeValue(element: element, attribute: attribute)
        }
        return element.name
    }

    /// Java `setNameObject(Object)`.
    open func setNameObject(_ name: Any?) {
        guard let element = element else { return }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id {
            setAttributeValue(attr, name)
            return
        }
        if let attribute = engine.attribute(withId: id) {
            engine.setAttributeValue(element: element, attribute: attribute, value: name)
        }
    }

    /// Java `getAttribute(Attribute)`: cached value for light attributes of the row set.
    open func attributeValue(_ attribute: Attribute) -> Any? {
        if !attribute.attributeType.isLight {
            return engine.attributeValue(element: element, attribute: attribute)
        }
        let i = rowSet.attributeIndex(attribute)
        if i < 0 { return engine.attributeValue(element: element, attribute: attribute) }
        return objects[i]
    }

    /// Java `setAttribute(Attribute, Object)`.
    open func setAttributeValue(_ attribute: Attribute, _ value: Any?) {
        let index = rowSet.attributeIndex(attribute)
        if index >= 0 { objects[index] = value }
        engine.setAttributeValue(element: element, attribute: attribute, value: value)
    }

    /// Java `getElementId()` (-1 for the root row).
    public var elementId: Int { element?.id ?? -1 }

    public var childCount: Int { children.count }
    public func childAt(_ i: Int) -> HierarchicalRow { children[i] }
    /// Java `getIndex(TreeNode)` (identity).
    public func index(of row: HierarchicalRow) -> Int { children.firstIndex { $0 === row } ?? -1 }
    public var isLeaf: Bool { children.isEmpty }

    /// Java `getParent()` (open: NDataPlugin's streams override it).
    open var parent: HierarchicalRow? { nativeParent }

    /// Java `setNativeParent(Row)`.
    public func setNativeParent(_ parent: HierarchicalRow?) { nativeParent = parent }

    /// Java `getId()`: 1-based position among siblings (0 for the root).
    open var id: Int {
        guard let parent = parent else { return 0 }
        return parent.index(of: self) + 1
    }

    /// Java `getCode()`.
    open var code: String { nativeCode }

    /// Java `getNativeCode()`: "1.2.3"-style hierarchical number.
    public var nativeCode: String {
        guard let parent = parent else { return "" }
        let prefix = parent.code
        if prefix.isEmpty { return String(id) }
        return prefix + "." + String(id)
    }

    /// Java `getHierarchicalPersistent()` as a value view.
    public var hierarchicalLink: HierarchicalLink? { HierarchicalLink(objects.first ?? nil) }

    /// Java `setNativeHierarchicalPersistent`.
    public func setNativeHierarchicalValue(_ value: Any?) {
        if !objects.isEmpty { objects[0] = value }
    }

    /// Java `setHierarchicalPersistent(HierarchicalPersistent)`.
    public func setHierarchicalLink(_ link: HierarchicalLink) {
        guard let h = rowSet.hAttribute else { return }
        setAttributeValue(h, link.makeValue(engine: engine))
    }

    /// Java `updateObject(int, Object)`.
    open func updateObject(_ i: Int, _ newValue: Any?) { objects[i] = newValue }

    /// Java `updateElement()`.
    public func updateElement() {
        if let e = element, let e2 = engine.element(withId: e.id) { element = e2 }
    }

    /// Java `setParent(Row)`: appends this row as the last child of `parent` (persisted).
    open func setParent(_ parent: HierarchicalRow) {
        var hp = hierarchicalLink ?? HierarchicalLink()
        hp.parentElementId = parent.elementId
        hp.previousElementId = -1
        if parent.childCount > 0 {
            hp.previousElementId = parent.childAt(parent.childCount - 1).elementId
        }
        parent.children.append(self)
        setHierarchicalLink(hp)
    }

    /// Java `sortByName()` (recursive, persisted).
    public func sortByName() {
        let rows = children.sorted { StringCollator.compare($0.name, $1.name) < 0 }
        var prev: HierarchicalRow?
        for row in rows {
            var hp = row.hierarchicalLink ?? HierarchicalLink()
            hp.previousElementId = prev?.elementId ?? -1
            if row.hierarchicalLink != hp { row.setHierarchicalLink(hp) }
            prev = row
        }
        for row in rows where row.childCount > 0 { row.sortByName() }
    }

    /// Java `canAddChild()`.
    open func canAddChild() -> Bool { true }

    /// Java `startUserTransaction()` / `endUserTransaction()`.
    public func startUserTransaction() { rowSet.startUserTransaction() }
    public func endUserTransaction() { rowSet.commitUserTransaction() }
}

/// Java `RowSet.RootRow`: the invisible root (qualifier) row.
open class HierarchicalRootRow: HierarchicalRow {
    open override var name: String { rowSet.qualifier.name }
}

/// Java `com.ramussoft.database.common.RowSet`: all elements of a qualifier as a tree built from the
/// Core.Hierarchical attribute, kept in sync with engine events.
open class HierarchicalRowSet {
    /// Java `RowCreater`: element == nil -> the root row.
    public typealias RowCreator = (_ element: Element?, _ rowSet: HierarchicalRowSet,
                                   _ attributes: [Attribute], _ objects: [Any?]) -> HierarchicalRow

    public let engine: Engine
    public private(set) var attributes: [Attribute]
    public private(set) var qualifier: Qualifier
    public private(set) var rowHash: [Int: HierarchicalRow] = [:]
    public private(set) var root: HierarchicalRow!
    public private(set) var hAttribute: Attribute?
    public private(set) var attributesWithH: [Attribute] = []
    private var attributeIndexes: [Int: Int] = [:]
    public let readOnly: Bool
    private var rowCreator: RowCreator?
    private var childListeners: [HierarchicalRowChildListener] = []
    private var elementListeners: [ElementListener] = []
    private var listenerBox: RowSetListener?

    /// Java static `currentThread` guard: attribute events are ignored while an element deletion
    /// is processed (Java used a process-wide lock; the engine stack is single-threaded here).
    nonisolated(unsafe) private static var deleting = false

    /// Java `RowSet(Engine, Qualifier, Attribute[], RowCreater, boolean readOnly)`.
    public init(engine: Engine, qualifier: Qualifier, attributes: [Attribute],
                creator: RowCreator? = nil, readOnly: Bool = false) {
        self.engine = engine
        self.qualifier = qualifier
        self.attributes = attributes
        self.readOnly = readOnly
        self.rowCreator = creator
        initialize()
    }

    /// Hook for subclasses run at the end of loading (Java `postInit()`).
    open func postInit() {}

    /// Java `filter(Element)`: true hides the element (no ElementLoadFilter services in this port).
    open func filter(_ element: Element?) -> Bool { false }

    func createRowObject(_ element: Element?, _ attributes: [Attribute], _ objects: [Any?]) -> HierarchicalRow {
        if let c = rowCreator { return c(element, self, attributes, objects) }
        if element == nil { return HierarchicalRootRow(element: nil, rowSet: self, attributes: attributes, objects: objects) }
        return HierarchicalRow(element: element, rowSet: self, attributes: attributes, objects: objects)
    }

    private func initialize() {
        rowHash.removeAll()
        attributeIndexes.removeAll()
        hAttribute = CoreAttributesBridge.hierarchicalAttribute(engine)
        var withH: [Attribute] = []
        if let h = hAttribute { withH.append(h) }
        withH.append(contentsOf: attributes)
        attributesWithH = withH
        for (i, a) in withH.enumerated() { attributeIndexes[a.id] = i }
        root = createRowObject(nil, withH, Array(repeating: nil, count: withH.count))

        let light = withH.enumerated().filter { $0.element.attributeType.isLight }
        let lightAttributes = light.map { $0.element }
        let values = engine.elements(qualifier: qualifier, attributes: lightAttributes)
        var defaultRoot: HierarchicalRow?
        for element in values.keys.sorted(by: { $0.id < $1.id }) {
            let vals = values[element] ?? []
            var objects: [Any?] = Array(repeating: nil, count: withH.count)
            for (k, entry) in light.enumerated() where k < vals.count { objects[entry.offset] = vals[k] }
            let row = createRowObject(element, withH, objects)
            rowHash[element.id] = row
            if let p = HierarchicalLink(objects.first ?? nil), p.parentElementId == -1, p.previousElementId == -1 {
                defaultRoot = row
            }
        }
        for id in rowHash.keys.sorted() {
            let row = rowHash[id]!
            var p = row.hierarchicalLink
            if p == nil {
                let link = HierarchicalLink(parentElementId: -1, previousElementId: defaultRoot?.elementId ?? -1)
                let started = isUserTransactionStarted()
                if !started { startUserTransaction() }
                if let h = hAttribute { row.setAttributeValue(h, link.makeValue(engine: engine)) }
                if !started { commitUserTransaction() }
                row.setNativeHierarchicalValue(link.makeValue(engine: engine))
                if defaultRoot == nil { defaultRoot = row }
                p = link
            }
            var parent = findRow(p!.parentElementId) ?? root!
            if parent.elementId == row.elementId { parent = root! }
            parent.children.append(row)
            row.setNativeParent(parent)
        }
        resort(&root!.children)
        for id in rowHash.keys.sorted() { resort(&rowHash[id]!.children) }
        filterRows(root!)
        if !readOnly {
            let box = RowSetListener(self)
            listenerBox = box
            engine.addElementAttributeListener(box, qualifier: qualifier)
            engine.addElementListener(box, qualifier: qualifier)
            engine.addQualifierListener(box)
        }
        postInit()
    }

    private func filterRows(_ row: HierarchicalRow) {
        row.children.removeAll { filter($0.element) }
        for c in row.children { filterRows(c) }
    }

    /// Java `resort(List)`: orders siblings along their `previousElementId` chain.
    private func resort(_ list: inout [HierarchicalRow]) {
        if list.isEmpty { return }
        replace(&list, 0, -1)
        var i = 1
        while i < list.count {
            replace(&list, i, list[i - 1].elementId)
            i += 1
        }
    }

    private func replace(_ list: inout [HierarchicalRow], _ pos: Int, _ prev: Int) {
        var i = pos
        while i < list.count {
            if (list[i].hierarchicalLink?.previousElementId ?? -1) == prev {
                let row = list.remove(at: i)
                list.insert(row, at: pos)
            }
            i += 1
        }
    }

    public func isUserTransactionStarted() -> Bool {
        (engine as? Journaled)?.isUserTransactionStarted() ?? false
    }

    public func startUserTransaction() { (engine as? Journaled)?.startUserTransaction() }
    public func commitUserTransaction() { (engine as? Journaled)?.commitUserTransaction() }

    /// Java `close()`.
    open func close() {
        if !readOnly, let box = listenerBox {
            engine.removeElementAttributeListener(box, qualifier: qualifier)
            engine.removeElementListener(box, qualifier: qualifier)
            engine.removeQualifierListener(box)
        }
        listenerBox = nil
        rowHash.removeAll()
        root?.children.removeAll()
        root = nil
    }

    /// Java `refresh()`.
    open func refresh() {
        close()
        initialize()
    }

    /// Java `findRow(long)`.
    public func findRow(_ elementId: Int) -> HierarchicalRow? { rowHash[elementId] }

    /// Java `findRow(String)`.
    public func findRow(named name: String) -> HierarchicalRow? { allRows().first { $0.name == name } }

    /// Java `getAttributeIndex(Attribute)`.
    public func attributeIndex(_ attribute: Attribute) -> Int { attributeIndexes[attribute.id] ?? -1 }

    /// Java `createRow(Row parent, ElementCreationCallback)`.
    @discardableResult
    open func createRow(parent: HierarchicalRow?, created: ((Element) -> Void)? = nil) -> HierarchicalRow {
        let parent = parent ?? root!
        let started = isUserTransactionStarted()
        if !started { startUserTransaction() }
        defer { if !started { commitUserTransaction() } }
        let element = engine.createElement(qualifierId: qualifier.id)
        created?(element)
        let row = rowHash[element.id] ?? createNativeRow(element)!
        row.setParent(parent)
        for l in childListeners { l.addedByThisRowSet(row) }
        return row
    }

    /// Java `createRow(Row parent, Element element)`.
    @discardableResult
    open func createRow(parent: HierarchicalRow?, element: Element) -> HierarchicalRow {
        let parent = parent ?? root!
        let started = isUserTransactionStarted()
        if !started { startUserTransaction() }
        defer { if !started { commitUserTransaction() } }
        let row = rowHash[element.id] ?? createNativeRow(element)!
        row.setParent(parent)
        for l in childListeners { l.addedByThisRowSet(row) }
        return row
    }

    @discardableResult
    private func createNativeRow(_ element: Element) -> HierarchicalRow? {
        if rowHash[element.id] != nil { return nil }
        let objects: [Any?] = attributesWithH.map { engine.attributeValue(element: element, attribute: $0) }
        let row = createRowObject(element, attributesWithH, objects)
        rowHash[element.id] = row
        return row
    }

    // MARK: engine events

    /// Java `attributeChanged(AttributeEvent)`.
    open func attributeChanged(_ event: AttributeEvent) {
        if HierarchicalRowSet.deleting { return }
        guard let attribute = event.attribute, let e = event.element else { return }
        if let h = hAttribute, attribute == h {
            let old = HierarchicalLink(event.oldValue)
            let p = HierarchicalLink(event.newValue)
            guard let row = findRow(e.id) else { return }
            if old != nil, let parent = row.parent {
                let index = parent.index(of: row)
                parent.children.removeAll { $0 === row }
                removedFromChildren(parent: parent, row: row, index: index)
            }
            if let p = p {
                let parent = findRow(p.parentElementId) ?? root!
                parent.children.removeAll { $0 === row }
                row.setNativeParent(parent)
                var index = 0
                for (i, row2) in parent.children.enumerated() where row2.elementId == p.previousElementId {
                    index = i + 1
                    break
                }
                if !filter(row.element) {
                    parent.children.insert(row, at: index)
                    added(parent: parent, row: row, index: index)
                }
            } else {
                return
            }
        }
        for (i, a) in attributesWithH.enumerated() where a == attribute {
            guard let row = findRow(e.id) else { return }
            row.updateObject(i, event.newValue)
            attributeChanged(row: row, attribute: attribute, newValue: event.newValue, oldValue: event.oldValue,
                             journaled: event.isJournaled)
        }
        if attribute.id == qualifier.attributeForName {
            findRow(e.id)?.updateElement()
        }
    }

    /// Java `attributeChanged(Row, Attribute, Object, Object, boolean)` hook.
    open func attributeChanged(row: HierarchicalRow, attribute: Attribute, newValue: Any?, oldValue: Any?, journaled: Bool) {}

    /// Java `added(Row, Row, int)`.
    open func added(parent: HierarchicalRow, row: HierarchicalRow, index: Int) {
        for l in childListeners { l.added(parent: parent, row: row, index: index) }
    }

    /// Java `removedFromChildren(Row, Row, int)` hook.
    open func removedFromChildren(parent: HierarchicalRow?, row: HierarchicalRow, index: Int) {}

    /// Java `elementCreated(ElementEvent)`.
    open func elementCreated(_ event: ElementEvent) {
        if let e = event.newElement { createNativeRow(e) }
        for l in elementListeners { l.elementCreated(event) }
    }

    /// Java `elementDeleted(ElementEvent)`.
    open func elementDeleted(_ event: ElementEvent) {
        HierarchicalRowSet.deleting = true
        defer { HierarchicalRowSet.deleting = false }
        guard let old = event.oldElement, let row = findRow(old.id) else { return }
        rowHash.removeValue(forKey: row.elementId)
        let parent = row.parent
        removedFromChildren(parent: parent, row: row, index: parent?.index(of: row) ?? -1)
        parent?.children.removeAll { $0 === row }
    }

    func qualifierUpdated(_ event: QualifierEvent) {
        guard let nq = event.newQualifier, nq.id == qualifier.id,
              let q2 = engine.qualifier(withId: qualifier.id) else { return }
        if q2.attributeForName != qualifier.attributeForName {
            for row in allRows() { row.updateElement() }
        }
        qualifier = q2
    }

    /// Java `deleteRow(Row)`: relinks the next sibling, then deletes the element.
    open func deleteRow(_ row: HierarchicalRow) {
        let started = isUserTransactionStarted()
        if !started { startUserTransaction() }
        if let parent = row.parent {
            let index = parent.index(of: row) + 1
            if index < parent.childCount {
                let row2 = parent.childAt(index)
                if let persistent = row.hierarchicalLink {
                    var p = row2.hierarchicalLink ?? HierarchicalLink()
                    p.previousElementId = persistent.previousElementId
                    if let h = hAttribute { row2.setAttributeValue(h, p.makeValue(engine: engine)) }
                }
            }
        }
        engine.deleteElement(id: row.elementId)
        if !started { commitUserTransaction() }
    }

    /// Java `getAllRows()`: depth-first, siblings in order.
    public func allRows() -> [HierarchicalRow] {
        var res: [HierarchicalRow] = []
        func add(_ list: [HierarchicalRow]) {
            for r in list {
                res.append(r)
                add(r.children)
            }
        }
        if let root = root { add(root.children) }
        return res
    }

    /// Java `sortByName()`.
    public func sortByName() { root?.sortByName() }

    /// Java `setRowQualifier(Row, Qualifier)`: moves an element to another qualifier (as last root row).
    public func setRowQualifier(_ row: HierarchicalRow, _ qualifier: Qualifier) {
        let rs = HierarchicalRowSet(engine: engine, qualifier: qualifier, attributes: [])
        let rows = rs.allRows()
        engine.setElementQualifier(elementId: row.elementId, qualifierId: qualifier.id)
        let hp = HierarchicalLink(parentElementId: -1, previousElementId: rows.last?.elementId ?? -1)
        rs.close()
        row.element?.qualifierId = qualifier.id
        if let h = hAttribute { engine.setAttributeValue(element: row.element, attribute: h, value: hp.makeValue(engine: engine)) }
    }

    public func addElementListener(_ l: ElementListener) { elementListeners.append(l) }
    public func removeElementListener(_ l: ElementListener) { elementListeners.removeAll { $0 === l } }
    public func addHierarchicalRowChildListener(_ l: HierarchicalRowChildListener) { childListeners.append(l) }
    public func removeHierarchicalRowChildListener(_ l: HierarchicalRowChildListener) { childListeners.removeAll { $0 === l } }
}

/// Engine listener forwarding to a row set without retaining it.
private final class RowSetListener: ElementAttributeListener, ElementListener, QualifierListener {
    weak var rowSet: HierarchicalRowSet?
    init(_ rowSet: HierarchicalRowSet) { self.rowSet = rowSet }
    func attributeChanged(_ event: AttributeEvent) { rowSet?.attributeChanged(event) }
    func elementCreated(_ event: ElementEvent) { rowSet?.elementCreated(event) }
    func elementDeleted(_ event: ElementEvent) { rowSet?.elementDeleted(event) }
    func beforeElementDeleted(_ event: ElementEvent) {}
    func qualifierUpdated(_ event: QualifierEvent) { rowSet?.qualifierUpdated(event) }
    func qualifierCreated(_ event: QualifierEvent) {}
    func qualifierDeleted(_ event: QualifierEvent) {}
    func beforeQualifierUpdated(_ event: QualifierEvent) {}
}
