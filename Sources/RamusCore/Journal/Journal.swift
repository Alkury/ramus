// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.journal.{Journal,
// DirectoryJournalFactory}.

import Foundation

/// Java `Journal`: the undo/redo log of one branch, stored as Java-compatible command bytes.
///
/// Layout per command: engine id byte, command type byte, body, length footer, footer type.
/// The file pointer is the undo position: `undo` reads the previous command backwards,
/// `redo` the next one; `store` writes at the pointer and truncates the rest.
open class Journal: Journaled {
    /// Java `RedoCallback`: return false to skip executing a command during redo.
    public typealias RedoCallback = (Command) -> Bool

    /// Java `Journal.checkThreads`: commits from another thread than the one that started
    /// the user transaction are ignored.
    nonisolated(unsafe) public static var checkThreads = true

    public let branch: Int
    public var isEnabled: Bool = false
    /// Java `isLock()/setLock()`.
    public var isLocked: Bool = false
    public private(set) var accessFile: BinaryAccessFile?
    private var listeners: [JournalListener] = []
    private var engines: [Int: JournaledEngine] = [:]
    private var transaction = false
    private var userTransactionThread: ObjectIdentifier?
    private var minCommandPos = 0

    /// Java `Journal(BinaryAccessFile, long branch)`.
    public init(accessFile: BinaryAccessFile?, branch: Int) {
        self.accessFile = accessFile
        self.branch = branch
    }

    /// Opens (or creates) a journal file; `file == nil` -> no storage (disabled journal).
    public convenience init(file: URL?, branch: Int) {
        self.init(accessFile: file.flatMap { try? BinaryAccessFile(url: $0) }, branch: branch)
    }

    /// Java `registerEngine(JournaledEngine)`.
    open func registerEngine(_ engine: JournaledEngine) { engines[engine.id] = engine }
    open func engine(withId id: Int) -> JournaledEngine? { engines[id] }

    open func addJournalListener(_ listener: JournalListener) { listeners.append(listener) }
    open func removeJournalListener(_ listener: JournalListener) { listeners = ListenerList.removing(listeners, listener) }
    open func journalListeners() -> [JournalListener] { listeners }
    open func isUserTransactionStarted() -> Bool { transaction }

    /// Java `getPointer()`.
    open var pointer: Int { isEnabled ? (accessFile?.filePointer ?? 0) : 0 }

    /// Java `store(Command)`.
    open func store(_ command: Command) {
        guard isEnabled, let f = accessFile, let code = Command.typeCode(of: command) else { return }
        let event = JournalEvent(journal: self, command: command, index: pointer)
        for l in listeners { l.beforeStore(event) }
        let start = f.filePointer
        do {
            try f.writeByte(command.engineId)
            try f.writeByte(code)
            try command.writeCommand(f, commandLength: 2)
        } catch {
            FileHandle.standardError.write(Data("RamusCore: journal store failed: \(error)\n".utf8))
            f.setLength(start)
            f.seek(start)
            return
        }
        if f.length > f.filePointer { f.setLength(f.filePointer) }
        if command is StopUndoPointCommand { minCommandPos = f.filePointer }
        for l in listeners { l.afterStore(event) }
    }

    /// Java `moveStart()`.
    open func moveStart() { if isEnabled { accessFile?.seek(0) } }
    /// Java `moveEnd()`.
    open func moveEnd() { if isEnabled, let f = accessFile { f.seek(f.length) } }

    /// Java `isEnd()`.
    open var isEnd: Bool {
        guard isEnabled, let f = accessFile else { return true }
        return f.filePointer == f.length
    }

    /// Java `isStart()`.
    open var isStart: Bool {
        guard isEnabled, let f = accessFile else { return true }
        return f.filePointer <= minCommandPos
    }

    private func readCommand(_ f: BinaryAccessFile) throws -> Command {
        let engineId = try f.read()
        let code = try f.read()
        guard let type = Command.commandType(forCode: code) else {
            throw BinaryAccessFile.InvalidData(message: "Unknown command type \(code)")
        }
        let command = type.init(engine: engines[engineId])
        try command.readCommand(f, commandLength: 2)
        if command is StopUndoPointCommand { minCommandPos = f.filePointer }
        return command
    }

    /// Java `redo(RedoCallback)`: executes the next command (on `engine.deligate`).
    @discardableResult
    open func redo(_ callback: RedoCallback? = nil) -> Command? {
        guard let f = accessFile else { return nil }
        let index = pointer
        do {
            let command = try readCommand(f)
            if callback?(command) ?? true, let e = command.engine { command.redo(e.deligate) }
            let event = JournalEvent(journal: self, command: command, index: index)
            for l in listeners { l.afterRedo(event) }
            return command
        } catch {
            f.seek(index)
            FileHandle.standardError.write(Data("RamusCore: journal redo failed: \(error)\n".utf8))
            return nil
        }
    }

    /// Java `undo()`: reverts the previous command.
    @discardableResult
    open func undo() -> Command? {
        guard let f = accessFile else { return nil }
        let index = pointer
        do {
            try Command.moveCommandStart(f)
            let pos = f.filePointer
            let command = try readCommand(f)
            f.seek(pos)
            if let e = command.engine { command.undo(e.deligate) }
            let event = JournalEvent(journal: self, command: command, index: pointer)
            for l in listeners { l.afterUndo(event) }
            return command
        } catch {
            f.seek(index)
            FileHandle.standardError.write(Data("RamusCore: journal undo failed: \(error)\n".utf8))
            return nil
        }
    }

    open func close() {
        accessFile?.close()
        accessFile = nil
    }

    open func canUndo() -> Bool { !isLocked && !isStart }
    open func canRedo() -> Bool { !isLocked && !isEnd }

    private var currentThread: ObjectIdentifier { ObjectIdentifier(Thread.current) }
    nonisolated(unsafe) private static var threadMismatchLogged = false

    /// Java silently ignores user-transaction calls from another thread when `checkThreads`
    /// is on; debug builds log the first occurrence.
    private func threadMismatch(_ what: String) {
        #if DEBUG
        if !Journal.threadMismatchLogged {
            Journal.threadMismatchLogged = true
            FileHandle.standardError.write(Data(("RamusCore: \(what) ignored: called from a different thread than "
                + "startUserTransaction (Journal.checkThreads is on). Further occurrences are not logged.\n").utf8))
        }
        #endif
    }

    open func startUserTransaction() {
        if transaction {
            if Journal.checkThreads && userTransactionThread != currentThread {
                threadMismatch("startUserTransaction")
                return
            }
            preconditionFailure("Transaction is already started")
        }
        transaction = true
        store(StartUserTransactionCommand(engine: nil))
        if Journal.checkThreads { userTransactionThread = currentThread }
    }

    open func commitUserTransaction() {
        if Journal.checkThreads && userTransactionThread != currentThread {
            threadMismatch("commitUserTransaction")
            return
        }
        precondition(transaction, "Transaction is not started")
        transaction = false
        store(EndUserTransactionCommand(engine: nil))
        if Journal.checkThreads { userTransactionThread = nil }
    }

    /// Java `rollbackUserTransaction()`: undoes back to the transaction start and drops it.
    open func rollbackUserTransaction() {
        while true {
            guard let command = undo() else { break }
            if command is StartUserTransactionCommand { break }
            if command is EndUserTransactionCommand {
                redo()
                FileHandle.standardError.write(Data("RamusCore: Trying to rollback commited transaction\n".utf8))
                return
            }
        }
        transaction = false
        userTransactionThread = nil
        if let f = accessFile, f.length > f.filePointer { f.setLength(f.filePointer) }
    }

    /// Java `redoUserTransaction()`.
    open func redoUserTransaction() {
        var counter = 0
        guard let first = redo() else { return }
        counter += 1
        var ok = first is StartUserTransactionCommand
        if ok {
            while true {
                guard let c = redo() else { ok = false; break }
                if c is EndUserTransactionCommand { break }
                counter += 1
            }
        }
        if !ok {
            while counter > 0 { counter -= 1; undo() }
        }
    }

    /// Java `undoUserTransaction()`.
    open func undoUserTransaction() {
        var counter = 0
        guard let first = undo() else { return }
        counter += 1
        var ok = first is EndUserTransactionCommand
        if ok {
            while true {
                guard let c = undo() else { ok = false; break }
                if c is StartUserTransactionCommand { break }
                counter += 1
            }
        }
        if !ok {
            while counter > 0 { counter -= 1; redo() }
        }
    }

    /// Java `setNoUndoPoint()`.
    open func setNoUndoPoint() {
        store(StopUndoPointCommand(engine: engines.values.first))
    }
}

/// Java `DirectoryJournalFactory`: one journal file `ramus-<branch>.journal` per branch in
/// `directory`. With `directory == nil` every journal is disabled (no undo), like Java.
open class DirectoryJournalFactory: JournalFactory {
    public let directory: URL?
    private var listeners: [JournalListener] = []
    private var journals: [Int: Journal] = [:]

    public init(directory: URL?) { self.directory = directory }

    /// Storage of a branch journal; nil -> disabled journal.
    open func makeAccessFile(branchId: Int) throws -> BinaryAccessFile? {
        guard let d = directory else { return nil }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return try BinaryAccessFile(url: d.appendingPathComponent("ramus-\(branchId).journal"))
    }

    open func journal(engine: JournaledEngine, branchId: Int) -> Journal {
        if let j = journals[branchId] { return j }
        guard let file = (try? makeAccessFile(branchId: branchId)) ?? nil else {
            let j = Journal(accessFile: nil, branch: -1)
            j.isEnabled = false
            return j
        }
        let j = Journal(accessFile: file, branch: branchId)
        j.registerEngine(engine)
        j.isEnabled = true
        journals[branchId] = j
        for l in listeners { j.addJournalListener(l) }
        return j
    }

    open func close() {
        for j in journals.values { j.close() }
    }

    open func addJournalListener(_ listener: JournalListener) {
        listeners.append(listener)
        for j in journals.values { j.addJournalListener(listener) }
    }

    open func journalListeners() -> [JournalListener] { listeners }

    open func removeJournalListener(_ listener: JournalListener) {
        listeners = ListenerList.removing(listeners, listener)
        for j in journals.values { j.removeJournalListener(listener) }
    }

    /// Java `loadJournals(JournaledEngine)`: opens every `ramus-N.journal` (sorted by branch)
    /// for session recovery.
    open func loadJournals(engine: JournaledEngine) -> [Journal] {
        guard let d = directory,
              let files = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) else { return [] }
        var found: [(Int, Journal)] = []
        for f in files {
            let name = f.lastPathComponent
            guard name.hasPrefix("ramus-"), name.hasSuffix(".journal"),
                  let branch = Int(name.dropFirst(6).dropLast(8)),
                  let file = try? BinaryAccessFile(url: f) else { continue }
            let j = Journal(accessFile: file, branch: branch)
            j.registerEngine(engine)
            j.isEnabled = true
            for l in listeners { j.addJournalListener(l) }
            journals[branch] = j
            found.append((branch, j))
        }
        return found.sorted { $0.0 < $1.0 }.map { $0.1 }
    }
}

/// Swift addition: `DirectoryJournalFactory` whose journals live in memory (undo/redo without
/// a session directory; nothing survives a crash).
open class MemoryJournalFactory: DirectoryJournalFactory {
    public init() { super.init(directory: nil) }
    open override func makeAccessFile(branchId: Int) throws -> BinaryAccessFile? { BinaryAccessFile() }
}
