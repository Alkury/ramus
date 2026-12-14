// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Swift support code replacing the anonymous Swing listeners
// (QualifierAdapter, ElementAdapter, ElementAttributeListener, JournalListener...) of the views.

import Foundation
import RamusCore

/// Registers engine listeners and removes all of them in `removeAll()` (models call it in
/// `close()`). Handlers should capture their owner weakly.
public final class EngineListenerBag {
    public let engine: Engine
    private var removers: [() -> Void] = []

    public init(engine: Engine) { self.engine = engine }

    deinit { removeAll() }

    public func onElementAttributeChanged(qualifier: Qualifier? = nil, _ handler: @escaping (AttributeEvent) -> Void) {
        let l = ElementAttributeAdapter(handler)
        engine.addElementAttributeListener(l, qualifier: qualifier)
        let e = engine
        removers.append { e.removeElementAttributeListener(l, qualifier: qualifier) }
    }

    public func onElement(qualifier: Qualifier? = nil, created: ((ElementEvent) -> Void)? = nil,
                          deleted: ((ElementEvent) -> Void)? = nil, beforeDeleted: ((ElementEvent) -> Void)? = nil) {
        let l = ElementAdapter(elementCreated: created, elementDeleted: deleted, beforeElementDeleted: beforeDeleted)
        engine.addElementListener(l, qualifier: qualifier)
        let e = engine
        removers.append { e.removeElementListener(l, qualifier: qualifier) }
    }

    public func onQualifier(created: ((QualifierEvent) -> Void)? = nil, updated: ((QualifierEvent) -> Void)? = nil,
                            deleted: ((QualifierEvent) -> Void)? = nil) {
        let l = QualifierAdapter(qualifierCreated: created, qualifierDeleted: deleted, qualifierUpdated: updated)
        engine.addQualifierListener(l)
        let e = engine
        removers.append { e.removeQualifierListener(l) }
    }

    public func onAttribute(created: ((AttributeEvent) -> Void)? = nil, updated: ((AttributeEvent) -> Void)? = nil,
                            deleted: ((AttributeEvent) -> Void)? = nil) {
        let l = AttributeAdapter(attributeUpdated: updated, attributeCreated: created, attributeDeleted: deleted)
        engine.addAttributeListener(l)
        let e = engine
        removers.append { e.removeAttributeListener(l) }
    }

    public func onFormula(_ handler: @escaping (FormulaEvent) -> Void) {
        let l = FormulaAdapter(handler)
        engine.addFormulaListener(l)
        let e = engine
        removers.append { e.removeFormulaListener(l) }
    }

    public func onStream(_ handler: @escaping (StreamEvent) -> Void) {
        let l = StreamAdapter(streamUpdated: handler, streamDeleted: handler)
        engine.addStreamListener(l)
        let e = engine
        removers.append { e.removeStreamListener(l) }
    }

    /// Journal changes (store/undo/redo) — e.g. to refresh undo/redo enablement.
    public func onJournal(_ handler: @escaping (JournalEvent) -> Void) {
        guard let j = engine.journaled else { return }
        let l = JournalAdapter(afterStore: handler, afterUndo: handler, afterRedo: handler)
        j.addJournalListener(l)
        removers.append { [weak j] in j?.removeJournalListener(l) }
    }

    public func removeAll() {
        let r = removers
        removers = []
        for f in r { f() }
    }
}
