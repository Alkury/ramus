// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0.
//
// `RowSet` built its tree by iterating `java.util.Hashtable`s, so the order of siblings that
// have the *same* previous element (damaged or never-ordered hierarchies, rows without a
// HierarchicalPersistent) depended on Hashtable iteration order. This is a faithful model of
// the JDK 8 `Hashtable` bucket layout (capacity 11, load factor 0.75, `cap * 2 + 1` rehash,
// head insertion, enumeration from the last bucket down) so the Swift port produces the same
// sibling order as Ramus did.

import Foundation

/// An insertion-structured hash map whose iteration order equals `java.util.Hashtable`'s.
public struct JavaHashtable<Key: Hashable, Value> {
    private struct Entry {
        var hash: Int32
        var key: Key
        var value: Value
    }

    /// Buckets; each chain is stored head-first (index 0 == Java `table[i]`).
    private var table: [[Entry]]
    private var threshold: Int
    public private(set) var count: Int = 0
    private let hashFunction: (Key) -> Int32
    private var index: [Key: Value] = [:]

    /// - Parameter hash: the Java `hashCode()` of a key (e.g. `JavaHash.long`).
    public init(hash: @escaping (Key) -> Int32) {
        hashFunction = hash
        table = Array(repeating: [], count: 11)
        threshold = Int(Double(11) * 0.75)
    }

    private func bucket(_ hash: Int32, _ capacity: Int) -> Int {
        Int(hash & 0x7FFF_FFFF) % capacity
    }

    public var isEmpty: Bool { count == 0 }

    public subscript(key: Key) -> Value? {
        get { index[key] }
        set {
            if let v = newValue { put(key, v) } else { remove(key) }
        }
    }

    /// Java `put`: replaces the value of an existing key in place, otherwise inserts at the head
    /// of its bucket (rehashing first when `count >= threshold`).
    @discardableResult
    public mutating func put(_ key: Key, _ value: Value) -> Value? {
        let h = hashFunction(key)
        var i = bucket(h, table.count)
        if let j = table[i].firstIndex(where: { $0.hash == h && $0.key == key }) {
            let old = table[i][j].value
            table[i][j].value = value
            index[key] = value
            return old
        }
        if count >= threshold {
            rehash()
            i = bucket(h, table.count)
        }
        table[i].insert(Entry(hash: h, key: key, value: value), at: 0)
        count += 1
        index[key] = value
        return nil
    }

    @discardableResult
    public mutating func remove(_ key: Key) -> Value? {
        let h = hashFunction(key)
        let i = bucket(h, table.count)
        guard let j = table[i].firstIndex(where: { $0.hash == h && $0.key == key }) else { return nil }
        let e = table[i].remove(at: j)
        count -= 1
        index[key] = nil
        return e.value
    }

    public mutating func removeAll() {
        table = Array(repeating: [], count: table.count)
        count = 0
        index = [:]
    }

    private mutating func rehash() {
        let oldCapacity = table.count
        let newCapacity = oldCapacity * 2 + 1
        var newMap = Array(repeating: [Entry](), count: newCapacity)
        threshold = Int(Double(newCapacity) * 0.75)
        var i = oldCapacity
        while i > 0 {
            i -= 1
            for e in table[i] {
                newMap[bucket(e.hash, newCapacity)].insert(e, at: 0)
            }
        }
        table = newMap
    }

    /// Entries in Java enumeration order (last bucket first, each chain head first).
    public var entries: [(key: Key, value: Value)] {
        var res: [(key: Key, value: Value)] = []
        res.reserveCapacity(count)
        var i = table.count
        while i > 0 {
            i -= 1
            for e in table[i] { res.append((e.key, e.value)) }
        }
        return res
    }

    public var keys: [Key] { entries.map { $0.key } }
    public var values: [Value] { entries.map { $0.value } }

    /// Plain dictionary view (no order).
    public var dictionary: [Key: Value] { index }
}
