// Part of Ramus for macOS, GPL-3.0.
// Frame transport over Network.framework (replaces Java's Socket + ObjectInput/OutputStream in
// com.ramussoft.server.TcpServerConnection / com.ramussoft.client.TcpClientConnection).

import Foundation
import Network
import Security

/// TLS settings shared by server and client.
public struct RamusTLSConfiguration {
    /// Server identity (certificate + private key). Required on the server for TLS.
    public var identity: SecIdentity?
    /// Client: SHA-256 fingerprints (lowercase hex, no separators) of accepted server leaf
    /// certificates. Empty = system trust evaluation (normal CA validation).
    public var pinnedCertificateSHA256: [String]
    /// Client: skip all certificate checks (development only).
    public var allowUntrusted: Bool

    public init(identity: SecIdentity? = nil, pinnedCertificateSHA256: [String] = [], allowUntrusted: Bool = false) {
        self.identity = identity
        self.pinnedCertificateSHA256 = pinnedCertificateSHA256.map { $0.lowercased().replacingOccurrences(of: ":", with: "") }
        self.allowUntrusted = allowUntrusted
    }

    /// Loads an identity from PKCS#12 data (e.g. a `.p12` exported from Keychain Access).
    public static func identity(pkcs12 data: Data, passphrase: String) throws -> SecIdentity {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: passphrase] as CFDictionary, &items)
        guard status == errSecSuccess, let arr = items as? [[String: Any]], let first = arr.first,
              let id = first[kSecImportItemIdentity as String] else {
            throw RamusNetError.tls("PKCS#12 import failed (\(status))")
        }
        return id as! SecIdentity
    }

    func serverParameters() throws -> NWParameters {
        guard let identity = identity, let secId = sec_identity_create(identity) else {
            throw RamusNetError.tls("server TLS needs an identity")
        }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secId)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        return NWParameters(tls: tls, tcp: RamusTLSConfiguration.tcpOptions())
    }

    func clientParameters(queue: DispatchQueue) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let opts = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
        let pins = pinnedCertificateSHA256
        let untrusted = allowUntrusted
        if untrusted || !pins.isEmpty {
            sec_protocol_options_set_verify_block(opts, { _, trustRef, complete in
                if untrusted { complete(true); return }
                let trust = sec_trust_copy_ref(trustRef).takeRetainedValue()
                guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
                    complete(false); return
                }
                let der = SecCertificateCopyData(leaf) as Data
                complete(pins.contains(sha256Hex(der)))
            }, queue)
        }
        return NWParameters(tls: tls, tcp: RamusTLSConfiguration.tcpOptions())
    }

    static func tcpOptions() -> NWProtocolTCP.Options {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        return tcp
    }
}

/// Plain TCP parameters with the same TCP options as TLS ones.
func plainParameters() -> NWParameters {
    NWParameters(tls: nil, tcp: RamusTLSConfiguration.tcpOptions())
}

/// One framed, bidirectional connection. Callbacks run on `queue`.
public final class FramedConnection: @unchecked Sendable {
    public enum State: Equatable { case setup, ready, closed }

    public let connection: NWConnection
    public let queue: DispatchQueue
    private var parser = FrameParser()
    private let lock = NSLock()
    private var _state: State = .setup
    private var closeReported = false

    /// Called for every received frame.
    public var onFrame: ((Frame) -> Void)?
    /// Called once when the connection becomes usable.
    public var onReady: (() -> Void)?
    /// Called once when the connection is closed or failed (nil error = orderly close).
    public var onClose: ((Error?) -> Void)?

    public init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    public var state: State { lock.lock(); defer { lock.unlock() }; return _state }

    /// Human-readable remote endpoint.
    public var remoteDescription: String {
        switch connection.endpoint {
        case .hostPort(let h, let p): return "\(h):\(p)"
        default: return "\(connection.endpoint)"
        }
    }

    public func start() {
        connection.stateUpdateHandler = { [weak self] st in
            guard let self = self else { return }
            switch st {
            case .ready:
                self.lock.lock(); self._state = .ready; self.lock.unlock()
                self.onReady?()
                self.receive()
            case .failed(let e):
                self.finish(e)
            case .waiting(let e):
                // Connection refused etc. — treat as failure (no automatic retry here).
                self.finish(e)
            case .cancelled:
                self.finish(nil)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                do {
                    for f in try self.parser.append(data) { self.onFrame?(f) }
                } catch {
                    self.close(error: error)
                    return
                }
            }
            if let error = error { self.finish(error); return }
            if isComplete { self.finish(nil); return }
            if self.state == .ready { self.receive() }
        }
    }

    /// Sends a frame (thread-safe; order of calls is preserved).
    public func send(_ frame: Frame, completion: ((Error?) -> Void)? = nil) {
        guard state != .closed else { completion?(RamusNetError.notConnected); return }
        connection.send(content: frame.encoded(), completion: .contentProcessed { e in completion?(e) })
    }

    /// Closes the connection; `onClose` is reported once.
    public func close(error: Error? = nil) {
        lock.lock()
        let wasClosed = _state == .closed
        _state = .closed
        lock.unlock()
        if !wasClosed { connection.cancel() }
        if let e = error { finish(e) }
    }

    /// Sends BYE and closes after it was flushed.
    public func sendByeAndClose(_ reason: String) {
        guard state != .closed else { return }
        send(.bye(reason)) { [weak self] _ in self?.close() }
    }

    private func finish(_ error: Error?) {
        lock.lock()
        _state = .closed
        let report = !closeReported
        closeReported = true
        lock.unlock()
        connection.cancel()
        if report { onClose?(error) }
    }
}

import CryptoKit

func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
