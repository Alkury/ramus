// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.dsoft.pb.idef.elements.{ProjectOptions,Readed,ReadedModel},
// com.ramussoft.database.StringCollator.

import Foundation
import RamusAttributes

/// Java `Readed`: one reader (reviewer) record of the IDEF0 diagram frame.
public final class Readed: Comparable {
    /// Java `Readed.dateFormat` pattern.
    public static let datePattern = "dd.MM.yyyy"

    public var delegate: ReaderPersistent

    public init(_ delegate: ReaderPersistent = ReaderPersistent()) {
        self.delegate = delegate
    }

    public var reader: String {
        get { delegate.reader ?? "" }
        set { delegate.reader = newValue }
    }

    /// Java `getDate()` (formatted "dd.MM.yyyy").
    public var dateString: String { Readed.format(delegate.date) }

    /// Java `setDate(String)`; returns false on parse error (Java threw ParseException).
    @discardableResult
    public func setDate(_ string: String) -> Bool {
        let f = DateFormatter()
        f.dateFormat = Readed.datePattern
        guard let d = f.date(from: string) else { return false }
        delegate.date = d
        return true
    }

    static func format(_ date: Date?) -> String {
        guard let date = date else { return "" }
        let f = DateFormatter()
        f.dateFormat = datePattern
        return f.string(from: date)
    }

    public static func < (a: Readed, b: Readed) -> Bool {
        (a.delegate.date ?? .distantPast) < (b.delegate.date ?? .distantPast)
    }

    public static func == (a: Readed, b: Readed) -> Bool { a === b }
}

/// Java `ReadedModel` (the Swing table model part dropped; data only).
public final class ReadedModel {
    private var readeds: [Readed] = []

    public init() {}

    public var count: Int { readeds.count }

    /// Java `addReaded()`.
    @discardableResult
    public func addReaded() -> Readed {
        let r = Readed()
        readeds.append(r)
        return r
    }

    public func removeReaded(at i: Int) { readeds.remove(at: i) }
    public func clearReadeds() { readeds.removeAll() }

    /// Java `getAllReaded()`: sorted by date (stable).
    public func allReaded() -> [Readed] {
        readeds.enumerated().sorted { a, b in
            if a.element < b.element { return true }
            if b.element < a.element { return false }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// Java `getSortReaded(int count)`: the `count` latest readers.
    public func sortReaded(_ count: Int) -> [Readed] {
        let all = allReaded()
        let n = min(count, all.count)
        return Array(all[(all.count - n)...])
    }

    /// Java `getValueAt(y, x)`.
    public func value(row y: Int, column x: Int) -> String {
        let r = readeds[y]
        return x == 0 ? r.reader : r.dateString
    }
}

/// Java `ProjectOptions`: model-level preferences (the "project" of one IDEF0 model) stored on
/// the model's root function as attribute F_PROJECT_PREFERENCES.
public final class ProjectOptions {
    public let readedModel = ReadedModel()
    /// Java `getDeligate()`.
    public var delegate: IDEF0ModelPreferencesPersistent

    public init(delegate: IDEF0ModelPreferencesPersistent = IDEF0ModelPreferencesPersistent()) {
        self.delegate = delegate
    }

    public var usedAt: String {
        get { delegate.usedAt ?? "" }
        set { delegate.usedAt = newValue }
    }
    public var projectAutor: String {
        get { delegate.projectAutor ?? "" }
        set { delegate.projectAutor = newValue }
    }
    public var projectName: String {
        get { delegate.projectName ?? "" }
        set { delegate.projectName = newValue }
    }
    public var definition: String {
        get { delegate.definition ?? "" }
        set { delegate.definition = newValue }
    }
    /// Java `getDateCreateDate()`.
    public var dateCreateDate: Date? {
        get { delegate.createDate }
        set { delegate.createDate = newValue }
    }
    /// Java `getDateChangeDate()` / `setChangeDate(Date)`.
    public var dateChangeDate: Date? {
        get { delegate.changeDate }
        set { delegate.changeDate = newValue }
    }
    /// Java `getCreateDate()` (formatted).
    public var createDateString: String { Readed.format(delegate.createDate) }
    /// Java `getChangeDate()` (formatted).
    public var changeDateString: String { Readed.format(delegate.changeDate) }
    /// Model letter used instead of "A" in node numbers (nil/empty -> "A").
    public var modelLetter: String? {
        get { delegate.modelLetter }
        set { delegate.modelLetter = newValue }
    }
    /// Default diagram page size, e.g. "A4", "A3", "A4x2".
    public var diagramSize: String? {
        get { delegate.diagramSize }
        set { delegate.diagramSize = newValue }
    }
    /// Attribute id used as DFDS "term".
    public var termAttribute: Int? {
        get { delegate.termAttribute }
        set { delegate.termAttribute = newValue }
    }
}
