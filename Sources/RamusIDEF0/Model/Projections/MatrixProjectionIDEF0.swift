// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.MatrixProjection (constants),
// com.ramussoft.pb.data.projections.{AbstractMatrixProjection,MatrixProjectionIDEF0}.
//
// Java used the global `Main.dataPlugin` for the "right" side; here the data plugin is injected.
// Other projections (Arm, Adder, Child, Parent, Rotater, Same, Streams, Ouner, FastMatrixProjection)
// serve the Swing matrix editors and are not ported.

import Foundation

/// Java `MatrixProjection.TYPE_*`.
public enum MatrixProjectionType {
    public static let arm = 0
    public static let adder = 1
    public static let child = 2
    public static let idef0 = 3
    public static let logic = 4
    public static let owner = 5
    public static let parent = 6
    public static let rotater = 7
    public static let same = 8
    public static let streams = 9
}

/// Java `MatrixProjectionIDEF0`: relation "function <-> streams entering it from side `type`"
/// (`IDEF0Side.right` = streams leaving the function).
public final class MatrixProjectionIDEF0 {
    public let type: Int
    public let functionType: Int
    weak var dataPlugin: DataPlugin?

    public init(type: Int, functionType: Int = -1, dataPlugin: DataPlugin? = nil) {
        self.type = type
        self.functionType = functionType
        self.dataPlugin = dataPlugin
    }

    /// Java `getLeft(Row)`: streams of `row` (a function) on the side `type`.
    public func left(_ row: AbstractRow) -> [AbstractRow] {
        guard let parent = row.parentRow as? NFunction, let f = row as? NFunction else { return [] }
        var res: [AbstractRow] = []
        for sector in parent.sectors {
            guard let stream = sector.stream else { continue }
            if type == IDEF0Side.right {
                if sector.start.function == f { res.append(stream) }
            } else if sector.end.function == f && sector.end.functionType == type {
                res.append(stream)
            }
        }
        return res
    }

    /// Java `getRight(Row)`: functions that the stream `row` enters on side `type`.
    public func right(_ row: AbstractRow) -> [AbstractRow] {
        guard let dp = dataPlugin, let base = dp.baseFunction else { return [] }
        let functions = dp.nDataPlugin.recChilds(of: base, element: true).compactMap { $0 as? NFunction }
        var res: [AbstractRow] = []
        var softs: [NFunction] = []
        for f in functions {
            if functionType != -1 && f.type != functionType { continue }
            var add = true
            for s in softs where dp.nDataPlugin.isParent(f, s) {
                res.append(f)
                add = false
                break
            }
            guard add, let pF = f.parentRow as? NFunction else { continue }
            for sector in pF.sectors {
                if type == IDEF0Side.right {
                    if sector.start.function == f, let st = sector.stream, st == row {
                        res.append(f)
                        if sector.start.tunnelSoft == CrosspointConstants.tunnelSoft { softs.append(f) }
                    }
                } else if sector.end.functionType == type, sector.start.function == f,
                          let st = sector.stream, st == row {
                    res.append(f)
                    if sector.end.tunnelSoft == CrosspointConstants.tunnelSoft { softs.append(f) }
                }
            }
        }
        return res
    }

    /// Java `isJoined(Row, Row)`.
    public func isJoined(_ left: AbstractRow, _ right: AbstractRow) -> Bool { self.left(left).contains { $0 == right } }

    /// Java `isHere(Row)`.
    public func isHere(_ row: AbstractRow) -> Bool { row is NFunction ? !left(row).isEmpty : !right(row).isEmpty }
}
