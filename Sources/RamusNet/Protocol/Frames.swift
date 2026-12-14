// Part of Ramus for macOS, GPL-3.0.
// RamusNet protocol, version 1 — framing and message layout.
//
// Transport: one TCP connection per client (optionally TLS, via Network.framework). Default
// port 38617 (Java `net.common.Metadata.TCP_PORT`). All integers big-endian; values use the
// `WireValue` binary encoding (Wire/WireValue.swift).
//
//   frame    := length:u32  type:u8  payload        (length counts type + payload; max 64 MiB)
//
//   HELLO    (1, C->S) := magic "RAMUSNET" (8 bytes)  version:u16  minVersion:u16  clientName:string
//   WELCOME  (2, S->C) := version:u16  serverName:string  serverVersion:string  features:value(map)
//   REQUEST  (3, C->S) := callId:varuint  method:string  args:value(array)
//   RESPONSE (4, S->C) := callId:varuint  status:u8
//                           status 0: result:value  events:value(array of event)
//                           status 1: code:string  message:string
//   EVENTS   (5, S->C) := seq:varuint  originLogin:string  events:value(array of event)
//   PING     (6, both) := nonce:varuint        PONG (7) := nonce:varuint
//   BYE      (8, both) := reason:string
//
// Session flow: client sends HELLO; server answers WELCOME (or BYE "protocolMismatch").
// Then REQUESTs (one outstanding call per connection, like Java's TcpClientConnection; the
// server executes calls of all sessions on one serial model queue). Events produced by a call
// come back in its RESPONSE (applied synchronously by the caller, Java `callEvent(holder, true)`)
// and are pushed to every *other* session as an EVENTS frame (Java `TcpServer.processEvents`).
// Method names and argument layouts: Protocol/Methods.swift. Event layout: Protocol/Events.swift.

import Foundation

public enum RamusProtocol {
    /// Current protocol version.
    public static let version: UInt16 = 1
    /// Oldest version this build still accepts.
    public static let minimumVersion: UInt16 = 1
    /// Java `net.common.Metadata.TCP_PORT`.
    public static let defaultPort: UInt16 = 38617
    public static let magic = Data("RAMUSNET".utf8)
    /// Hard limit for one frame (hostile peers can't make us allocate more).
    public static let maxFrameLength = 64 * 1024 * 1024
}

public enum FrameType: UInt8 {
    case hello = 1, welcome, request, response, events, ping, pong, bye
}

/// A decoded protocol frame.
public enum Frame: Equatable {
    case hello(version: UInt16, minVersion: UInt16, clientName: String)
    case welcome(version: UInt16, serverName: String, serverVersion: String, features: [String: WireValue])
    case request(callId: UInt64, method: String, args: [WireValue])
    case responseOK(callId: UInt64, result: WireValue, events: [WireValue])
    case responseError(callId: UInt64, code: String, message: String)
    case events(seq: UInt64, origin: String, events: [WireValue])
    case ping(UInt64)
    case pong(UInt64)
    case bye(String)

    /// Full frame bytes including the length prefix.
    public func encoded() -> Data {
        switch self {
        case let .hello(v, minV, name):
            var body = WireWriter()
            body.writeUInt16(v); body.writeUInt16(minV); body.writeString(name)
            return Frame.raw(.hello, RamusProtocol.magic + body.data).data
        case let .welcome(v, name, sv, features):
            var b = WireWriter()
            b.writeUInt16(v); b.writeString(name); b.writeString(sv); b.write(.map(features))
            return Frame.raw(.welcome, b.data).data
        case let .request(id, method, args):
            var b = WireWriter()
            b.writeVarUInt(id); b.writeString(method); b.write(.array(args))
            return Frame.raw(.request, b.data).data
        case let .responseOK(id, result, events):
            var b = WireWriter()
            b.writeVarUInt(id); b.writeByte(0); b.write(result); b.write(.array(events))
            return Frame.raw(.response, b.data).data
        case let .responseError(id, code, message):
            var b = WireWriter()
            b.writeVarUInt(id); b.writeByte(1); b.writeString(code); b.writeString(message)
            return Frame.raw(.response, b.data).data
        case let .events(seq, origin, events):
            var b = WireWriter()
            b.writeVarUInt(seq); b.writeString(origin); b.write(.array(events))
            return Frame.raw(.events, b.data).data
        case let .ping(n):
            var b = WireWriter(); b.writeVarUInt(n)
            return Frame.raw(.ping, b.data).data
        case let .pong(n):
            var b = WireWriter(); b.writeVarUInt(n)
            return Frame.raw(.pong, b.data).data
        case let .bye(reason):
            var b = WireWriter(); b.writeString(reason)
            return Frame.raw(.bye, b.data).data
        }
    }

    private static func raw(_ type: FrameType, _ payload: Data) -> WireWriter {
        var w = WireWriter(capacity: payload.count + 5)
        w.writeUInt32(UInt32(payload.count + 1))
        w.writeByte(type.rawValue)
        w.data.append(payload)
        return w
    }

    /// Decodes one frame body (`type` byte + payload, without the length prefix).
    public static func decode(body: Data) throws -> Frame {
        var r = WireReader(body)
        let t = try r.readByte()
        guard let type = FrameType(rawValue: t) else { throw WireFormatError("unknown frame type \(t)") }
        let f: Frame
        switch type {
        case .hello:
            var magic = Data()
            for _ in 0..<RamusProtocol.magic.count { magic.append(try r.readByte()) }
            guard magic == RamusProtocol.magic else { throw WireFormatError("bad magic") }
            f = .hello(version: try r.readUInt16(), minVersion: try r.readUInt16(), clientName: try r.readString())
        case .welcome:
            let v = try r.readUInt16()
            let name = try r.readString()
            let sv = try r.readString()
            f = .welcome(version: v, serverName: name, serverVersion: sv, features: try r.readValue().mapValue ?? [:])
        case .request:
            let id = try r.readVarUInt()
            let m = try r.readString()
            f = .request(callId: id, method: m, args: try r.readValue().arrayValue ?? [])
        case .response:
            let id = try r.readVarUInt()
            let status = try r.readByte()
            if status == 0 {
                let result = try r.readValue()
                f = .responseOK(callId: id, result: result, events: try r.readValue().arrayValue ?? [])
            } else {
                let code = try r.readString()
                f = .responseError(callId: id, code: code, message: try r.readString())
            }
        case .events:
            let seq = try r.readVarUInt()
            let origin = try r.readString()
            f = .events(seq: seq, origin: origin, events: try r.readValue().arrayValue ?? [])
        case .ping: f = .ping(try r.readVarUInt())
        case .pong: f = .pong(try r.readVarUInt())
        case .bye: f = .bye(try r.readString())
        }
        guard r.isAtEnd else { throw WireFormatError("\(r.remaining) trailing bytes in \(type) frame") }
        return f
    }
}

/// Incremental frame splitter for a byte stream.
public struct FrameParser {
    private var buffer = Data()

    public init() {}

    /// Appends received bytes and returns every complete frame.
    public mutating func append(_ data: Data) throws -> [Frame] {
        buffer.append(data)
        var frames: [Frame] = []
        while buffer.count >= 4 {
            let s = buffer.startIndex
            let len = Int(buffer[s]) << 24 | Int(buffer[s + 1]) << 16 | Int(buffer[s + 2]) << 8 | Int(buffer[s + 3])
            guard len >= 1, len <= RamusProtocol.maxFrameLength else { throw WireFormatError("bad frame length \(len)") }
            guard buffer.count >= 4 + len else { break }
            let body = buffer.subdata(in: (s + 4)..<(s + 4 + len))
            buffer.removeSubrange(s..<(s + 4 + len))
            frames.append(try Frame.decode(body: body))
        }
        if buffer.isEmpty { buffer = Data() }
        return frames
    }
}
