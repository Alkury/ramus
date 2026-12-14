// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.tcp.{RamusService,EventsFactory,EngineInvockerImpl}:
// one service object per connection holding the user, the session engine stack and an event
// collector whose events are returned with each call and forwarded to the other clients.

import Foundation
import RamusCore

/// Collects the engine events produced while one call executes (Java `EventsFactory`, which
/// registered proxy listeners on the session engine and filled an `EvenstHolder`).
final class SessionEventCollector: AttributeListener, ElementListener, ElementAttributeListener, QualifierListener,
    StreamListener, FormulaListener, BranchListener, JournalListener {
    let encoder: EventEncoder
    private(set) var events: [WireValue] = []
    var collecting = false

    init(encoder: EventEncoder) { self.encoder = encoder }

    func begin() { events.removeAll(); collecting = true }
    func end() -> [WireValue] { collecting = false; defer { events.removeAll() }; return events }

    private func add(_ w: WireValue?) { if collecting, let w = w { events.append(w) } }

    func attach(to engine: Engine, journal: Journaled) {
        engine.addAttributeListener(self)
        engine.addElementAttributeListener(self, qualifier: nil)
        engine.addQualifierListener(self)
        engine.addStreamListener(self)
        engine.addElementListener(self, qualifier: nil)
        engine.addBranchListener(self)
        engine.addFormulaListener(self)
        journal.addJournalListener(self)
    }

    func detach(from engine: Engine, journal: Journaled) {
        engine.removeAttributeListener(self)
        engine.removeElementAttributeListener(self, qualifier: nil)
        engine.removeQualifierListener(self)
        engine.removeStreamListener(self)
        engine.removeElementListener(self, qualifier: nil)
        engine.removeBranchListener(self)
        engine.removeFormulaListener(self)
        journal.removeJournalListener(self)
    }

    func attributeCreated(_ e: AttributeEvent) { add(encoder.attributeEvent(.attributeCreated, e)) }
    func attributeUpdated(_ e: AttributeEvent) { add(encoder.attributeEvent(.attributeUpdated, e)) }
    func attributeDeleted(_ e: AttributeEvent) { add(encoder.attributeEvent(.attributeDeleted, e)) }
    func beforeAttributeDeleted(_ e: AttributeEvent) { add(encoder.attributeEvent(.beforeAttributeDeleted, e)) }
    func attributeChanged(_ e: AttributeEvent) { add(encoder.elementAttributeChanged(e)) }
    func elementCreated(_ e: ElementEvent) { add(encoder.elementEvent(.elementCreated, e)) }
    func elementDeleted(_ e: ElementEvent) { add(encoder.elementEvent(.elementDeleted, e)) }
    func beforeElementDeleted(_ e: ElementEvent) { add(encoder.elementEvent(.beforeElementDeleted, e)) }
    func qualifierCreated(_ e: QualifierEvent) { add(encoder.qualifierEvent(.qualifierCreated, e)) }
    func qualifierDeleted(_ e: QualifierEvent) { add(encoder.qualifierEvent(.qualifierDeleted, e)) }
    func qualifierUpdated(_ e: QualifierEvent) { add(encoder.qualifierEvent(.qualifierUpdated, e)) }
    func beforeQualifierUpdated(_ e: QualifierEvent) { add(encoder.qualifierEvent(.beforeQualifierUpdated, e)) }
    func streamUpdated(_ e: StreamEvent) { add(encoder.streamEvent(.streamUpdated, e)) }
    func streamDeleted(_ e: StreamEvent) { add(encoder.streamEvent(.streamDeleted, e)) }
    func formulaChanged(_ e: FormulaEvent) { add(encoder.formulaEvent(e)) }
    func branchCreated(_ e: BranchEvent) { add(encoder.branchEvent(.branchCreated, e)) }
    func branchDeleted(_ e: BranchEvent) { add(encoder.branchEvent(.branchDeleted, e)) }
    func branchActivated(_ e: BranchEvent) { add(encoder.branchEvent(.branchActivated, e)) }
    func beforeStore(_ e: JournalEvent) { add(encoder.journalEvent(.journalBeforeStore, e)) }
    func afterStore(_ e: JournalEvent) { add(encoder.journalEvent(.journalAfterStore, e)) }
    func afterUndo(_ e: JournalEvent) { add(encoder.journalEvent(.journalAfterUndo, e)) }
    func afterRedo(_ e: JournalEvent) { add(encoder.journalEvent(.journalAfterRedo, e)) }
}

/// Context handed to server extension functions (`RamusServer.registerExtension`).
public struct ServerCallContext {
    public let sessionId: Int
    public let user: RamusUser
    /// The caller's session engine (run on the model queue only).
    public let engine: Engine
    public let journal: Journaled
    public let accessRules: AccessRules
    public let coder: WireCoder
}

/// One connected client (Java `RamusService`).
final class ServerSession {
    let id: Int
    let connection: FramedConnection
    let connectedAt = Date()
    /// Weak: late network callbacks may outlive a stopped server.
    weak var server: RamusServer!

    // Guarded by server.sessionsLock for cross-queue reads.
    var helloDone = false
    var login: String?
    var failedLogins = 0
    var closed = false

    // Model-queue state (valid after login).
    var guarded: GuardedIEngine?
    var serverRules: ServerAccessRules?
    var rules: IntegrityAccessorSuit?
    var sessionEngine: SessionEngine?
    var collector: SessionEventCollector?
    var log: SessionLog?
    var directory: URL?
    let coder: WireCoder

    init(id: Int, connection: FramedConnection, server: RamusServer) {
        self.id = id
        self.connection = connection
        self.server = server
        self.coder = WireCoder(persistentRegistries: [server.store.pluginFactory.persistentRegistry])
    }

    var user: RamusUser? { login.flatMap { server.userStore.user(login: $0) } }

    var info: SessionInfo {
        let u = user
        return SessionInfo(sessionId: id, login: login, userName: u?.name, remoteAddress: connection.remoteDescription,
                           connectedAt: connectedAt, isAdmin: u?.isAdmin ?? false)
    }

    /// Builds the engine stack after a successful login (model queue). Java built it in the
    /// `RamusService` constructor; we defer it until the user is known.
    func setUpEngine() throws {
        let store = server.store
        let serverRules = ServerAccessRules(engine: store.storage, userStore: server.userStore, login: { [weak self] in self?.login })
        let suit = IntegrityAccessorSuit()
        suit.addAccessRules(store.baseAccessRules())
        suit.addAccessRules(serverRules)
        let guarded = GuardedIEngine(base: store.storage, rules: suit, login: { [weak self] in self?.login })
        let dir = server.sessionDirectory(for: id)
        let se = try store.makeSessionEngine(storage: guarded, accessRules: suit, sessionDirectory: dir)
        coder.persistentRegistries = [se.pluginFactory.persistentRegistry, store.pluginFactory.persistentRegistry]
        let collector = SessionEventCollector(encoder: EventEncoder(coder: coder, pluginFactory: se.pluginFactory, engine: se.engine))
        collector.attach(to: se.engine, journal: se.journal)
        let log = SessionLog(engine: se.engine, journaled: se.journal, changeLog: server.changeLog, user: { [weak self] in self?.login })
        self.serverRules = serverRules
        self.rules = suit
        self.guarded = guarded
        self.sessionEngine = se
        self.collector = collector
        self.log = log
        self.directory = dir
    }

    /// Java `RamusService.close` (model queue).
    func tearDown() {
        if let se = sessionEngine {
            log?.dispose()
            collector?.detach(from: se.engine, journal: se.journal)
            se.close()
        }
        sessionEngine = nil
        collector = nil
        log = nil
        guarded = nil
        if let d = directory { try? FileManager.default.removeItem(at: d) }
    }

    func send(_ frame: Frame) { connection.send(frame) }
}
