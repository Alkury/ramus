// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.dsoft.utils.{DataLoader,DataSaver,DataLoader.MemoryData}.
//
// The little-endian binary encoding used by the IDEF0 "visual data" blobs: the function
// attribute F_VISUAL_DATA (sector paint data of a diagram, format version 1 in old files) and
// SectorPersistent.visualAttributes (stroke + font + colour of an arrow). Java's quirks are kept:
// `stream.read()` returns -1 at end of data, and `readLong` combines its low 4 bytes with int shifts.

import Foundation

/// Java `DataLoader.MemoryData`: back-reference tables of fonts / colours / strokes / ordinates
/// shared within one blob, plus the ordinate-by-id cache used when loading `SectorPointPersistent`s.
public final class MemoryData {
    public var fonts: [FontSpec] = []
    public var colors: [RGBA] = []
    public var strokes: [StrokeSpec] = []
    public var ordinates: [Ordinate] = []
    private var ordinatesHash: [Int: Ordinate] = [:]

    public init() {}

    /// Java `getXOrdinate(SectorPointPersistent)`: ordinates with the same id are shared.
    public func xOrdinate(for p: SectorPointPersistent) -> Ordinate {
        if let o = ordinatesHash[p.xOrdinateId] { return o }
        let o = Ordinate(type: Ordinate.typeX)
        o.position = p.xPosition
        o.ordinateId = p.xOrdinateId
        ordinatesHash[p.xOrdinateId] = o
        return o
    }

    /// Java `getYOrdinate(SectorPointPersistent)`.
    public func yOrdinate(for p: SectorPointPersistent) -> Ordinate {
        if let o = ordinatesHash[p.yOrdinateId] { return o }
        let o = Ordinate(type: Ordinate.typeY)
        o.position = p.yPosition
        o.ordinateId = p.yOrdinateId
        ordinatesHash[p.yOrdinateId] = o
        return o
    }
}

/// Java `DataLoader`: sequential reader over a byte blob.
public final class DataLoader {
    public let data: Data
    public private(set) var offset: Int = 0

    public init(_ data: Data) {
        self.data = data
    }

    public var isAtEnd: Bool { offset >= data.count }

    /// Java `InputStream.read()`: next unsigned byte or -1 at end.
    public func read() -> Int {
        guard offset < data.count else { return -1 }
        let b = data[data.startIndex + offset]
        offset += 1
        return Int(b)
    }

    /// Java `readBoolean`: false only for byte 0 (also true at end of data, like Java's -1).
    public func readBoolean() -> Bool { read() != 0 }

    public func readByte() -> Int { read() }

    /// Java `readInteger`: little-endian int32 (sign-extended).
    public func readInteger() -> Int {
        var res: Int32 = 0
        res |= Int32(truncatingIfNeeded: read())
        res |= Int32(truncatingIfNeeded: read()) << 8
        res |= Int32(truncatingIfNeeded: read()) << 16
        res |= Int32(truncatingIfNeeded: read()) << 24
        return Int(res)
    }

    /// Java `readLong` (bytes 0-3 combined with *int* shifts, as Java did).
    public func readLong() -> Int {
        var res: Int64 = 0
        res |= Int64(Int32(truncatingIfNeeded: read()))
        res |= Int64(Int32(truncatingIfNeeded: read()) << 8)
        res |= Int64(Int32(truncatingIfNeeded: read()) << 16)
        res |= Int64(Int32(truncatingIfNeeded: read()) << 24)
        res |= Int64(read()) << 32
        res |= Int64(read()) << 40
        res |= Int64(read()) << 48
        res |= Int64(read()) << 56
        return Int(res)
    }

    /// Java `readDouble`: little-endian IEEE-754 bits.
    public func readDouble() -> Double {
        var bits: UInt64 = 0
        for i in 0..<8 {
            bits |= UInt64(UInt8(truncatingIfNeeded: read())) << (8 * UInt64(i))
        }
        return Double(bitPattern: bits)
    }

    /// Java `readString`: int32 length (-1 = null) + UTF-8 bytes.
    public func readString() -> String? {
        let len = readInteger()
        if len == -1 { return nil }
        let bytes = readRaw(max(0, len))
        return String(decoding: bytes, as: UTF8.self)
    }

    public func readRaw(_ count: Int) -> Data {
        let n = max(0, min(count, data.count - offset))
        let start = data.startIndex + offset
        offset += n
        return data.subdata(in: start..<(start + n))
    }

    /// Java `readBytes`.
    public func readBytes() -> Data { readRaw(readInteger()) }

    /// Java `readFont`.
    public func readFont(_ memory: MemoryData) -> FontSpec? {
        if readBoolean() { return nil }
        if readBoolean() {
            let name = readString() ?? "Dialog"
            let size = readInteger()
            let style = readInteger()
            let f = FontSpec(name: name, style: style, size: size)
            memory.fonts.append(f)
            return f
        }
        let i = readInteger()
        return i >= 0 && i < memory.fonts.count ? memory.fonts[i] : nil
    }

    /// Java `readColor` (RGB only; alpha 255).
    public func readColor(_ memory: MemoryData) -> RGBA? {
        if readBoolean() {
            let r = readInteger(), g = readInteger(), b = readInteger()
            let c = RGBA(r: r, g: g, b: b)
            memory.colors.append(c)
            return c
        }
        let i = readInteger()
        return i >= 0 && i < memory.colors.count ? memory.colors[i] : nil
    }

    /// Java `readFRectangle`.
    public func readFRectangle() -> FRectangle {
        let x = readDouble(), y = readDouble(), w = readDouble(), h = readDouble()
        return FRectangle(x, y, w, h)
    }

    /// Java `readFloatPoint`.
    public func readFloatPoint() -> FloatPoint? {
        if readBoolean() { return nil }
        let x = readDouble(), y = readDouble()
        return FloatPoint(x, y)
    }

    /// Java `readStatus`.
    public func readStatus() -> Status {
        var s = Status(type: read())
        if s.type == Status.other { s.otherName = readString() ?? "" }
        return s
    }

    /// Java `readStroke`.
    public func readStroke(_ memory: MemoryData) -> StrokeSpec {
        if readBoolean() {
            let lineWidth = Double(Float(readDouble()))
            let ec = readInteger()
            let lj = readInteger()
            let dp = Double(Float(readDouble()))
            let ml = Double(Float(readDouble()))
            let len = readInteger()
            var dash: [Double]?
            if len > 0 {
                dash = (0..<len).map { _ in Double(Float(readDouble())) }
            }
            let s = StrokeSpec.basic(width: lineWidth, endCap: ec, lineJoin: lj, miterLimit: ml, dash: dash, dashPhase: dp)
            memory.strokes.append(s)
            return s
        }
        let type = readInteger()
        switch type {
        case -10: return .way(type: 0)
        case -11: return .way(type: 1)
        case -12: return .way(type: 2)
        case -20: return .arrowed(type: 0)
        case -21: return .arrowed(type: 1)
        case -22: return .arrowed(type: 2)
        default:
            if type < 0 || memory.strokes.count <= type { return .defaultBasic }
            return memory.strokes[type]
        }
    }

    /// Java `readOrdinate`.
    public func readOrdinate(_ memory: MemoryData) -> Ordinate {
        if readBoolean() {
            let o = Ordinate.load(from: self)
            memory.ordinates.append(o)
            return o
        }
        let i = readInteger()
        if i >= 0 && i < memory.ordinates.count { return memory.ordinates[i] }
        return Ordinate(type: Ordinate.typeX)
    }
}

/// Java `DataSaver`: little-endian writer (inverse of `DataLoader`).
public final class DataSaver {
    public private(set) var data = Data()

    public init() {}

    /// Java `OutputStream.write(int)`: low 8 bits.
    public func write(_ b: Int) { data.append(UInt8(truncatingIfNeeded: b)) }

    public func saveBoolean(_ b: Bool) { write(b ? 1 : 0) }
    public func saveByte(_ i: Int) { write(i) }

    public func saveInteger(_ i: Int) {
        let v = Int32(truncatingIfNeeded: i)
        write(Int(v & 255))
        write(Int(v >> 8 & 255))
        write(Int(v >> 16 & 255))
        write(Int(v >> 24 & 255))
    }

    public func saveLong(_ l: Int) {
        let v = Int64(l)
        for s in stride(from: 0, to: 64, by: 8) { write(Int(v >> Int64(s) & 255)) }
    }

    public func saveDouble(_ d: Double) {
        let bits = d.bitPattern
        for s in stride(from: 0, to: 64, by: 8) { write(Int(bits >> UInt64(s) & 255)) }
    }

    public func saveString(_ s: String?) {
        guard let s = s else { saveInteger(-1); return }
        let bytes = Data(s.utf8)
        saveInteger(bytes.count)
        data.append(bytes)
    }

    public func saveBytes(_ d: Data) {
        saveInteger(d.count)
        data.append(d)
    }

    public func saveFont(_ font: FontSpec?, _ memory: MemoryData) {
        guard let font = font else { saveBoolean(true); return }
        saveBoolean(false)
        if let index = memory.fonts.firstIndex(of: font) {
            saveBoolean(false)
            saveInteger(index)
        } else {
            saveBoolean(true)
            saveString(font.name)
            saveInteger(font.size)
            saveInteger(font.style)
            memory.fonts.append(font)
        }
    }

    public func saveColor(_ color: RGBA, _ memory: MemoryData) {
        if let index = memory.colors.firstIndex(of: color) {
            saveBoolean(false)
            saveInteger(index)
        } else {
            saveBoolean(true)
            saveInteger(Int(color.red))
            saveInteger(Int(color.green))
            saveInteger(Int(color.blue))
            memory.colors.append(color)
        }
    }

    public func saveFRectangle(_ r: FRectangle) {
        saveDouble(r.x); saveDouble(r.y); saveDouble(r.width); saveDouble(r.height)
    }

    public func saveFloatPoint(_ p: FloatPoint?) {
        guard let p = p else { saveBoolean(true); return }
        saveBoolean(false)
        saveDouble(p.x)
        saveDouble(p.y)
    }

    public func saveStatus(_ s: Status) {
        write(s.type)
        if s.type == Status.other { saveString(s.otherName) }
    }

    public func saveStroke(_ stroke: StrokeSpec, _ memory: MemoryData) {
        switch stroke {
        case .basic(let w, let cap, let join, let ml, let dash, let dp):
            saveBoolean(true)
            saveDouble(Double(Float(w)))
            saveInteger(cap)
            saveInteger(join)
            saveDouble(Double(Float(dp)))
            saveDouble(Double(Float(ml)))
            if let dash = dash {
                saveInteger(dash.count)
                for d in dash { saveDouble(Double(Float(d))) }
            } else {
                saveInteger(-1)
            }
            memory.strokes.append(stroke)
        case .way(let t):
            saveBoolean(false)
            saveInteger(-10 - t)
        case .arrowed(let t):
            saveBoolean(false)
            saveInteger(-20 - t)
        }
    }

    public func saveOrdinate(_ o: Ordinate, _ memory: MemoryData) {
        if let index = memory.ordinates.firstIndex(where: { $0 === o }) {
            saveBoolean(false)
            saveInteger(index)
        } else {
            saveBoolean(true)
            o.save(to: self)
            memory.ordinates.append(o)
        }
    }
}
