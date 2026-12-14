// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.common.{ElementCreationCallback,
// ElementLoadFilter,RowChildListener,RowChildAdapter} and javax.swing.event.EventListenerList.

import Foundation
import RamusCore

/// Java `ElementCreationCallback`: called by `RowSet.createRow(_:callback:)` right after the
/// engine created the element (before the row is placed in the tree).
public typealias ElementCreationCallback = (Element) -> Void

/// Java `ElementLoadFilter` (a `ServiceLoader` service): returns false to hide an element from
/// every `RowSet`. Register implementations with
/// `ServiceRegistry.register(filter, as: ElementLoadFilter.self)` before the first RowSet is
/// created (IDEF0 hides its internal elements this way).
public protocol ElementLoadFilter: AnyObject {
    func load(_ element: Element?, rowSet: RowSet) -> Bool
}

/// Java `RowChildListener`.
public protocol RowChildListener: AnyObject {
    /// A row was (re)inserted under `parent` at `index` because of a hierarchy change.
    func added(parent: Row, row: Row, index: Int)
    /// `RowSet.createRow` created `row`.
    func addedByThisRowSet(_ row: Row)
}

public extension RowChildListener {
    func added(parent: Row, row: Row, index: Int) {}
    func addedByThisRowSet(_ row: Row) {}
}

/// Java `RowChildAdapter`, closure based.
open class RowChildAdapter: RowChildListener {
    public var onAdded: ((Row, Row, Int) -> Void)?
    public var onAddedByThisRowSet: ((Row) -> Void)?

    public init(added: ((Row, Row, Int) -> Void)? = nil, addedByThisRowSet: ((Row) -> Void)? = nil) {
        onAdded = added
        onAddedByThisRowSet = addedByThisRowSet
    }

    open func added(parent: Row, row: Row, index: Int) { onAdded?(parent, row, index) }
    open func addedByThisRowSet(_ row: Row) { onAddedByThisRowSet?(row) }
}

/// Model of `javax.swing.event.EventListenerList`: duplicates allowed, `remove` drops the most
/// recently added identical listener, `listeners(of:)` returns **last added first**.
struct EventListenerList {
    private var list: [(type: ObjectIdentifier, listener: AnyObject)] = []

    mutating func add<T>(_ type: T.Type, _ listener: AnyObject) {
        list.append((ObjectIdentifier(type), listener))
    }

    mutating func remove<T>(_ type: T.Type, _ listener: AnyObject) {
        let t = ObjectIdentifier(type)
        if let i = list.lastIndex(where: { $0.type == t && $0.listener === listener }) {
            list.remove(at: i)
        }
    }

    func listeners<T>(of type: T.Type) -> [T] {
        let t = ObjectIdentifier(type)
        return list.reversed().filter { $0.type == t }.compactMap { $0.listener as? T }
    }
}
