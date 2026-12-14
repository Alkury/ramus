// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.types.{GlobalId,GlobalIdComparator}.

import Foundation

/// Java `com.ramussoft.pb.types.GlobalId`: in the engine-backed data layer this is simply the
/// element id (`localId`) of a row / sector. Value type; equality and ordering by `localId`.
public struct GlobalId: Hashable, Comparable, CustomStringConvertible {
    public static let globalReserved = 100
    public static let localReserved = 1000

    public var localId: Int

    /// Java `new GlobalId()` (localId = LOCAL_RESERVED + 1).
    public init() { localId = GlobalId.localReserved + 1 }

    public init(_ localId: Int) { self.localId = localId }

    /// Java `GlobalId.create(long)`: note Java truncated the id to `int`.
    public static func create(_ id: Int) -> GlobalId { GlobalId(Int(Int32(truncatingIfNeeded: id))) }

    /// Java `GlobalId.convert(String)`; nil if not an integer.
    public static func convert(_ string: String) -> GlobalId? {
        guard let v = Int32(string) else { return nil }
        return GlobalId(Int(v))
    }

    /// Java `isNullRow()`.
    public var isNullRow: Bool { localId == -1 }

    public static func < (a: GlobalId, b: GlobalId) -> Bool { a.localId < b.localId }

    public var description: String { String(localId) }

    /// Java `GlobalId.toString(GlobalId)` (nil -> "-1").
    public static func toString(_ id: GlobalId?) -> String { id?.description ?? "-1" }

    /// Java `loadFromStream`: int modelId (<0 -> -1; 0 -> int id; 1 -> long id).
    public static func load(from loader: DataLoader) -> GlobalId {
        let modelId = loader.readInteger()
        if modelId < 0 { return GlobalId(-1) }
        var g = GlobalId()
        if modelId == 0 { g.localId = loader.readInteger() }
        if modelId == 1 { g.localId = loader.readLong() }
        return g
    }

    /// Java `saveToStream`.
    public func save(to saver: DataSaver) {
        if localId >= 0 {
            saver.saveInteger(1)
            saver.saveLong(localId)
        } else {
            saver.saveInteger(localId)
        }
    }
}
