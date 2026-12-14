// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: the web-service module — com.ramussoft.http.Backup (download the whole model as
// .rsf), com.ramussoft.navigator.* (read-only model browsing over HTTP) and the light-server
// JNLPServer (port "WebPort", default 8080). JNLP/WebStart launchers and CommandServlet
// (server-side JavaScript execution) are intentionally not ported.

import Foundation
import Network
import CryptoKit
import RamusCore

/// Settings of the optional HTTP endpoints.
public struct RamusHTTPConfiguration {
    /// Bind address (default local only: Basic auth over plain HTTP is not safe on a network).
    public var host: String = "127.0.0.1"
    /// Java light-server `WebPort` default.
    public var port: UInt16 = 8080
    public var tls: RamusTLSConfiguration?

    public init(host: String = "127.0.0.1", port: UInt16 = 8080, tls: RamusTLSConfiguration? = nil) {
        self.host = host
        self.port = port
        self.tls = tls
    }
}

/// Minimal read-only HTTP/1.1 server (GET only, `Connection: close`):
///
/// | Path | Auth | Result |
/// |---|---|---|
/// | `GET /status` | none | JSON: server name/version, protocol, connected sessions count |
/// | `GET /backup.rsf` | admin | the model as `.rsf` (Java `Backup` servlet) |
/// | `GET /log?limit=&qualifier=&element=&attribute=` | user | change log as JSON |
/// | `GET /sessions` | admin | connected sessions as JSON |
/// | `GET /model/qualifiers` | user | `[{id, name, elementCount}]` |
/// | `GET /model/qualifiers/<id>/elements` | user | `[{id, name}]` |
///
/// Authentication: HTTP Basic with a server user's login/password.
final class RamusHTTPServer: @unchecked Sendable {
    let configuration: RamusHTTPConfiguration
    weak var ownerRef: RamusServer?
    private var owner: RamusServer { ownerRef! }
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "ramus.http")
    private let lock = NSLock()
    private var authCache: [String: (user: RamusUser, until: Date)] = [:]
    private(set) var port: UInt16?

    init(configuration: RamusHTTPConfiguration, owner: RamusServer) {
        self.configuration = configuration
        self.ownerRef = owner
    }

    func start() throws {
        let params = try configuration.tls.map { try $0.serverParameters() } ?? plainParameters()
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(configuration.host),
                                                 port: NWEndpoint.Port(rawValue: configuration.port) ?? .any)
        let l = try NWListener(using: params)
        let ready = DispatchSemaphore(value: 0)
        var failure: Error?
        l.stateUpdateHandler = { [weak self, weak l] st in
            switch st {
            case .ready: self?.port = l?.port?.rawValue; ready.signal()
            case .failed(let e): failure = e; ready.signal()
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.start(queue: queue)
        _ = ready.wait(timeout: .now() + 10)
        if let f = failure { l.cancel(); throw RamusNetError.server("HTTP listener: \(f)") }
        listener = l
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: connection handling

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        var buffer = Data()
        func read() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, done, error in
                guard let self = self, self.ownerRef != nil else { c.cancel(); return }
                if let d = data { buffer.append(d) }
                if let range = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: buffer[buffer.startIndex..<range.lowerBound], as: UTF8.self)
                    let response = self.respond(to: head)
                    c.send(content: response, completion: .contentProcessed { _ in c.cancel() })
                } else if buffer.count > 64 * 1024 || done || error != nil {
                    c.cancel()
                } else {
                    read()
                }
            }
        }
        read()
    }

    struct Request {
        var method: String
        var path: String
        var query: [String: String]
        var headers: [String: String]
    }

    static func parse(_ head: String) -> Request? {
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            guard let i = l.firstIndex(of: ":") else { continue }
            headers[l[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
        }
        let comps = URLComponents(string: String(parts[1]))
        var query: [String: String] = [:]
        for q in comps?.queryItems ?? [] { query[q.name] = q.value ?? "" }
        return Request(method: String(parts[0]), path: comps?.path ?? String(parts[1]), query: query, headers: headers)
    }

    private func authenticate(_ r: Request) -> RamusUser? {
        guard let h = r.headers["authorization"], h.lowercased().hasPrefix("basic "),
              let d = Data(base64Encoded: String(h.dropFirst(6))), let s = String(data: d, encoding: .utf8),
              let i = s.firstIndex(of: ":") else { return nil }
        let login = String(s[..<i]), password = String(s[s.index(after: i)...])
        let key = sha256Hex(Data(s.utf8))
        lock.lock()
        if let c = authCache[key], c.until > Date() { lock.unlock(); return owner.userStore.user(login: c.user.login) }
        lock.unlock()
        guard let u = owner.userStore.authenticate(login: login, password: password) else { return nil }
        lock.lock()
        authCache[key] = (u, Date().addingTimeInterval(60))
        lock.unlock()
        return u
    }

    private func respond(to head: String) -> Data {
        guard let r = RamusHTTPServer.parse(head) else { return Self.response(400, text: "Bad Request") }
        guard r.method == "GET" || r.method == "HEAD" else { return Self.response(405, text: "Method Not Allowed") }
        let segments = r.path.split(separator: "/").map(String.init)
        if segments == ["status"] {
            return Self.json([
                "serverName": owner.configuration.serverName,
                "serverVersion": owner.configuration.serverVersion,
                "protocol": Int(RamusProtocol.version),
                "sessions": owner.sessionInfos().filter { $0.login != nil }.count,
            ])
        }
        guard let user = authenticate(r) else {
            return Self.response(401, text: "Unauthorized", extra: ["WWW-Authenticate": "Basic realm=\"Ramus\""])
        }
        switch segments {
        case ["backup.rsf"]:
            guard user.isAdmin else { return Self.response(403, text: "Forbidden") }
            do {
                let data = try owner.modelQueue.sync { try owner.store.exportModel() }
                let f = DateFormatter()
                f.dateFormat = "yyyy-M-d"
                return Self.response(200, body: data, contentType: "application/rsf",
                                     extra: ["Content-Disposition": "attachment; filename=backup-\(f.string(from: Date())).rsf"])
            } catch {
                return Self.response(500, text: "Backup failed: \(error)")
            }
        case ["sessions"]:
            guard user.isAdmin else { return Self.response(403, text: "Forbidden") }
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            return Self.response(200, body: (try? enc.encode(owner.sessionInfos())) ?? Data("[]".utf8), contentType: "application/json")
        case ["log"]:
            let limit = min(Int(r.query["limit"] ?? "") ?? 150, 10_000)
            var keys: [String] = [], values: [Int?] = []
            for (k, col) in [("qualifier", "qualifier_id"), ("element", "element_id"), ("attribute", "attribute_id")] {
                if let v = r.query[k], let i = Int(v) { keys.append(col); values.append(i) }
            }
            let events = keys.isEmpty ? owner.changeLog.events(limit: limit) : owner.changeLog.events(keys: keys, values: values, limit: limit)
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            return Self.response(200, body: (try? enc.encode(events)) ?? Data("[]".utf8), contentType: "application/json")
        case ["model", "qualifiers"]:
            let list: [[String: Any]] = owner.withStorage { s in
                s.qualifiers().map { ["id": $0.id, "name": $0.name, "elementCount": s.elementCount(qualifierId: $0.id)] }
            }
            return Self.json(list)
        default:
            if segments.count == 4, segments[0] == "model", segments[1] == "qualifiers", segments[3] == "elements",
               let qid = Int(segments[2]) {
                let list: [[String: Any]]? = owner.withStorage { s in
                    guard s.qualifier(withId: qid) != nil else { return nil }
                    return s.elements(qualifierId: qid).map { ["id": $0.id, "name": $0.name] }
                }
                guard let l = list else { return Self.response(404, text: "Not Found") }
                return Self.json(l)
            }
            return Self.response(404, text: "Not Found")
        }
    }

    // MARK: response helpers

    static func json(_ object: Any) -> Data {
        let body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("null".utf8)
        return response(200, body: body, contentType: "application/json")
    }

    static func response(_ status: Int, text: String, extra: [String: String] = [:]) -> Data {
        response(status, body: Data((text + "\n").utf8), contentType: "text/plain; charset=utf-8", extra: extra)
    }

    static func response(_ status: Int, body: Data, contentType: String, extra: [String: String] = [:]) -> Data {
        let reason: [Int: String] = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                                     404: "Not Found", 405: "Method Not Allowed", 500: "Internal Server Error"]
        var head = "HTTP/1.1 \(status) \(reason[status] ?? "Status")\r\n"
        head += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        head += "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n"
        for (k, v) in extra { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        return Data(head.utf8) + body
    }
}
