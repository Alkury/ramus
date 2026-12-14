// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: constants of the interfaces com.ramussoft.pb.{Row,Function,
// Sector,Crosspoint,DataPlugin}, com.ramussoft.pb.data.SectorBorder,
// com.ramussoft.pb.idef.elements.ReplaceStreamType, MovingArea.DIAGRAM_TYPE_*, and the Options
// defaults the data layer uses (com.ramussoft.pb.frames.docking / Options keys).

import Foundation

/// Java `Row.TYPE_*`.
public enum RowType {
    public static let row = 0
    public static let function = 1
    public static let stream = 2
}

/// Java `Function.TYPE_*` (value of attribute F_TYPE). Types >= `externalReference` are DFD/DFDS
/// objects that are not numbered boxes.
public enum FunctionType {
    public static let processKomplex = 0
    public static let process = 1
    public static let processPart = 2
    public static let operation = 3
    public static let action = 4
    /// DFD external reference ("External entity").
    public static let externalReference = 1001
    /// DFD data store.
    public static let dataStore = 1002
    /// DFDS role.
    public static let dfdsRole = 1003
}

/// Java `MovingArea.DIAGRAM_TYPE_*` (value of attribute F_DECOMPOSITION_TYPE; absent/-1/0 = IDEF0).
public enum DiagramType {
    public static let idef0 = 0
    public static let dfd = 1
    public static let dfds = 2
}

/// Java `Sector.STATE_*` (create state of a sector: a tunnel stub created on a parent/child diagram).
public enum SectorCreateState {
    public static let none = 0
    public static let `in` = 1
    public static let out = 2
}

/// Java `Sector.VISUAL_COPY_*`.
public enum SectorVisualCopy {
    public static let one = 0
    public static let stream = 1
    public static let added = 2
}

/// Java `Crosspoint.TYPE_*` and `Crosspoint.TUNNEL_*`.
public enum CrosspointConstants {
    public static let typeOneIn = 0
    public static let typeOneOut = 1
    public static let tunnelNone = 2
    /// "( )" tunnel drawn with round brackets around the arrow end.
    public static let tunnelHard = 0
    public static let tunnelSoft = 1
    public static let tunnelSimpleSoft = 3
}

/// Java `SectorBorder.TYPE_*`: what a sector end is attached to.
public enum SectorBorderType {
    /// On the diagram frame (boundary arrow).
    public static let border = 0
    /// On a functional block side.
    public static let function = 1
    /// A branch/join point of several sectors.
    public static let spot = 2
}

/// Java `ReplaceStreamType`.
public enum ReplaceStreamType {
    case all
    case children
    case simple
}

/// Java `DataPlugin` static constants.
public enum DataPluginConstants {
    public static let staticFunctionLocalId = 0
    public static let staticStreamLocalId = 1
    public static let clasificatorNameTableId = 2
    public static let rowNameExtractorTableId = 3
    public static let staticRowGlobalId = 0
    /// Java `PROPERTY_OUNERS`: space separated qualifier ids whose rows may be function owners.
    public static let propertyOuners = "OUNERS_IDS"
}

/// User-configurable defaults the Java code read from `Options` (Swing preferences). The UI may
/// overwrite them at start-up.
public enum IDEF0Defaults {
    /// Java `PaintSector.LINE_MIN_LENGTH = MovingArea.getWidth(6)`.
    public static let lineMinLength: Double = 6
    /// Java `IDEFPanel.DEFAULT_X/Y/WIDTH/HEIGHT`.
    public static let defaultX = lineMinLength * 2
    public static let defaultY = lineMinLength * 2
    public static let defaultWidth = lineMinLength * 10
    public static let defaultHeight = lineMinLength * 7
    /// Options "DEFAULD_FUNCTIONAL_BLOCK_COLOR" (sic).
    nonisolated(unsafe) public static var functionalBlockColor = RGBA.white
    /// Options "DEFAULD_FUNCTIONAL_BLOCK_TEXT_COLOR".
    nonisolated(unsafe) public static var functionalBlockTextColor = RGBA.black
    /// Options "DEFAULT_FUNCTIONAL_BLOCK_FONT".
    nonisolated(unsafe) public static var functionalBlockFont = FontSpec.defaultFunctionFont
    /// Options "DEFAULT_ARROW_FONT".
    nonisolated(unsafe) public static var arrowFont = FontSpec.defaultArrowFont
    /// Options "DEFAULT_ARROW_COLOR".
    nonisolated(unsafe) public static var arrowColor = RGBA.black
    /// Options "DEFAULT_ARROW_STROKE" (Java default: `ArrowPainter.THIN_STROKE`).
    nonisolated(unsafe) public static var arrowStroke = StrokeSpec.thin
    /// Options "PART_SECTOR_LENGTH" (`SectorRefactor.PART_SECTOR_LENGTH`).
    nonisolated(unsafe) public static var partSectorLength: Double = 30
    /// Java `MovingArea.PART_SPACE`.
    public static let partSpace: Double = 7
    /// Options "NET_LENGTH" (`MovingArea.NET_LENGTH`) — grid step.
    nonisolated(unsafe) public static var netLength: Int = 3
    /// Resource string `"Arrow"` (NStream.toString for unnamed, empty arrows).
    nonisolated(unsafe) public static var arrowTitle = "Arrow"
}
