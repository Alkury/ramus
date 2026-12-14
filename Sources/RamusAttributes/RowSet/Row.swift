// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.common.Row.
//
// Java `Row implements javax.swing.tree.TreeNode`; the Swing interface is replaced by plain
// tree accessors (`childAt`, `childCount`, `index(of:)`, `isLeaf`, `allowsChildren`).

import Foundation
import RamusCore

/// Java `Row`: one element of a `RowSet` with the cached values of the row set's attributes
/// and its position in the tree (`parent`, `children`).
///
/// `objects[0]` is always the element's `HierarchicalPersistent`; `objects[i + 1]` belongs to
/// `rowSet.attributes[i]` (non-light attributes are not cached: they read through to the engine).
///
/// Equality (Java override): rows with the same `element` are equal; rows without an element
/// (the root) are compared by identity. Subclass freely (IDEF0 does): members are `open`/`public`
/// where Java had `protected`.
open class Row: Hashable, CustomStringConvertible {
    /// Java protected `element` (nil for the root row).
    public var element: Element?
    /// Java protected `engine`.
    public var engine: Engine!
    /// Java private `attributes` (`RowSet.attributesWithH`).
    public private(set) var rowAttributes: [Attribute] = []
    /// Java private `objects` (exposed by `getObjects()`).
    public var objects: [Any?] = []
    /// Java protected `rowSet`.
    public var rowSet: RowSet!
    /// Java protected `children` (live list; Java's `getChildren()` returned it for mutation).
    public var children: [Row] = []
    /// Java protected `parent`.
    public var parent: Row?

    /// Java `Row(Element, RowSet, Attribute[], Object[])`.
    public init(element: Element?, rowSet: RowSet, attributes: [Attribute], objects: [Any?]) {
        self.element = element
        self.engine = rowSet.engine
        self.rowAttributes = attributes
        self.rowSet = rowSet
        self.objects = objects
    }

    /// Java `Row()`.
    public init() {}

    // MARK: Name

    /// Java `toString()`.
    open var description: String { name }

    /// Java `getName()`: value of the qualifier's name attribute, else the element name.
    open var name: String {
        guard let element = element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id {
            if let name = attribute(attr) { return String(describing: name) }
        }
        return element.name
    }

    /// Java `getNameObject()`.
    open var nameObject: Any? {
        guard let element = element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id {
            return attribute(attr)
        }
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
            setAttribute(attr, name)
            return
        }
        if let attribute = engine.attribute(withId: id) {
            engine.setAttributeValue(element: element, attribute: attribute, value: name)
        }
    }

    /// Java `setName(String)`: only for a Core.Text name attribute.
    open func setName(_ value: String?) {
        guard let attribute = engine.attribute(withId: rowSet.qualifier.attributeForName) else { return }
        if attribute.attributeType.typeName == "Text" && attribute.attributeType.pluginName == "Core" {
            engine.setAttributeValue(element: element, attribute: attribute, value: value)
        }
    }

    // MARK: Values

    /// Java `getAttributeIndex(Attribute)`.
    open func attributeIndex(_ attribute: Attribute) -> Int {
        rowSet.attributeIndex(attribute)
    }

    /// Java `getAttribute(Attribute)`: cached value for light attributes of the row set, otherwise
    /// read from the engine.
    open func attribute(_ attribute: Attribute) -> Any? {
        if !attribute.attributeType.isLight {
            return engine.attributeValue(element: element, attribute: attribute)
        }
        let i = attributeIndex(attribute)
        if i < 0 {
            return engine.attributeValue(element: element, attribute: attribute)
        }
        return objects[i]
    }

    /// Java `setAttribute(Attribute, Object)`: updates the cache and writes to the engine.
    open func setAttribute(_ attribute: Attribute, _ object: Any?) {
        let index = attributeIndex(attribute)
        if index >= 0 {
            objects[index] = object
        }
        engine.setAttributeValue(element: element, attribute: attribute, value: object)
    }

    /// Java `getAttribute(int)`: value of `rowSet.attributes[index]`.
    open func attribute(at index: Int) -> Any? {
        attribute(rowAttributes[index + 1])
    }

    /// Java `setAttribute(int, Object)`.
    open func setAttribute(at index: Int, _ object: Any?) {
        setAttribute(rowAttributes[index + 1], object)
    }

    /// Java `updateObject(int, Object)`: cache only.
    open func updateObject(_ i: Int, _ newValue: Any?) {
        objects[i] = newValue
    }

    /// Java `getElementId()`; -1 without element.
    open var elementId: Int { element?.id ?? -1 }

    /// Java `updateElement()`: re-reads the element (its name may have changed).
    open func updateElement() {
        guard let id = element?.id else { return }
        if let element2 = engine.element(withId: id) {
            element = element2
        }
    }

    // MARK: Hierarchy

    /// Java `getHierarchicalPersistent()`.
    open var hierarchicalPersistent: HierarchicalPersistent? {
        objects.first.flatMap { $0 as? HierarchicalPersistent }
    }

    /// Java `setNativeHierarchicalPersistent(HierarchicalPersistent)`: cache only.
    open func setNativeHierarchicalPersistent(_ hp: HierarchicalPersistent?) {
        objects[0] = hp
    }

    /// Java `setHierarchicalPersistent(HierarchicalPersistent)`: writes the hierarchy attribute
    /// (the row set moves the row when the engine reports the change).
    open func setHierarchicalPersistent(_ hp: HierarchicalPersistent?) {
        setAttribute(rowSet.hAttribute, hp)
    }

    /// Java `setNativeParent(Row)`.
    open func setNativeParent(_ parent: Row?) {
        self.parent = parent
    }

    /// Java `setParent(Row)`: appends this row as the last child of `parent`.
    open func setParent(_ parent: Row) {
        let hp = hierarchicalPersistent ?? HierarchicalPersistent()
        hp.parentElementId = parent.elementId
        hp.previousElementId = -1
        if parent.childCount > 0 {
            hp.previousElementId = parent.childAt(parent.childCount - 1).elementId
        }
        parent.children.append(self)
        setHierarchicalPersistent(hp)
    }

    /// Java `canAddChild()`.
    open func canAddChild() -> Bool { true }

    /// Java `sortByName()`: re-chains the children (recursively) by `StringCollator` order of names.
    open func sortByName() {
        let rows = children.javaStableSorted { StringCollator.compare($0.name, $1.name) < 0 }
        var prev: Row?
        for row in rows {
            let current = row.hierarchicalPersistent ?? HierarchicalPersistent()
            let hp = HierarchicalPersistent(current)
            hp.previousElementId = prev?.elementId ?? -1
            if row.hierarchicalPersistent == nil || row.hierarchicalPersistent! != hp {
                row.setHierarchicalPersistent(hp)
            }
            prev = row
        }
        for row in rows where row.childCount > 0 {
            row.sortByName()
        }
    }

    // MARK: Tree node (javax.swing.tree.TreeNode)

    /// Java `getChildAt(int)`.
    open func childAt(_ childIndex: Int) -> Row { children[childIndex] }
    /// Java `getChildCount()`.
    open var childCount: Int { children.count }
    /// Java `getIndex(TreeNode)`: index of an equal row, -1 if absent.
    open func index(of node: Row) -> Int { children.firstIndex(where: { $0 == node }) ?? -1 }
    /// Java `isLeaf()`.
    open var isLeaf: Bool { childCount == 0 }
    /// Java `getAllowsChildren()`.
    open var allowsChildren: Bool { true }

    /// Java `getId()`: 1-based position among the siblings (0 for the root).
    open var id: Int {
        guard let parent = parent else { return 0 }
        return parent.index(of: self) + 1
    }

    /// Java `getCode()` (overridden by IDEF0 rows).
    open var code: String { nativeCode }

    /// Java `getNativeCode()`: "1.2.3" from the root.
    open var nativeCode: String {
        guard let parent = parent else { return "" }
        let prefix = parent.code
        if prefix.isEmpty { return String(id) }
        return prefix + "." + String(id)
    }

    /// Removes the first child equal to `row` (Java `List.remove(Object)`); returns its index.
    @discardableResult
    func removeChild(_ row: Row) -> Int? {
        guard let i = children.firstIndex(where: { $0 == row }) else { return nil }
        children.remove(at: i)
        return i
    }

    // MARK: Transactions

    /// Java `startUserTransaction()`.
    open func startUserTransaction() { rowSet.startUserTransaction() }
    /// Java `endUserTransaction()`.
    open func endUserTransaction() { rowSet.commitUserTransaction() }

    // MARK: Equality

    /// Java `equals(Object)`; override in subclasses (as `RootRow` does).
    open func isEqual(to other: Row) -> Bool {
        if other === self { return true }
        guard let element = element else { return false }
        guard let otherElement = other.element else { return false }
        return element == otherElement
    }

    /// Java `hashCode()` (element hash; identity for rows without element).
    open func hash(into hasher: inout Hasher) {
        if let element = element { hasher.combine(element) } else { hasher.combine(ObjectIdentifier(self)) }
    }

    public static func == (lhs: Row, rhs: Row) -> Bool { lhs.isEqual(to: rhs) }
}
