// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Swift support code for the qualifier view-models: replaces the
// Swing `fireTableChanged`/`SwingUtilities.invokeLater` refresh pattern of the Java views.

import Foundation
import RamusCore

/// Coalesces engine events into one refresh per user action.
///
/// View-models call `markDirty()` from their engine listeners. The refresh callback runs:
/// * when a user transaction is committed (`EndUserTransactionCommand` stored),
/// * when an undo/redo of a whole user transaction finishes,
/// * immediately for changes made outside any user transaction / journal replay
///   (or when the engine has no journal).
public final class EngineChangeCoalescer {
    private weak var journal: Journaled?
    private var listener: JournalAdapter?
    private var replaying = false
    private var dirty = false
    private var flushing = false
    private let onFlush: () -> Void

    public init(engine: Engine, onFlush: @escaping () -> Void) {
        self.onFlush = onFlush
        self.journal = engine.journaled
        let l = JournalAdapter(
            afterStore: { [weak self] e in
                guard let self = self else { return }
                if e.command is EndUserTransactionCommand { self.flush() }
            },
            afterUndo: { [weak self] e in
                guard let self = self else { return }
                if e.command is EndUserTransactionCommand { self.replaying = true }
                if e.command is StartUserTransactionCommand { self.replaying = false; self.flush() }
            },
            afterRedo: { [weak self] e in
                guard let self = self else { return }
                if e.command is StartUserTransactionCommand { self.replaying = true }
                if e.command is EndUserTransactionCommand { self.replaying = false; self.flush() }
            })
        listener = l
        journal?.addJournalListener(l)
    }

    /// Unregisters the journal listener.
    public func close() {
        if let l = listener { journal?.removeJournalListener(l) }
        listener = nil
    }

    /// True while a user transaction is open or a journal replay (undo/redo) is running.
    public var isDeferring: Bool {
        guard let j = journal else { return false }
        return replaying || j.isUserTransactionStarted()
    }

    /// Records a change; refreshes now unless a user action is in progress.
    public func markDirty() {
        dirty = true
        if !isDeferring { flush() }
    }

    /// Runs the refresh callback if something changed.
    public func flush() {
        guard dirty, !flushing else { return }
        flushing = true
        dirty = false
        onFlush()
        flushing = false
    }
}

/// Runs `body` inside one user transaction (one undo step), as the Java actions did with
/// `startUserTransaction()` / `commitUserTransaction()`. Nested calls join the open transaction.
@discardableResult
public func performUserAction<T>(_ engine: Engine, _ body: () throws -> T) rethrows -> T {
    guard let j = engine.journaled, !j.isUserTransactionStarted() else { return try body() }
    j.startUserTransaction()
    do {
        let r = try body()
        j.commitUserTransaction()
        return r
    } catch {
        j.rollbackUserTransaction()
        throw error
    }
}
