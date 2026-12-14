// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.journal.BinaryAccessFile
// (a java.io.RandomAccessFile with DataInput/DataOutput, big-endian).

import Foundation

public extension BinaryDataInput {
    /// Java `DataInput.readFully(byte[])` for `count` bytes (default: byte by byte).
    func readFully(_ count: Int) throws -> Data {
        var d = Data(capacity: count)
        for _ in 0..<count {
            let b = try read()
            if b < 0 { throw BinaryAccessFile.EndOfFile() }
            d.append(UInt8(b))
        }
        return d
    }
}

/// Java `BinaryAccessFile`: random access byte buffer with Java `DataInput`/`DataOutput`
/// encoding. Kept in memory; when created with a file URL every write is mirrored to disk
/// (journals survive crashes for session recovery).
public final class BinaryAccessFile: BinaryDataInput, BinaryDataOutput {
    public struct EndOfFile: Error {}
    public struct InvalidData: Error { public let message: String }

    public private(set) var data: Data
    /// Java `getFilePointer()` / `seek(long)`.
    public var filePointer: Int = 0
    public let url: URL?
    private var handle: FileHandle?

    /// In-memory buffer.
    public init(data: Data = Data()) {
        self.data = data
        self.url = nil
    }

    /// Java `new BinaryAccessFile(file, "rw")`: opens (creating if needed) and loads the file.
    public init(url: URL) throws {
        self.url = url
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        data = try Data(contentsOf: url)
        handle = try FileHandle(forUpdating: url)
    }

    public var length: Int { data.count }

    /// Java `setLength(long)`.
    public func setLength(_ n: Int) {
        if n < data.count { data.removeSubrange(n...) } else if n > data.count { data.append(Data(count: n - data.count)) }
        if filePointer > n { filePointer = n }
        if let h = handle { try? h.truncate(atOffset: UInt64(n)) }
    }

    public func seek(_ pos: Int) { filePointer = max(0, pos) }

    /// Java `move(int)`: relative seek, clamped at 0; returns the distance moved.
    @discardableResult
    public func move(_ n: Int) -> Int {
        let pos = filePointer
        if n >= 0 {
            let newPos = min(pos + n, data.count)
            filePointer = newPos
            return newPos - pos
        }
        filePointer = max(0, pos + n)
        return filePointer - pos
    }

    public func close() {
        try? handle?.close()
        handle = nil
    }

    // MARK: raw

    private func put(_ bytes: [UInt8]) {
        let end = filePointer + bytes.count
        if end > data.count { data.append(Data(count: end - data.count)) }
        data.replaceSubrange(filePointer..<end, with: bytes)
        if let h = handle {
            try? h.seek(toOffset: UInt64(filePointer))
            h.write(Data(bytes))
        }
        filePointer = end
    }

    private func take(_ n: Int) throws -> [UInt8] {
        guard filePointer + n <= data.count else { throw EndOfFile() }
        let r = [UInt8](data[filePointer..<filePointer + n])
        filePointer += n
        return r
    }

    private func putBE(_ v: UInt64, _ n: Int) {
        put((0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * UInt64(n - 1 - $0))) })
    }

    private func takeBE(_ n: Int) throws -> UInt64 {
        try take(n).reduce(0) { $0 << 8 | UInt64($1) }
    }

    // MARK: DataOutput

    public func writeByte(_ v: Int) throws { put([UInt8(truncatingIfNeeded: v)]) }
    /// Java `write(int)`.
    public func write(_ v: Int) throws { try writeByte(v) }
    public func writeBoolean(_ v: Bool) throws { put([v ? 1 : 0]) }
    public func writeShort(_ v: Int) throws { putBE(UInt64(UInt16(truncatingIfNeeded: v)), 2) }
    public func writeInt(_ v: Int) throws { putBE(UInt64(UInt32(truncatingIfNeeded: v)), 4) }
    public func writeLong(_ v: Int) throws { putBE(UInt64(bitPattern: Int64(v)), 8) }
    public func writeDouble(_ v: Double) throws { putBE(v.bitPattern, 8) }
    public func write(_ bytes: Data) throws { put([UInt8](bytes)) }

    public func writeString(_ string: String?) throws {
        guard let s = string else { try writeInt(-1); return }
        let b = Data(s.utf8)
        try writeInt(b.count)
        try write(b)
    }

    public func write254String(_ string: String?) throws {
        guard let s = string else { try writeByte(255); return }
        let b = Data(s.utf8)
        if b.count > 254 {
            throw InvalidData(message: "String \"\(s)\" can not be written, its length \(b.count) bytes (more then 254 bytes)")
        }
        try writeByte(b.count)
        try write(b)
    }

    public func writeSwimedString(_ string: String?) throws {
        guard let s = string else { try writeByte(0); return }
        if s.utf8.count > 254 {
            try writeByte(2)
            try writeString(s)
        } else {
            try writeByte(1)
            try write254String(s)
        }
    }

    /// Java `writeSwimedBytes` (null writes a single 0; Java then crashed — fixed).
    public func writeBinary(_ bytes: Data?) throws {
        guard let b = bytes else { try writeByte(0); return }
        if b.count > 254 {
            try writeByte(2)
            try writeInt(b.count)
            try write(b)
        } else {
            try writeByte(1)
            try writeByte(b.count)
            try write(b)
        }
    }

    // MARK: DataInput

    /// Java `read()`: unsigned byte or -1 at end.
    public func read() throws -> Int {
        guard filePointer < data.count else { return -1 }
        let b = data[filePointer]
        filePointer += 1
        return Int(b)
    }

    public func readByte() throws -> Int { Int(Int8(bitPattern: try take(1)[0])) }
    public func readBoolean() throws -> Bool { try take(1)[0] != 0 }
    public func readShort() throws -> Int { Int(Int16(bitPattern: UInt16(try takeBE(2)))) }
    public func readInt() throws -> Int { Int(Int32(bitPattern: UInt32(try takeBE(4)))) }
    public func readLong() throws -> Int { Int(Int64(bitPattern: try takeBE(8))) }
    public func readDouble() throws -> Double { Double(bitPattern: try takeBE(8)) }
    public func readFully(_ count: Int) throws -> Data { Data(try take(count)) }

    public func readString() throws -> String? {
        let n = try readInt()
        if n < 0 { return nil }
        return String(decoding: try take(n), as: UTF8.self)
    }

    public func read254String() throws -> String? {
        let n = try read()
        if n == 255 { return nil }
        if n < 0 { throw EndOfFile() }
        return String(decoding: try take(n), as: UTF8.self)
    }

    public func readSwimedString() throws -> String? {
        let type = try read()
        if type == 0 { return nil }
        if type == 1 { return try read254String() }
        return try readString()
    }

    public func readBinary() throws -> Data? {
        let type = try read()
        if type == 0 { return nil }
        if type == 1 {
            let n = try read()
            if n == 255 { return nil }
            return Data(try take(n))
        }
        let n = try readInt()
        if n < 0 { return nil }
        return Data(try take(n))
    }
}
