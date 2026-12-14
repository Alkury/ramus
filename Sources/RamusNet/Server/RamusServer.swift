// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.tcp.TcpServer (accept loop, services list, processEvents,
// connection limit) and com.ramussoft.server.TcpServerConnection (per-connection protocol loop),
// rewritten on Network.framework with the RamusNet v1 protocol.

import Foundation
import Network
import RamusCore

/// Server settings (Java: `ramus-database.conf` keys `hostname`, `CanUndoRedo`, `WebPort`, ...).
public struct RamusServerConfiguration {
    /// Bind address: "0.0.0.0" for all interfaces, "127.0.0.1" for local only.
    public var host: String = "0.0.0.0"
    /// TCP port (0 = ephemeral; read `RamusServer.port` after `start`).
    public var port: UInt16 = RamusProtocol.defaultPort
    /// TLS (recommended for any non-local use; passwords travel inside the connection).
    public var tls: RamusTLSConfiguration?
    public var serverName: String = "Ramus Server"
    public var serverVersion: String = "1.0"
    /// Java `CanUndoRedo` (default true).
    public var canUndoRedo: Bool = true
    /// Java licensing limit (3 connections in the non-corporate build); nil = unlimited.
    public var maxConnections: Int?
    /// Directory for `users.json`, `changes.log` and per-session journals; nil = in memory
    /// and a temporary directory.
    public var baseDirectory: URL?
    /// Password for the "admin" user created on first start (nil: a random one, see
    /// `RamusServer.generatedAdminPassword`).
    public var initialAdminPassword: String?
    /// PBKDF2 iterations for new password hashes.
    public var passwordIterations: Int = PasswordHasher.defaultIterations
    /// Periodic save interval when the model changed; nil disables.
    public var autosaveInterval: TimeInterval? = 60
    /// Save shortly after each committed user transaction.
    public var saveOnCommit: Bool = true
    /// Wrong passwords tolerated per connection before it is closed.
    public var maxFailedLogins: Int = 5
    /// Optional HTTP endpoints (status, backup, log, model browsing); nil disables.
    public var http: RamusHTTPConfiguration?

    public init() {}
}

/// The multi-user server: hosts one shared model, authenticates users, applies the access
/// rules, executes engine calls and pushes change events to the other clients.
///
/// Threading: network I/O on per-connection queues; every engine call of every session on one
/// serial `modelQueue` (engines aren't thread-safe and the storage is shared); account calls
/// (password hashing) on a concurrent queue.
public final class RamusServer: @unchecked Sendable {
    public enum State: Equatable { case stopped, running(port: UInt16), failed(String) }

    public let configuration: RamusServerConfiguration
    public let store: ServerModelStore
    public let userStore: UserStore
    public let changeLog: ServerChangeLog
    /// Random password given to the bootstrap "admin" user (nil if configured or pre-existing).
    public private(set) var generatedAdminPassword: String?

    public let modelQueue = DispatchQueue(label: "ramus.server.model")
    let accountQueue = DispatchQueue(label: "ramus.server.accounts", attributes: .concurrent)
    private let networkQueue = DispatchQueue(label: "ramus.server.network")

    private var listener: NWListener?
    private var http: RamusHTTPServer?
    let sessionsLock = NSLock()
    private var sessions: [Int: ServerSession] = [:]
    private var nextSessionId = 1
    private var pushSeq: UInt64 = 0
    private var stateLock = NSLock()
    private var _state: State = .stopped
    private var dirty = false
    private var saveScheduled = false
    private var autosaveTimer: DispatchSourceTimer?
    private let tempBase: URL
    private var extensions: [String: (ServerCallContext, [WireValue]) throws -> WireValue] = [:]
    private let extensionsLock = NSLock()

    /// State changes (on an internal queue).
    public var onStateChange: ((State) -> Void)?
    /// Session connect/login/disconnect (on an internal queue).
    public var onSessionsChange: (([SessionInfo]) -> Void)?
    /// Save failures etc. (on the model queue).
    public var onError: ((Error) -> Void)?

    public init(configuration: RamusServerConfiguration, store: ServerModelStore) throws {
        self.configuration = configuration
        self.store = store
        let base = configuration.baseDirectory
        if let b = base { try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true) }
        userStore = try UserStore(fileURL: base?.appendingPathComponent("users.json"), iterations: configuration.passwordIterations)
        changeLog = try ServerChangeLog(fileURL: base?.appendingPathComponent("changes.log"))
        tempBase = (base ?? FileManager.default.temporaryDirectory.appendingPathComponent("ramus-server-\(UUID().uuidString)"))
            .appendingPathComponent("sessions")
        generatedAdminPassword = try userStore.bootstrapIfNeeded(adminPassword: configuration.initialAdminPassword)
        try userStore.ensureGroups(store.pluginGroups)
    }

    public var state: State { stateLock.lock(); defer { stateLock.unlock() }; return _state }

    private func setState(_ s: State) {
        stateLock.lock(); _state = s; stateLock.unlock()
        onStateChange?(s)
    }

    /// Bound port while running.
    public var port: UInt16? { if case .running(let p) = state { return p }; return nil }

    // MARK: lifecycle

    /// Starts listening; returns when the listener is ready (or throws).
    public func start(timeout: TimeInterval = 10) throws {
        guard listener == nil else { return }
        // Java TcpServer: `Journal.checkThreads = false` — session calls run on a serial
        // dispatch queue whose blocks may execute on different threads.
        Journal.checkThreads = false
        try? FileManager.default.removeItem(at: tempBase)
        try FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        let params = try configuration.tls.map { try $0.serverParameters() } ?? plainParameters()
        params.allowLocalEndpointReuse = true
        let port = NWEndpoint.Port(rawValue: configuration.port) ?? .any
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(configuration.host), port: port)
        let l = try NWListener(using: params)
        let ready = DispatchSemaphore(value: 0)
        var failure: Error?
        l.stateUpdateHandler = { [weak self, weak l] st in
            switch st {
            case .ready:
                if let p = l?.port?.rawValue { self?.setState(.running(port: p)) }
                ready.signal()
            case .failed(let e):
                failure = e
                self?.setState(.failed("\(e)"))
                ready.signal()
            case .cancelled:
                self?.setState(.stopped)
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener = l
        l.start(queue: networkQueue)
        if ready.wait(timeout: .now() + timeout) == .timedOut {
            l.cancel(); listener = nil
            throw RamusNetError.server("listener did not become ready")
        }
        if let f = failure { listener = nil; throw RamusNetError.server("cannot listen on \(configuration.host):\(configuration.port): \(f)") }
        startAutosave()
        if let h = configuration.http {
            let server = RamusHTTPServer(configuration: h, owner: self)
            try server.start()
            http = server
        }
    }

    /// HTTP port while running (nil when disabled).
    public var httpPort: UInt16? { http?.port }

    /// Stops listening, disconnects every client and saves the model (Java light server "stop").
    public func stop() {
        http?.stop()
        http = nil
        autosaveTimer?.cancel()
        autosaveTimer = nil
        listener?.cancel()
        listener = nil
        sessionsLock.lock()
        let all = Array(sessions.values)
        sessions.removeAll()
        sessionsLock.unlock()
        for s in all { s.connection.sendByeAndClose("server stopped") }
        modelQueue.sync {
            for s in all where !s.closed { s.closed = true; s.tearDown() }
            if dirty { saveLocked() }
        }
        try? FileManager.default.removeItem(at: tempBase)
        setState(.stopped)
        onSessionsChange?([])
    }

    /// Saves the model now (on the model queue).
    public func saveNow() throws {
        try modelQueue.sync {
            try store.save()
            dirty = false
        }
    }

    /// Runs `body` with the shared storage on the model queue (server-side tools, HTTP).
    public func withStorage<T>(_ body: (IEngine) throws -> T) rethrows -> T {
        try modelQueue.sync { try body(store.storage) }
    }

    /// Registers a server function callable with `RemoteMethod.callExtension` (runs on the
    /// model queue with the caller's session engine; events it produces are broadcast).
    public func registerExtension(_ name: String, handler: @escaping (ServerCallContext, [WireValue]) throws -> WireValue) {
        extensionsLock.lock(); defer { extensionsLock.unlock() }
        extensions[name] = handler
    }

    func extensionHandler(named name: String) -> ((ServerCallContext, [WireValue]) throws -> WireValue)? {
        extensionsLock.lock(); defer { extensionsLock.unlock() }
        return extensions[name]
    }

    /// Connected sessions (Java `TcpServer.getConnectionsCount` + logins).
    public func sessionInfos() -> [SessionInfo] {
        sessionsLock.lock()
        let all = Array(sessions.values)
        sessionsLock.unlock()
        return all.map(\.info).sorted { $0.sessionId < $1.sessionId }
    }

    /// Disconnects a session (admin "kick").
    public func disconnect(sessionId: Int, reason: String = "disconnected by administrator") {
        sessionsLock.lock()
        let s = sessions[sessionId]
        sessionsLock.unlock()
        s?.connection.sendByeAndClose(reason)
    }

    func sessionDirectory(for id: Int) -> URL {
        let d = tempBase.appendingPathComponent("\(id)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // MARK: saving

    private func startAutosave() {
        guard let interval = configuration.autosaveInterval, interval > 0 else { return }
        let t = DispatchSource.makeTimerSource(queue: modelQueue)
        t.schedule(deadline: .now() + interval, repeating: interval)
        t.setEventHandler { [weak self] in
            guard let self = self, self.dirty else { return }
            self.saveLocked()
        }
        t.resume()
        autosaveTimer = t
    }

    /// Model queue only.
    private func saveLocked() {
        do {
            try store.save()
            dirty = false
        } catch {
            onError?(error)
        }
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        modelQueue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self = self else { return }
            self.saveScheduled = false
            if self.dirty { self.saveLocked() }
        }
    }

    // MARK: connections

    private var loggedInCount: Int {
        sessionsLock.lock(); defer { sessionsLock.unlock() }
        return sessions.values.filter { $0.login != nil }.count
    }

    /// Java `canLogin()`.
    func canLogin() -> Bool {
        guard let max = configuration.maxConnections else { return true }
        return loggedInCount < max
    }

    private func accept(_ c: NWConnection) {
        sessionsLock.lock()
        let id = nextSessionId
        nextSessionId += 1
        sessionsLock.unlock()
        let conn = FramedConnection(connection: c, queue: DispatchQueue(label: "ramus.server.session.\(id)"))
        let session = ServerSession(id: id, connection: conn, server: self)
        sessionsLock.lock()
        sessions[id] = session
        sessionsLock.unlock()
        conn.onFrame = { [weak self, weak session] f in
            guard let self = self, let session = session else { return }
            self.handle(f, session: session)
        }
        conn.onClose = { [weak self, weak session] _ in
            guard let self = self, let session = session else { return }
            self.closed(session)
        }
        conn.start()
        onSessionsChange?(sessionInfos())
    }

    private func closed(_ s: ServerSession) {
        sessionsLock.lock()
        sessions[s.id] = nil
        sessionsLock.unlock()
        modelQueue.async {
            guard !s.closed else { return }
            s.closed = true
            s.tearDown()
        }
        onSessionsChange?(sessionInfos())
    }

    private func handle(_ frame: Frame, session s: ServerSession) {
        switch frame {
        case let .hello(version, minVersion, _):
            guard minVersion <= RamusProtocol.version, version >= RamusProtocol.minimumVersion else {
                s.connection.sendByeAndClose("protocolMismatch \(RamusProtocol.version)")
                return
            }
            s.helloDone = true
            let features: [String: WireValue] = [
                "canUndoRedo": .bool(configuration.canUndoRedo),
                "serverTime": .date(Date()),
                "tls": .bool(configuration.tls != nil),
            ]
            s.send(.welcome(version: min(version, RamusProtocol.version), serverName: configuration.serverName,
                            serverVersion: configuration.serverVersion, features: features))
        case let .request(callId, name, args):
            guard s.helloDone else { s.connection.sendByeAndClose("hello expected"); return }
            guard let method = RemoteMethod(rawValue: name) else {
                respond(s, callId, error: .unsupported("unknown method \(name)"))
                return
            }
            route(method, callId: callId, args: args, session: s)
        case .ping(let n):
            s.send(.pong(n))
        case .bye:
            s.connection.close()
        default:
            s.connection.sendByeAndClose("unexpected frame")
        }
    }

    private func respond(_ s: ServerSession, _ callId: UInt64, error: RamusNetError) {
        s.send(.responseError(callId: callId, code: error.code, message: error.message))
    }

    private func respond(_ s: ServerSession, _ callId: UInt64, _ body: () throws -> WireValue) {
        do {
            s.send(.responseOK(callId: callId, result: try body(), events: []))
        } catch let e as RamusNetError {
            respond(s, callId, error: e)
        } catch {
            respond(s, callId, error: .server("\(error)"))
        }
    }

    private func route(_ method: RemoteMethod, callId: UInt64, args: [WireValue], session s: ServerSession) {
        let reader = ArgReader(args: args, coder: s.coder)
        switch method {
        case .canLogin:
            respond(s, callId) { .bool(canLogin()) }
        case .canUndoRedo:
            respond(s, callId) { .bool(configuration.canUndoRedo) }
        case .closeConnection:
            s.send(.responseOK(callId: callId, result: .null, events: []))
            s.connection.sendByeAndClose("closed by client")
        case .login:
            accountQueue.async { self.login(reader, callId: callId, session: s) }
        default:
            guard s.login != nil else { respond(s, callId, error: .notAuthenticated); return }
            if accountMethods.contains(method) {
                accountQueue.async { self.respond(s, callId) { try self.executeAccountCall(method, reader, session: s) } }
            } else {
                modelQueue.async { self.runModelCall(method, callId: callId, reader: reader, session: s) }
            }
        }
    }

    private func login(_ a: ArgReader, callId: UInt64, session s: ServerSession) {
        guard s.login == nil else { respond(s, callId, error: .invalidArgument("already logged in")); return }
        guard let login = try? a.string(0), let password = try? a.string(1) else {
            respond(s, callId, error: .invalidArgument("login and password expected"))
            return
        }
        guard canLogin() else { respond(s, callId, error: .serverBusy); return }
        guard let user = userStore.authenticate(login: login, password: password) else {
            s.failedLogins += 1
            let tooMany = s.failedLogins >= configuration.maxFailedLogins
            // Slow down guessing.
            accountQueue.asyncAfter(deadline: .now() + 0.25) {
                self.respond(s, callId, error: .authenticationFailed)
                if tooMany { s.connection.sendByeAndClose("too many failed logins") }
            }
            return
        }
        modelQueue.async {
            guard !s.closed else { return }
            s.login = user.login
            do {
                try s.setUpEngine()
                s.send(.responseOK(callId: callId, result: s.coder.encodeUser(user), events: []))
                self.onSessionsChange?(self.sessionInfos())
            } catch {
                s.login = nil
                self.respond(s, callId, error: .server("cannot open session: \(error)"))
            }
        }
    }

    /// Model queue: one engine call (Java `EngineInvockerImpl.invoke` + `TcpServer.processEvents`).
    private func runModelCall(_ method: RemoteMethod, callId: UInt64, reader: ArgReader, session s: ServerSession) {
        guard !s.closed, let collector = s.collector else { respond(s, callId, error: .notConnected); return }
        s.guarded?.resetViolation()
        collector.begin()
        var result: WireValue = .null
        var failure: RamusNetError?
        do {
            result = try executeModelCall(method, reader, session: s)
        } catch let e as RamusNetError {
            failure = e
        } catch {
            failure = .server("\(error)")
        }
        if failure == nil, let v = s.guarded?.violation { failure = v }
        var events = collector.end()
        if let f = failure {
            if case .accessDenied = f { events = [] }
            // Events of a partially executed call still describe real changes: deliver them
            // as a push (the client drains pushes before handling the response).
            if !events.isEmpty { s.send(.events(seq: 0, origin: s.login ?? "", events: events)) }
            respond(s, callId, error: f)
        } else {
            s.send(.responseOK(callId: callId, result: result, events: events))
        }
        if let se = s.sessionEngine, !se.isUserTransactionStarted() { s.log?.applyEventAnyway() }
        if mutatingMethods.contains(method) && (failure == nil || !events.isEmpty) {
            dirty = true
            if method == .commitUserTransaction && configuration.saveOnCommit { scheduleSave() }
        }
        if !events.isEmpty { broadcast(events, from: s) }
    }

    /// Java `TcpServer.processEvents`: forwards a call's events to every other logged-in client.
    private func broadcast(_ events: [WireValue], from origin: ServerSession) {
        sessionsLock.lock()
        let targets = sessions.values.filter { $0 !== origin && $0.login != nil }
        pushSeq += 1
        let seq = pushSeq
        sessionsLock.unlock()
        let frame = Frame.events(seq: seq, origin: origin.login ?? "", events: events)
        for t in targets { t.send(frame) }
    }
}
