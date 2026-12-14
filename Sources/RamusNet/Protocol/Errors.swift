// Part of Ramus for macOS, GPL-3.0.
// Error model of RamusNet. Java surfaced RemoteException/RuntimeException (and usually showed
// a dialog then System.exit); Swift reports typed errors.

import Foundation

/// Every error RamusNet produces, locally or as reported by the server.
public enum RamusNetError: Error, Equatable, CustomStringConvertible {
    /// No connection (never connected, closed, or reconnecting).
    case notConnected
    /// The connection dropped while a call was in flight (Java: "Зв’язок з сервером перервався").
    case connectionLost(String?)
    /// The server did not answer in time.
    case timeout
    /// Server and client speak incompatible protocol versions.
    case protocolMismatch(server: Int, client: Int)
    /// Unparseable frame or value.
    case malformed(String)
    /// Wrong login or password (Java `login` returned -1).
    case authenticationFailed
    /// Connection limit reached (Java `canLogin() == false`, "Server is busy").
    case serverBusy
    /// A call that needs a logged-in session was made before `login`.
    case notAuthenticated
    /// Access rules refused the operation (Java `RuntimeException("Can not ...")`).
    case accessDenied(String)
    /// An admin-only call by a non-admin (Java `CheckableUserFactory` silently ignored it).
    case adminRequired
    /// Unknown user/group/qualifier/... .
    case notFound(String)
    /// Bad argument (e.g. creating an existing user, deleting "admin").
    case invalidArgument(String)
    /// Feature disabled on this server (e.g. undo/redo with `canUndoRedo == false`) or unknown method.
    case unsupported(String)
    /// A value could not be encoded/decoded (missing plugin codec, unknown persistent class...).
    case encoding(String)
    /// TLS setup/verification failure.
    case tls(String)
    /// Storage / server-side failure.
    case server(String)

    public var description: String {
        switch self {
        case .notConnected: return "Not connected to the Ramus server"
        case .connectionLost(let r): return "Connection to the server was lost" + (r.map { ": \($0)" } ?? "")
        case .timeout: return "The server did not respond in time"
        case .protocolMismatch(let s, let c): return "Protocol mismatch (server \(s), client \(c))"
        case .malformed(let m): return "Malformed data: \(m)"
        case .authenticationFailed: return "Wrong login or password"
        case .serverBusy: return "Server is busy"
        case .notAuthenticated: return "Not logged in"
        case .accessDenied(let m): return "Access denied: \(m)"
        case .adminRequired: return "Administrator rights required"
        case .notFound(let m): return "Not found: \(m)"
        case .invalidArgument(let m): return "Invalid argument: \(m)"
        case .unsupported(let m): return "Unsupported: \(m)"
        case .encoding(let m): return "Encoding error: \(m)"
        case .tls(let m): return "TLS error: \(m)"
        case .server(let m): return "Server error: \(m)"
        }
    }

    /// Stable wire code.
    public var code: String {
        switch self {
        case .notConnected: return "notConnected"
        case .connectionLost: return "connectionLost"
        case .timeout: return "timeout"
        case .protocolMismatch: return "protocolMismatch"
        case .malformed: return "malformed"
        case .authenticationFailed: return "authenticationFailed"
        case .serverBusy: return "serverBusy"
        case .notAuthenticated: return "notAuthenticated"
        case .accessDenied: return "accessDenied"
        case .adminRequired: return "adminRequired"
        case .notFound: return "notFound"
        case .invalidArgument: return "invalidArgument"
        case .unsupported: return "unsupported"
        case .encoding: return "encoding"
        case .tls: return "tls"
        case .server: return "server"
        }
    }

    /// Message part sent on the wire.
    public var message: String {
        switch self {
        case .connectionLost(let r): return r ?? ""
        case .protocolMismatch(let s, let c): return "\(s)/\(c)"
        case .malformed(let m), .accessDenied(let m), .notFound(let m), .invalidArgument(let m),
             .unsupported(let m), .encoding(let m), .tls(let m), .server(let m): return m
        default: return ""
        }
    }

    /// Rebuilds an error from its wire form.
    public static func fromWire(code: String, message: String) -> RamusNetError {
        switch code {
        case "notConnected": return .notConnected
        case "connectionLost": return .connectionLost(message.isEmpty ? nil : message)
        case "timeout": return .timeout
        case "protocolMismatch":
            let p = message.split(separator: "/").map { Int($0) ?? 0 }
            return .protocolMismatch(server: p.first ?? 0, client: p.count > 1 ? p[1] : 0)
        case "malformed": return .malformed(message)
        case "authenticationFailed": return .authenticationFailed
        case "serverBusy": return .serverBusy
        case "notAuthenticated": return .notAuthenticated
        case "accessDenied": return .accessDenied(message)
        case "adminRequired": return .adminRequired
        case "notFound": return .notFound(message)
        case "invalidArgument": return .invalidArgument(message)
        case "unsupported": return .unsupported(message)
        case "encoding": return .encoding(message)
        case "tls": return .tls(message)
        default: return .server(message)
        }
    }
}
