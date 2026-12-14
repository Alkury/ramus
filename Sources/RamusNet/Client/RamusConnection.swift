// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.client.TcpClientConnection (blocking call/result over one socket,
// reader thread dispatching results and asynchronous event holders).

import Foundation
import Network

/// Low-level client connection: HELLO handshake, blocking request/response, push inbox.
///
/// `call` blocks the calling thread (the engine API is synchronous, as in Java); never call it
/// on `queue`. One call is in flight at a time (Java `callLock`).
public final class RamusConnection: @unchecked Sendable {
    public enum State: Equatable { case idle, connecting, connected, closed }

    public struct CallResult {
        public let result: WireValue
        public let events: [WireValue]
        /// Pushes that arrived before this response (drain them first to keep event order).
        public let pushMark: UInt64
    }

    public struct Push {
        public let index: UInt64
        public let origin: String
        public let events: [WireValue]
    }

    public let host: String
    public let port: UInt16
    public let tls: RamusTLSConfiguration?
    public let clientName: String
    /// Per-call timeout.
    public var callTimeout: TimeInterval
    public let queue = DispatchQueue(label: "ramus.client.connection")

    private var framed: FramedConnection?
    private let lock = NSLock()
    private let callLock = NSLock()
    private var _state: State = .idle
    private var nextCallId: UInt64 = 1
    private var pending: (id: UInt64, sem: DispatchSemaphore, result: Result<CallResult, RamusNetError>?)?
    private var welcome: (sem: DispatchSemaphore, result: Result<[String: WireValue], RamusNetError>?)?
    private var inbox: [Push] = []
    private var pushCounter: UInt64 = 0
    private var closedByUser = false

    /// Server name/version/features from WELCOME.
    public private(set) var serverName = ""
    public private(set) var serverVersion = ""
    public private(set) var features: [String: WireValue] = [:]

    /// Called on `queue` whenever a push arrives.
    public var onPush: (() -> Void)?
    /// Called on `queue` when the connection ends. `byUser` is true after `close()`.
    public var onClose: ((_ error: RamusNetError?, _ byUser: Bool) -> Void)?

    public init(host: String, port: UInt16 = RamusProtocol.defaultPort, tls: RamusTLSConfiguration? = nil,
                clientName: String = "Ramus for macOS", callTimeout: TimeInterval = 60) {
        self.host = host
        self.port = port
        self.tls = tls
        self.clientName = clientName
        self.callTimeout = callTimeout
    }

    public var state: State { lock.lock(); defer { lock.unlock() }; return _state }

    /// Connects and performs the HELLO/WELCOME handshake (blocking).
    public func open(timeout: TimeInterval = 15) throws {
        lock.lock()
        guard _state == .idle else { lock.unlock(); throw RamusNetError.invalidArgument("connection already used") }
        _state = .connecting
        let sem = DispatchSemaphore(value: 0)
        welcome = (sem, nil)
        lock.unlock()

        let params = tls.map { $0.clientParameters(queue: queue) } ?? plainParameters()
        guard let p = NWEndpoint.Port(rawValue: port) else { throw RamusNetError.invalidArgument("port \(port)") }
        let nw = NWConnection(host: NWEndpoint.Host(host), port: p, using: params)
        let f = FramedConnection(connection: nw, queue: queue)
        framed = f
        f.onReady = { [weak self, weak f] in
            f?.send(.hello(version: RamusProtocol.version, minVersion: RamusProtocol.minimumVersion,
                           clientName: self?.clientName ?? ""))
        }
        f.onFrame = { [weak self] frame in self?.received(frame) }
        f.onClose = { [weak self] e in self?.ended(e) }
        f.start()

        if sem.wait(timeout: .now() + timeout) == .timedOut {
            f.close()
            lock.lock(); _state = .closed; lock.unlock()
            throw RamusNetError.timeout
        }
        lock.lock()
        let r = welcome?.result
        welcome = nil
        lock.unlock()
        switch r {
        case .success(let feats):
            features = feats
        case .failure(let e):
            f.close()
            throw e
        case nil:
            throw RamusNetError.connectionLost(nil)
        }
    }

    /// Orderly close (sends BYE).
    public func close() {
        lock.lock()
        closedByUser = true
        let f = framed
        lock.unlock()
        f?.sendByeAndClose("client closed")
    }

    /// Blocking RPC.
    public func call(_ method: RemoteMethod, _ args: [WireValue] = []) throws -> CallResult {
        try call(name: method.rawValue, args)
    }

    public func call(name: String, _ args: [WireValue]) throws -> CallResult {
        dispatchPrecondition(condition: .notOnQueue(queue))
        callLock.lock(); defer { callLock.unlock() }
        lock.lock()
        guard _state == .connected, let f = framed else { lock.unlock(); throw RamusNetError.notConnected }
        let id = nextCallId
        nextCallId += 1
        let sem = DispatchSemaphore(value: 0)
        pending = (id, sem, nil)
        lock.unlock()

        f.send(.request(callId: id, method: name, args: args))
        let timedOut = sem.wait(timeout: .now() + callTimeout) == .timedOut
        lock.lock()
        let r = pending?.id == id ? pending?.result : nil
        pending = nil
        lock.unlock()
        if timedOut && r == nil { throw RamusNetError.timeout }
        switch r {
        case .success(let v): return v
        case .failure(let e): throw e
        case nil: throw RamusNetError.connectionLost(nil)
        }
    }

    /// Removes and returns queued pushes with `index <= mark` (all when nil).
    public func takePushes(upTo mark: UInt64? = nil) -> [Push] {
        lock.lock(); defer { lock.unlock() }
        guard let m = mark else { defer { inbox.removeAll() }; return inbox }
        let n = inbox.prefix { $0.index <= m }.count
        let out = Array(inbox.prefix(n))
        inbox.removeFirst(n)
        return out
    }

    public var pendingPushCount: Int { lock.lock(); defer { lock.unlock() }; return inbox.count }

    // MARK: receiving (on `queue`)

    private func received(_ frame: Frame) {
        switch frame {
        case let .welcome(version, name, sv, feats):
            serverName = name
            serverVersion = sv
            lock.lock()
            if version < RamusProtocol.minimumVersion || version > RamusProtocol.version {
                welcome?.result = .failure(.protocolMismatch(server: Int(version), client: Int(RamusProtocol.version)))
            } else {
                _state = .connected
                welcome?.result = .success(feats)
            }
            let s = welcome?.sem
            lock.unlock()
            s?.signal()
        case let .responseOK(id, result, events):
            lock.lock()
            if pending?.id == id {
                pending?.result = .success(CallResult(result: result, events: events, pushMark: pushCounter))
                let s = pending?.sem
                lock.unlock()
                s?.signal()
            } else {
                lock.unlock()
            }
        case let .responseError(id, code, message):
            lock.lock()
            if pending?.id == id {
                pending?.result = .failure(RamusNetError.fromWire(code: code, message: message))
                let s = pending?.sem
                lock.unlock()
                s?.signal()
            } else {
                lock.unlock()
            }
        case let .events(_, origin, events):
            lock.lock()
            pushCounter += 1
            inbox.append(Push(index: pushCounter, origin: origin, events: events))
            lock.unlock()
            onPush?()
        case .ping(let n):
            framed?.send(.pong(n))
        case .pong:
            break
        case .bye(let reason):
            if reason.hasPrefix("protocolMismatch") {
                let v = Int(reason.split(separator: " ").last ?? "") ?? 0
                fail(.protocolMismatch(server: v, client: Int(RamusProtocol.version)))
            } else {
                fail(.connectionLost(reason))
            }
            framed?.close()
        default:
            break
        }
    }

    private func fail(_ e: RamusNetError) {
        lock.lock()
        if welcome != nil && welcome?.result == nil { welcome?.result = .failure(e) }
        let ws = welcome?.sem
        if pending != nil && pending?.result == nil { pending?.result = .failure(e) }
        let ps = pending?.sem
        lock.unlock()
        ws?.signal()
        ps?.signal()
    }

    private func ended(_ error: Error?) {
        let e: RamusNetError = error.map { .connectionLost("\($0)") } ?? .connectionLost(nil)
        fail(e)
        lock.lock()
        let wasOpen = _state != .closed
        _state = .closed
        let byUser = closedByUser
        lock.unlock()
        if wasOpen { onClose?(byUser ? nil : e, byUser) }
    }
}
