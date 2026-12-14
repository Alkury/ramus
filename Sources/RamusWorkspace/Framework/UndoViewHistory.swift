// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.History (which view was active
// when a user transaction started, so undo/redo can bring it back).

import Foundation
import RamusCore

/// What the window showed when an undoable action started (Java `History.Command`: the view's
/// "open action" event and the workspace).
public struct UndoViewLocation: Equatable, Sendable {
    /// Command that reopens the view (Java ActionEvent key, e.g. "OpenQualifier", "OpenIDEF0Diagram").
    public var openCommand: String
    /// Identifier of the opened object (qualifier id, diagram id...).
    public var objectId: Int?
    public var workspace: String?
    public init(openCommand: String, objectId: Int? = nil, workspace: String? = nil) {
        self.openCommand = openCommand
        self.objectId = objectId
        self.workspace = workspace
    }
}

/// Records the active view for every started user transaction and reports it after undo/redo of
/// that transaction (the shell then reopens the view and switches workspace — Java fired
/// `ShowWorkspace` when it differed). Kept in memory per document (Java also appended to
/// `gui.journal` in the session folder for crash recovery).
public final class UndoViewHistory {
    public let engine: Engine
    /// Supplies the current location when a transaction starts.
    public var currentLocation: () -> UndoViewLocation?
    /// Called after undo/redo with the location recorded for that transaction.
    public var onNavigate: ((UndoViewLocation) -> Void)?
    private var entries: [Int: [Int: UndoViewLocation]] = [:]
    private var listener: JournalAdapter?

    public init(engine: Engine, currentLocation: @escaping () -> UndoViewLocation?) {
        self.engine = engine
        self.currentLocation = currentLocation
        guard let j = engine.journaled else { return }
        let l = JournalAdapter(afterStore: { [weak self] e in self?.stored(e) },
                               afterUndo: { [weak self] e in self?.replayed(e) },
                               afterRedo: { [weak self] e in self?.replayed(e) })
        j.addJournalListener(l)
        listener = l
    }

    deinit { close() }

    private func branch(_ e: JournalEvent) -> Int { e.journal?.branch ?? -1 }

    private func stored(_ e: JournalEvent) {
        guard e.command is StartUserTransactionCommand, let loc = currentLocation() else { return }
        entries[branch(e), default: [:]][e.index] = loc
    }

    private func replayed(_ e: JournalEvent) {
        guard e.command is StartUserTransactionCommand, let loc = entries[branch(e)]?[e.index] else { return }
        onNavigate?(loc)
    }

    /// Location recorded for a journal index (tests / diagnostics).
    public func location(branch: Int, index: Int) -> UndoViewLocation? { entries[branch]?[index] }

    public func close() {
        if let l = listener { engine.journaled?.removeJournalListener(l) }
        listener = nil
    }
}
