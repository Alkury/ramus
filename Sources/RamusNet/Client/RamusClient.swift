// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.client.TcpLightClient (connect, canLogin check, login dialog
// service, proxies for AccessRules/UserProvider/UserFactory, engine = CachedEngine over the
// TcpClientEngine proxy, plugins initialized with it) — without the Swing parts.

import Foundation
import RamusCore

/// A logged-in multi-user session: the engine to hand to the UI and the account/admin API.
///
/// ```swift
/// let client = try RamusClient.connect(.init(host: "server.local"), login: "ann", password: pw,
///                                      pluginFactory: PluginFactory(providers: PluginRegistry.providers))
/// let engine = client.engine          // Engine & Journaled & Cached, use on the main thread
/// let rules = client.accessRules      // AccessRules of the user
/// ```
public final class RamusClient: @unchecked Sendable {
    public struct Options {
        public var host: String
        public var port: UInt16 = RamusProtocol.defaultPort
        public var tls: RamusTLSConfiguration?
        public var clientName = "Ramus for macOS"
        public var connectTimeout: TimeInterval = 15
        public var callTimeout: TimeInterval = 60
        public var eventDelivery: RemoteEventDelivery = .mainQueue
        /// Reconnect (and log in again) automatically when the connection drops.
        public var autoReconnect = true
        public var maxReconnectAttempts = 10
        /// Call `Plugin.initialize(engine:accessRules:)` on the client plugins (Java did).
        public var initializePlugins = true

        public init(host: String, port: UInt16 = RamusProtocol.defaultPort, tls: RamusTLSConfiguration? = nil) {
            self.host = host
            self.port = port
            self.tls = tls
        }
    }

    public enum ConnectionState: Equatable { case connected, reconnecting(attempt: Int), disconnected(RamusNetError?) }

    public let options: Options
    public let pluginFactory: PluginFactory
    public let remoteEngine: RemoteEngine
    /// The engine for the application (Java: the `CachedEngine` proxy).
    public let engine: ClientCachedEngine
    public let accessRules: RemoteAccessRules
    public let admin: AdminClient
    public private(set) var user: RamusUser
    /// Java `canUndoRedo()` — show undo/redo only when true.
    public private(set) var canUndoRedo: Bool
    public var serverName: String { remoteEngine.connection.serverName }

    private let login: String
    private var password: String
    private let stateLock = NSLock()
    private var _state: ConnectionState = .connected
    private var closing = false

    /// State changes, delivered like engine events (see `Options.eventDelivery`).
    public var onStateChange: ((ConnectionState) -> Void)?
    /// After a successful automatic reconnect: the cache was cleared; refresh all views
    /// (Java `FULL_REFRESH`).
    public var onReconnected: (() -> Void)?

    public var state: ConnectionState { stateLock.lock(); defer { stateLock.unlock() }; return _state }

    /// Java pre-login check (`canLogin`): connects, asks, disconnects.
    public static func probe(_ options: Options) throws -> (canLogin: Bool, serverName: String, canUndoRedo: Bool) {
        let c = RamusConnection(host: options.host, port: options.port, tls: options.tls, clientName: options.clientName,
                                callTimeout: options.callTimeout)
        try c.open(timeout: options.connectTimeout)
        defer { c.close() }
        let can = try c.call(.canLogin).result.boolValue ?? false
        let undo = try c.call(.canUndoRedo).result.boolValue ?? false
        return (can, c.serverName, undo)
    }

    /// Connects and logs in. Throws `authenticationFailed`, `serverBusy`, `protocolMismatch`,
    /// `connectionLost`, `timeout`, `tls(...)`.
    public static func connect(_ options: Options, login: String, password: String,
                               pluginFactory: PluginFactory) throws -> RamusClient {
        let (conn, user) = try openSession(options, login: login, password: password)
        return RamusClient(options: options, connection: conn, user: user, login: login, password: password,
                           pluginFactory: pluginFactory)
    }

    private static func openSession(_ options: Options, login: String, password: String) throws -> (RamusConnection, RamusUser) {
        let conn = RamusConnection(host: options.host, port: options.port, tls: options.tls, clientName: options.clientName,
                                   callTimeout: options.callTimeout)
        try conn.open(timeout: options.connectTimeout)
        do {
            let r = try conn.call(.login, [.string(login), .string(password)])
            let user = try WireCoder().decodeUser(r.result)
            return (conn, user)
        } catch {
            conn.close()
            throw error
        }
    }

    private init(options: Options, connection: RamusConnection, user: RamusUser, login: String, password: String,
                 pluginFactory: PluginFactory) {
        self.options = options
        self.pluginFactory = pluginFactory
        self.user = user
        self.login = login
        self.password = password
        self.canUndoRedo = connection.features["canUndoRedo"]?.boolValue ?? false
        remoteEngine = RemoteEngine(connection: connection, pluginFactory: pluginFactory, eventDelivery: options.eventDelivery)
        engine = ClientCachedEngine(source: remoteEngine)
        accessRules = RemoteAccessRules(engine: remoteEngine)
        admin = AdminClient(engine: remoteEngine)
        remoteEngine.afterEvents = { [weak accessRules] in accessRules?.invalidate() }
        watch(connection)
        if options.initializePlugins {
            for p in pluginFactory.plugins { p.initialize(engine: engine, accessRules: accessRules) }
        }
    }

    /// Logs out and closes the connection (Java `closeConnection`).
    public func close() {
        stateLock.lock(); closing = true; stateLock.unlock()
        remoteEngine.connection.close()
        setState(.disconnected(nil))
    }

    /// Reconnects now (blocking) and logs in again; clears the cache.
    public func reconnect() throws {
        let (conn, u) = try RamusClient.openSession(options, login: login, password: password)
        remoteEngine.replaceConnection(conn)
        user = u
        canUndoRedo = conn.features["canUndoRedo"]?.boolValue ?? false
        watch(conn)
        engine.clearCache()
        accessRules.invalidate()
        setState(.connected)
    }

    /// Call after a successful `admin.changePassword` so automatic reconnects keep working.
    public func passwordChanged(to newPassword: String) { password = newPassword }

    private func watch(_ c: RamusConnection) {
        c.onClose = { [weak self] error, byUser in
            guard let self = self, !byUser else { return }
            self.stateLock.lock()
            let closing = self.closing
            self.stateLock.unlock()
            if closing { return }
            if self.options.autoReconnect, error != .authenticationFailed {
                DispatchQueue.global().async { self.reconnectLoop() }
            } else {
                self.setState(.disconnected(error))
            }
        }
    }

    private func reconnectLoop() {
        var delay: TimeInterval = 0.5
        for attempt in 1...max(1, options.maxReconnectAttempts) {
            stateLock.lock(); let closing = self.closing; stateLock.unlock()
            if closing { return }
            setState(.reconnecting(attempt: attempt))
            Thread.sleep(forTimeInterval: delay)
            do {
                let (conn, u) = try RamusClient.openSession(options, login: login, password: password)
                deliver {
                    self.remoteEngine.replaceConnection(conn)
                    self.user = u
                    self.watch(conn)
                    self.engine.clearCache()
                    self.accessRules.invalidate()
                    self.setState(.connected)
                    self.onReconnected?()
                }
                return
            } catch RamusNetError.authenticationFailed {
                setState(.disconnected(.authenticationFailed))
                return
            } catch {
                delay = min(delay * 2, 30)
            }
        }
        setState(.disconnected(.connectionLost("reconnect failed")))
    }

    private func deliver(_ body: @escaping () -> Void) {
        switch options.eventDelivery {
        case .mainQueue: DispatchQueue.main.async(execute: body)
        case .queue(let q): q.async(execute: body)
        case .manual: body()
        }
    }

    private func setState(_ s: ConnectionState) {
        stateLock.lock()
        let changed = _state != s
        _state = s
        stateLock.unlock()
        if changed { onStateChange?(s) }
    }
}
