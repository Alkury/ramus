// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.journal.{Journaled,JournalFactory,
// UserTransactional,JournalEngineImpl,BinaryDataInput,BinaryDataOutput} and journal.event.*.

import Foundation

/// Java `Journaled`: user transactions and undo/redo.
///
/// Usage (same as Java):
/// ```swift
/// let j = engine.journaled!
/// j.startUserTransaction()
/// ... modify engine ...
/// j.commitUserTransaction()      // one undo step
/// ```
public protocol Journaled: AnyObject {
    func canUndo() -> Bool
    func canRedo() -> Bool
    func startUserTransaction()
    func commitUserTransaction()
    func rollbackUserTransaction()
    func redoUserTransaction()
    func undoUserTransaction()
    func addJournalListener(_ listener: JournalListener)
    func removeJournalListener(_ listener: JournalListener)
    /// Java `getJournalListeners()`.
    func journalListeners() -> [JournalListener]
    func isUserTransactionStarted() -> Bool
    func close()
    /// Java `isEnable()/setEnable(boolean)`.
    var isEnabled: Bool { get set }
    func setNoUndoPoint()
    /// Java `getBranch()`.
    var branch: Int { get }
}

/// Java `journal.event.JournalEvent`.
public final class JournalEvent {
    public weak var journal: Journaled?
    public let command: Command?
    public let index: Int

    public init(journal: Journaled?, command: Command?, index: Int) {
        self.journal = journal
        self.command = command
        self.index = index
    }
}

/// Java `journal.event.JournalListener` (default no-op implementations replace `JournalAdatper`).
public protocol JournalListener: AnyObject {
    func beforeStore(_ event: JournalEvent)
    func afterStore(_ event: JournalEvent)
    func afterUndo(_ event: JournalEvent)
    func afterRedo(_ event: JournalEvent)
}
public extension JournalListener {
    func beforeStore(_ event: JournalEvent) {}
    func afterStore(_ event: JournalEvent) {}
    func afterUndo(_ event: JournalEvent) {}
    func afterRedo(_ event: JournalEvent) {}
}

/// Java `JournalAdatper` (sic) as a closure-friendly open class.
open class JournalAdapter: JournalListener {
    public var onBeforeStore: ((JournalEvent) -> Void)?
    public var onAfterStore: ((JournalEvent) -> Void)?
    public var onAfterUndo: ((JournalEvent) -> Void)?
    public var onAfterRedo: ((JournalEvent) -> Void)?
    public init(beforeStore: ((JournalEvent) -> Void)? = nil, afterStore: ((JournalEvent) -> Void)? = nil,
                afterUndo: ((JournalEvent) -> Void)? = nil, afterRedo: ((JournalEvent) -> Void)? = nil) {
        onBeforeStore = beforeStore; onAfterStore = afterStore; onAfterUndo = afterUndo; onAfterRedo = afterRedo
    }
    open func beforeStore(_ event: JournalEvent) { onBeforeStore?(event) }
    open func afterStore(_ event: JournalEvent) { onAfterStore?(event) }
    open func afterUndo(_ event: JournalEvent) { onAfterUndo?(event) }
    open func afterRedo(_ event: JournalEvent) { onAfterRedo?(event) }
}

/// Java `JournalFactory`: provides one `Journal` per (engine, branch).
public protocol JournalFactory: AnyObject {
    /// Java `getJournal(JournaledEngine, long)`.
    func journal(engine: JournaledEngine, branchId: Int) -> Journal
    func close()
    func addJournalListener(_ listener: JournalListener)
    func journalListeners() -> [JournalListener]
    func removeJournalListener(_ listener: JournalListener)
}

/// Java `UserTransactional`: guards against nested/unstarted user transactions.
/// Fully implemented.
open class UserTransactional: JournalListener, Journaled {
    public let journal: Journaled

    public init(journal: Journaled) {
        self.journal = journal
        journal.addJournalListener(self)
    }

    open func canRedo() -> Bool { journal.canRedo() }
    open func canUndo() -> Bool { journal.canUndo() }

    open func commitUserTransaction() {
        precondition(isUserTransactionStarted(), "Trying to end user transaction, but it is not started.")
        journal.commitUserTransaction()
    }

    open func redoUserTransaction() { journal.redoUserTransaction() }
    open func rollbackUserTransaction() { journal.rollbackUserTransaction() }

    open func startUserTransaction() {
        if isUserTransactionStarted() {
            #if DEBUG
            print("RamusCore: User transaction already started")
            #endif
            return
        }
        journal.startUserTransaction()
    }

    open func undoUserTransaction() { journal.undoUserTransaction() }
    open func addJournalListener(_ listener: JournalListener) { journal.addJournalListener(listener) }
    open func journalListeners() -> [JournalListener] { journal.journalListeners() }
    open func removeJournalListener(_ listener: JournalListener) { journal.removeJournalListener(listener) }
    open func isUserTransactionStarted() -> Bool { journal.isUserTransactionStarted() }
    open func close() { journal.close() }
    open var isEnabled: Bool {
        get { journal.isEnabled }
        set { journal.isEnabled = newValue }
    }
    open func setNoUndoPoint() { journal.setNoUndoPoint() }
    open var branch: Int { journal.branch }
}

/// Java `JournalEngineImpl`: `Journaled` view of a `JournaledEngine`'s *current* journal
/// (the journal changes when the active branch changes). Fully implemented.
public final class JournalEngineImpl: Journaled {
    public let engine: JournaledEngine

    public init(engine: JournaledEngine) { self.engine = engine }

    public var journal: Journal { engine.journal }

    public func canUndo() -> Bool { journal.canUndo() }
    public func canRedo() -> Bool { journal.canRedo() }
    public func startUserTransaction() { journal.startUserTransaction() }
    public func commitUserTransaction() { journal.commitUserTransaction() }
    public func rollbackUserTransaction() { journal.rollbackUserTransaction() }
    public func redoUserTransaction() { journal.redoUserTransaction() }
    public func undoUserTransaction() { journal.undoUserTransaction() }
    public func addJournalListener(_ listener: JournalListener) { engine.journalFactory.addJournalListener(listener) }
    public func journalListeners() -> [JournalListener] { engine.journalFactory.journalListeners() }
    public func removeJournalListener(_ listener: JournalListener) { engine.journalFactory.removeJournalListener(listener) }
    public func isUserTransactionStarted() -> Bool { journal.isUserTransactionStarted() }
    public func close() { engine.journalFactory.close() }
    /// Java threw "Dinamic enability is strange???" on set; Swift ignores the setter.
    public var isEnabled: Bool {
        get { journal.isEnabled }
        set { assertionFailure("JournalEngineImpl: dynamic enabling is not supported") }
    }
    public func setNoUndoPoint() { journal.setNoUndoPoint() }
    public var branch: Int { journal.branch }
}

/// Java `BinaryDataOutput` (extends `DataOutput`): big-endian primitive writer used by
/// journal commands. Implemented by `BinaryAccessFile` in phase B.
public protocol BinaryDataOutput: AnyObject {
    func writeByte(_ v: Int) throws
    func writeBoolean(_ v: Bool) throws
    func writeShort(_ v: Int) throws
    func writeInt(_ v: Int) throws
    func writeLong(_ v: Int) throws
    func writeDouble(_ v: Double) throws
    func write(_ bytes: Data) throws
    /// Java `write254String`: length-prefixed (1 byte, < 255) UTF-8 string.
    func write254String(_ string: String?) throws
    func writeString(_ string: String?) throws
    func writeSwimedString(_ string: String?) throws
    func writeBinary(_ bytes: Data?) throws
}

/// Java `BinaryDataInput` (extends `DataInput`).
public protocol BinaryDataInput: AnyObject {
    func readByte() throws -> Int
    func readBoolean() throws -> Bool
    func readShort() throws -> Int
    func readInt() throws -> Int
    func readLong() throws -> Int
    func readDouble() throws -> Double
    func read254String() throws -> String?
    func readString() throws -> String?
    func readSwimedString() throws -> String?
    /// Java `read()`: one unsigned byte, -1 at EOF.
    func read() throws -> Int
    func readBinary() throws -> Data?
}
