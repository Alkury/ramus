// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: the light-server module — com.ramussoft.gui.server.{Manager (tray menu: Start,
// Stop, Restart, Preferences, Exit), Preferences (base location, web port, CanUndoRedo,
// Autostart), Main (headless: runs the TCP server until "stop" is read from stdin)}.

import Foundation
import RamusCore

/// Persistent light-server settings (Java `conf/ramus-database.conf` written by `Preferences`).
public struct LightServerPreferences: Codable, Equatable {
    /// Java "Base location": directory holding the model, users, log and session journals.
    public var baseDirectory: String
    /// Model file inside `baseDirectory`.
    public var modelFileName: String = "model.rsf"
    public var host: String = "0.0.0.0"
    public var port: UInt16 = RamusProtocol.defaultPort
    /// Java "WebPort" (default 8080); nil disables the HTTP endpoints.
    public var webPort: UInt16?
    public var webHost: String = "127.0.0.1"
    /// Java "CanUndoRedo".
    public var canUndoRedo: Bool = true
    /// Java "Autostart": start the server when the app (or the controller) launches.
    public var autostart: Bool = false
    public var maxConnections: Int?
    /// Optional PKCS#12 identity enabling TLS (passphrase supplied at start, never stored).
    public var tlsPKCS12Path: String?
    public var autosaveInterval: TimeInterval = 60

    public init(baseDirectory: String) { self.baseDirectory = baseDirectory }

    /// `~/Library/Application Support/Ramus/Server`.
    public static var defaultBaseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ramus/Server", isDirectory: true)
    }

    /// `<default base>/conf/ramus-server.json` (Java `conf/ramus-database.conf`).
    public static var defaultURL: URL {
        defaultBaseDirectory.appendingPathComponent("conf/ramus-server.json")
    }

    public static func load(from url: URL = defaultURL) -> LightServerPreferences? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LightServerPreferences.self, from: d)
    }

    public func save(to url: URL = LightServerPreferences.defaultURL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: url, options: .atomic)
    }

    public var baseURL: URL { URL(fileURLWithPath: (baseDirectory as NSString).expandingTildeInPath, isDirectory: true) }
    public var modelURL: URL { baseURL.appendingPathComponent(modelFileName) }
}

/// Embeddable start/stop/restart controller (Java tray `Manager`). Thread-safe.
public final class RamusLightServer: @unchecked Sendable {
    public enum Status: Equatable { case stopped, running(port: UInt16, httpPort: UInt16?), failed(String) }

    public private(set) var preferences: LightServerPreferences
    /// Builds the model store (default: `RSFModelStore` on `preferences.modelURL`).
    public var storeFactory: (LightServerPreferences) throws -> ServerModelStore
    /// Initial admin password for a fresh base (nil: random, see `generatedAdminPassword`).
    public var initialAdminPassword: String?
    /// PKCS#12 passphrase when `preferences.tlsPKCS12Path` is set.
    public var tlsPassphrase: String?
    public var passwordIterations = PasswordHasher.defaultIterations
    public private(set) var server: RamusServer?
    public private(set) var generatedAdminPassword: String?
    public var onStatusChange: ((Status) -> Void)?
    private let lock = NSRecursiveLock()
    private var _status: Status = .stopped

    public init(preferences: LightServerPreferences,
                storeFactory: ((LightServerPreferences) throws -> ServerModelStore)? = nil) {
        self.preferences = preferences
        self.storeFactory = storeFactory ?? { p in
            try FileManager.default.createDirectory(at: p.baseURL, withIntermediateDirectories: true)
            return try RSFModelStore(fileURL: p.modelURL, sessionsDirectory: p.baseURL.appendingPathComponent("sessions"))
        }
    }

    public var status: Status { lock.lock(); defer { lock.unlock() }; return _status }

    private func set(_ s: Status) {
        lock.lock(); _status = s; lock.unlock()
        onStatusChange?(s)
    }

    /// Java Preferences dialog OK (takes effect on the next start/restart).
    public func update(preferences p: LightServerPreferences) {
        lock.lock(); preferences = p; lock.unlock()
    }

    /// Java "Start".
    public func start() throws {
        lock.lock(); defer { lock.unlock() }
        guard server == nil else { return }
        let p = preferences
        do {
            var cfg = RamusServerConfiguration()
            cfg.host = p.host
            cfg.port = p.port
            cfg.canUndoRedo = p.canUndoRedo
            cfg.maxConnections = p.maxConnections
            cfg.baseDirectory = p.baseURL
            cfg.initialAdminPassword = initialAdminPassword
            cfg.passwordIterations = passwordIterations
            cfg.autosaveInterval = p.autosaveInterval
            if let path = p.tlsPKCS12Path {
                let id = try RamusTLSConfiguration.identity(pkcs12: try Data(contentsOf: URL(fileURLWithPath: path)),
                                                            passphrase: tlsPassphrase ?? "")
                cfg.tls = RamusTLSConfiguration(identity: id)
            }
            if let wp = p.webPort { cfg.http = RamusHTTPConfiguration(host: p.webHost, port: wp, tls: cfg.tls) }
            let s = try RamusServer(configuration: cfg, store: try storeFactory(p))
            try s.start()
            server = s
            if let g = s.generatedAdminPassword { generatedAdminPassword = g }
            set(.running(port: s.port ?? p.port, httpPort: s.httpPort))
        } catch {
            set(.failed("\(error)"))
            throw error
        }
    }

    /// Java "Stop": disconnects clients, saves and closes the model.
    public func stop() {
        lock.lock(); defer { lock.unlock() }
        guard let s = server else { return }
        s.stop()
        try? s.store.close()
        server = nil
        set(.stopped)
    }

    /// Java "Restart".
    public func restart() throws {
        stop()
        try start()
    }
}

/// Headless server entry point for a CLI target (Java `com.ramussoft.gui.server.Main`).
///
/// ```
/// ramus-server [--base DIR] [--model FILE] [--host H] [--port N] [--web-port N]
///              [--no-undo] [--max-connections N] [--tls-p12 FILE]
/// env: RAMUS_ADMIN_PASSWORD (first start), RAMUS_TLS_PASSPHRASE
/// ```
/// Runs until "stop" is read from stdin or SIGINT/SIGTERM; returns the exit code.
public enum RamusServerCommandLine {
    public static func run(arguments: [String], storeFactory: ((LightServerPreferences) throws -> ServerModelStore)? = nil) -> Int32 {
        var prefs = LightServerPreferences.load() ?? LightServerPreferences(baseDirectory: LightServerPreferences.defaultBaseDirectory.path)
        var it = arguments.dropFirst().makeIterator()
        while let a = it.next() {
            func value() -> String? { it.next() }
            switch a {
            case "--base": if let v = value() { prefs.baseDirectory = v }
            case "--model": if let v = value() { prefs.modelFileName = v }
            case "--host": if let v = value() { prefs.host = v }
            case "--port": if let v = value(), let p = UInt16(v) { prefs.port = p }
            case "--web-port": if let v = value(), let p = UInt16(v) { prefs.webPort = p }
            case "--no-undo": prefs.canUndoRedo = false
            case "--max-connections": if let v = value() { prefs.maxConnections = Int(v) }
            case "--tls-p12": prefs.tlsPKCS12Path = value()
            case "-h", "--help":
                print("usage: ramus-server [--base DIR] [--model FILE] [--host H] [--port N] [--web-port N] [--no-undo] [--max-connections N] [--tls-p12 FILE]")
                return 0
            default:
                FileHandle.standardError.write(Data("unknown option \(a)\n".utf8))
                return 2
            }
        }
        let env = ProcessInfo.processInfo.environment
        let controller = RamusLightServer(preferences: prefs, storeFactory: storeFactory)
        controller.initialAdminPassword = env["RAMUS_ADMIN_PASSWORD"]
        controller.tlsPassphrase = env["RAMUS_TLS_PASSPHRASE"]
        do {
            try controller.start()
        } catch {
            FileHandle.standardError.write(Data("Ramus Server failed to start: \(error)\n".utf8))
            return 1
        }
        if case .running(let port, let http) = controller.status {
            print("Ramus Server ready on \(prefs.host):\(port)" + (http.map { ", HTTP on \(prefs.webHost):\($0)" } ?? ""))
        }
        if let pw = controller.generatedAdminPassword {
            print("Created user 'admin' with password: \(pw)  (change it after the first login)")
        }
        let done = DispatchSemaphore(value: 0)
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sources = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            s.setEventHandler { done.signal() }
            s.resume()
            return s
        }
        Thread.detachNewThread {
            // Like Java: "stop" stops; EOF on stdin (daemon) keeps running until a signal.
            while let line = readLine() {
                if line.hasPrefix("stop") { done.signal(); return }
            }
        }
        done.wait()
        print("Server stop")
        controller.stop()
        sources.forEach { $0.cancel() }
        return 0
    }
}
