// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.data.Rows, RowsSum and Table.

import Foundation
import RamusCore

/// A list of report rows with a cursor (Java `Rows extends ArrayList<Row>`). Rows produced by
/// a query keep a link to the rows they were computed from (`parent`); advancing a
/// `RowsSum` advances its parent in step, which is how XML report tables walk nested
/// queries.
open class Rows: Sequence, CustomStringConvertible {
    /// The list contents (Java `ArrayList` elements).
    public var rows: [ReportRow]
    public let data: ReportData
    private var storedRowSet: ReportRowSet?
    /// Java `position`.
    public var position = -1
    /// Java `getParent()/setParent()`.
    public var parent: Rows?
    /// Java `defaultAttribute`.
    public var defaultAttribute: String?
    /// Java `qualifierName`.
    public var qualifierName: String?

    /// Java `Rows(RowSet, Data[, load])`: `load` copies every row of the row set (hierarchy order).
    public init(rowSet: ReportRowSet?, data: ReportData, load: Bool = true) {
        self.data = data
        self.storedRowSet = rowSet
        self.rows = (load ? rowSet?.allRows() : nil) ?? []
    }

    /// Java `getRowSet()/setRowSet()`.
    open var rowSet: ReportRowSet? {
        get { storedRowSet }
        set { storedRowSet = newValue }
    }

    // MARK: List

    public var count: Int { rows.count }
    public var isEmpty: Bool { rows.isEmpty }
    public subscript(i: Int) -> ReportRow { rows[i] }
    public func makeIterator() -> IndexingIterator<[ReportRow]> { rows.makeIterator() }
    public func append(_ row: ReportRow) { rows.append(row) }
    public func append(contentsOf other: Rows) { rows.append(contentsOf: other.rows) }
    public func append(contentsOf other: [ReportRow]) { rows.append(contentsOf: other) }
    /// Java `indexOf` (row equality).
    public func index(of row: ReportRow) -> Int { rows.firstIndex(where: { $0 == row }) ?? -1 }
    public func remove(at i: Int) { rows.remove(at: i) }

    /// Java `ArrayList.clone()`.
    open func clone() -> Rows {
        let r = Rows(rowSet: storedRowSet, data: data, load: false)
        copyFields(to: r)
        return r
    }

    func copyFields(to r: Rows) {
        r.rows = rows
        r.position = position
        r.parent = parent
        r.defaultAttribute = defaultAttribute
        r.qualifierName = qualifierName
    }

    /// Java `AbstractCollection.toString()`: "[a, b]".
    public var description: String { "[" + rows.map(\.name).joined(separator: ", ") + "]" }

    // MARK: Cursor

    /// Java `next()`.
    @discardableResult
    open func next() -> ReportRow? {
        position += 1
        return position < rows.count ? rows[position] : nil
    }

    /// Java `first()`.
    open func first() { position = -1 }

    /// Java `getCurrent()`.
    public var current: ReportRow? {
        position >= 0 && position < rows.count ? rows[position] : nil
    }

    /// Java `getNumber()`: 1-based cursor position.
    public var number: Int { position + 1 }

    /// Java `getCurrentAttribute()`.
    public func currentAttribute() throws -> Any? {
        guard let c = current else { throw ReportError("No current row") }
        return try c.attribute(defaultAttribute ?? "", rows: self)
    }

    /// Java `getAttribute(String)`: attribute of the current row.
    public func attribute(_ name: String) throws -> Any? {
        guard let c = current else { throw ReportError("No current row in rows \(description)") }
        return try c.attribute(name, rows: self)
    }

    // MARK: Lookup

    /// Java `getRowById(long)` / `getRow(long)`: copy of a row of the row set.
    public func row(byId id: Int) -> ReportRow? { rowSet?.findRow(id) }

    /// Java `getRow(String)`: the row-set row whose element has this name.
    public func row(named name: String) -> ReportRow? {
        guard let rs = rowSet, let e = data.engine.element(named: name, qualifierId: rs.qualifier.id) else { return nil }
        return rs.findRow(e.id)
    }

    /// Java `addRow(long)`: adds a copy of the row-set row (if found).
    @discardableResult
    open func addRow(_ elementId: Int) -> ReportRow? {
        guard let row = rowSet?.findRow(elementId) else { return nil }
        rows.append(row)
        return row
    }

    // MARK: Queries

    /// Java `getConnection(String)`: rows connected to each row of this list, as a `RowsSum`
    /// whose parent is this list.
    public func connection(_ name: String) throws -> Rows {
        let qualifier = rowSet?.qualifier
        let connection = try data.connection(rows: self, qualifier: qualifier, name: name)
        let result = RowsSum(data: data)
        var opposite: Qualifier?
        if let qualifier {
            opposite = try connection.opposite(data: data, qualifier: qualifier)
            if let opposite { result.rowSet = data.rowSet(opposite) }
        }
        for row in rows {
            let connected = try connection.connected(data: data, row: row)
            result.addRows(connected)
            if opposite == nil { result.rowSet = connected.rowSet }
        }
        result.parent = self
        return result
    }

    /// Java `getUniqueRows()`.
    public func uniqueRows() -> Rows {
        let r = Rows(rowSet: rowSet, data: data, load: false)
        r.parent = parent
        for row in rows where r.index(of: row) < 0 { r.rows.append(row) }
        return r
    }

    /// Java `sort()`: a sorted clone (row names, StringCollator).
    public func sorted() -> Rows {
        let r = clone()
        r.rows = stableSort(r.rows) { $0.compare(to: $1) }
        return r
    }

    /// Java `toTable()` / `asTable()`: one table row per cursor position of this list, one
    /// column per level of the query (the current row of each parent list).
    public func toTable() -> ReportTable {
        var chain: [Rows] = []
        var p: Rows? = self
        while let r = p { chain.append(r); p = r.parent }
        let columnCount = chain.count
        let saved = chain.map(\.position)
        for r in chain { r.position = -1 }
        let table = ReportTable(columnCount: columnCount)
        while next() != nil {
            var cells = [ReportRow?](repeating: nil, count: columnCount)
            for (i, r) in chain.enumerated() { cells[columnCount - 1 - i] = r.current }
            table.addRow(cells)
        }
        for (i, r) in chain.enumerated() { r.position = saved[i] }
        return table
    }
}

/// Java `RowsSum`: the concatenation of the rows connected to each row of `parent`;
/// `next()` keeps the parent's cursor on the row the current one came from.
public final class RowsSum: Rows {
    private var contained: [Rows] = []
    private var cpos = -1
    private var sum = 0

    public init(data: ReportData) {
        super.init(rowSet: nil, data: data, load: false)
    }

    public func addRows(_ rows: Rows) {
        contained.append(rows)
        self.rows.append(contentsOf: rows.rows)
    }

    @discardableResult
    public override func next() -> ReportRow? {
        let next = super.next()
        if next != nil {
            sum += 1
            if cpos < 0 || sum >= contained[cpos].count {
                advanceParent()
            }
        }
        return next
    }

    private func advanceParent() {
        parent?.next()
        cpos += 1
        sum = 0
        while cpos < contained.count, contained[cpos].count == 0 {
            parent?.next()
            cpos += 1
        }
    }

    public override func first() {
        super.first()
        parent?.first()
        cpos = -1
        sum = 0
    }

    public override func clone() -> Rows {
        let r = RowsSum(data: data)
        copyFields(to: r)
        r.rowSet = rowSet
        r.contained = contained
        r.cpos = cpos
        r.sum = sum
        return r
    }
}

/// Java `Table`: rows of a query flattened into a grid of rows (see `Rows.toTable()`).
public final class ReportTable: CustomStringConvertible {
    private(set) var cells: [[ReportRow?]] = []
    /// Java `getColumnCount()`.
    public let columnCount: Int

    public init(columnCount: Int) { self.columnCount = columnCount }

    public func addRow(_ rows: [ReportRow?]) { cells.append(rows) }

    /// Java `getRowCount()`.
    public var rowCount: Int { cells.count }

    /// Java `getCell(row, column)` / `getCellAt`.
    public func cell(row: Int, column: Int) -> ReportRow? {
        guard row >= 0, row < cells.count, column >= 0, column < cells[row].count else { return nil }
        return cells[row][column]
    }

    /// Java `removeDublicates()`.
    public func removeDuplicates() {
        var seen = Set<[JavaKey]>()
        var result: [[ReportRow?]] = []
        for r in cells {
            let key = r.map { JavaKey($0) }
            if seen.insert(key).inserted { result.append(r) }
        }
        cells = result
    }

    /// Java `sort(int column)`: by row names (StringCollator).
    public func sort(column: Int) {
        cells = stableSort(cells) { a, b in
            guard let x = a[column], let y = b[column] else { return 0 }
            return x.compare(to: y)
        }
    }

    /// Java `sort(int column, String attribute)`: by an attribute value (nulls last).
    public func sort(column: Int, attribute: String) {
        cells = stableSort(cells) { a, b in
            let o1 = try? a[column]?.attribute(attribute)
            let o2 = try? b[column]?.attribute(attribute)
            return compareValues(o1 ?? nil, o2 ?? nil)
        }
    }

    public var description: String {
        var sb = "<table>\n"
        for r in cells {
            sb += "<tr>\n"
            for c in r { sb += "<td>" + (c.map(\.name) ?? "null") + "<td>\n" }
            sb += "<tr>\n"
        }
        sb += "</table>\n"
        return sb
    }
}

/// Comparison used by `Table.sort(column, attribute)`: nulls last, comparable non-strings
/// natively, everything else by collator on the string form.
func compareValues(_ object1: Any?, _ object2: Any?) -> Int {
    guard let object1 else { return object2 == nil ? 0 : 1 }
    guard let object2 else { return -1 }
    if !(object1 is String) {
        if let a = object1 as? Double, let b = JavaSupport.int(object2).map(Double.init) ?? (object2 as? Double) {
            return a < b ? -1 : (a > b ? 1 : 0)
        }
        if let a = JavaSupport.int(object1), let b = JavaSupport.int(object2) { return a < b ? -1 : (a > b ? 1 : 0) }
        if let a = object1 as? Date, let b = object2 as? Date { return a < b ? -1 : (a > b ? 1 : 0) }
        if let a = object1 as? ReportRow, let b = object2 as? ReportRow { return a.compare(to: b) }
    }
    return JavaSupport.collatorCompare(JavaSupport.toString(object1), JavaSupport.toString(object2))
}

/// Java `Collections.sort` (stable merge sort) with an Int comparator.
func stableSort<T>(_ array: [T], _ compare: (T, T) -> Int) -> [T] {
    let indexed = array.enumerated().map { ($0.offset, $0.element) }
    return indexed.sorted { a, b in
        let c = compare(a.1, b.1)
        return c != 0 ? c < 0 : a.0 < b.0
    }.map(\.1)
}
