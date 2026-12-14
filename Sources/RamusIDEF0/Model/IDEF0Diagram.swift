// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: node numbering of com.ramussoft.pb.idef.visual.IDEF0Object
// (getIDEF0Kod, getRecIDEF0Kod, getDFDSKod, getRecDFDSKod), link text of
// com.ramussoft.pb.idef.elements.ArrowPainter.paintLink, and (new) a read-only snapshot API for
// renderers built on SectorRefactor / PaintSector.

import Foundation
import RamusAttributes
import RamusCore

// MARK: - Node numbers

/// IDEF0 node numbers ("A-0", "A0", "A1", "A1.2" ...) and DFDS numbers.
public enum FunctionCodes {
    private static func recIDEF0Kod(_ function: HierarchicalRow) -> String {
        guard let f = function.parent, f.parent != nil else { return "" }
        var id = String(function.id)
        if id.count > 1 { id = "." + id + "." }
        return recIDEF0Kod(f) + id
    }

    private static func recDFDSKod(_ function: HierarchicalRow, first: Bool) -> String {
        guard let f = function.parent else { return "" }
        var id = String(function.id)
        if !first { id += "." }
        return recDFDSKod(f, first: false) + id
    }

    private static func letter(_ function: NFunction) -> String? {
        guard let l = function.projectOptions.modelLetter, !l.isEmpty else { return nil }
        return l
    }

    /// Java `IDEF0Object.getIDEF0Kod(Row)`: model root -> "A-0", its child -> "A0", then "A1",
    /// "A12", "A1.10." ... (the model letter replaces "A" when set). DFDS functions use the plain
    /// hierarchical code.
    public static func idef0Kod(_ function: NFunction) -> String {
        if let a = IDEF0Plugin.decompositionTypeAttribute(function.engine),
           javaInt(function.attributeValue(a)) == DiagramType.dfds {
            return function.nativeCode
        }
        let f = function.parent
        if let letter = letter(function) {
            if f == nil { return letter + "-0" }
            if f!.parent == nil { return letter + "0" }
            return letter + recIDEF0Kod(function)
        }
        if f == nil { return "A-0" }
        if f!.parent == nil { return "A0" }
        return "A" + recIDEF0Kod(function)
    }

    /// Java `IDEF0Object.getDFDSKod(Row, DataPlugin)`.
    public static func dfdsKod(_ function: NFunction, baseFunction: NFunction?) -> String {
        if let letter = letter(function) {
            if let b = baseFunction, function == b { return letter + "-0" }
            return letter + recDFDSKod(function, first: true)
        }
        if let b = baseFunction, function == b { return "A-0" }
        return "A-" + recDFDSKod(function, first: true)
    }

    /// Java `ArrowPainter.paintLink` text: node of the outer function (prefixed by the outer model
    /// name when the link crosses models).
    public static func linkText(inner: NFunction, outer: NFunction) -> String {
        var text = idef0Kod(outer)
        let letter = outer.projectOptions.modelLetter
        if outer.parentRow?.name == IDEF0Plugin.F_BASE_FUNCTIONS {
            text = letter.map { $0 + "-0" } ?? "A-0"
        }
        if inner.qualifierId != outer.qualifierId, letter == nil || letter == "A",
           let q = outer.engine.qualifier(withId: outer.qualifierId) {
            text = q.name + "/" + text
        }
        return text
    }
}

// MARK: - Renderer snapshot

/// One end of an arrow segment as a value.
public struct ArrowEnd: Hashable {
    /// Bound box (element id) or nil.
    public var functionId: Int?
    /// Side of the bound box (`IDEF0Side`) or -1.
    public var functionSide: Int
    /// Side of the diagram frame (`IDEF0Side`) or -1.
    public var borderSide: Int
    /// Crosspoint id or nil (branch/join point, or tunnel link to another diagram).
    public var crosspointId: Int?
    /// `SectorBorderType`.
    public var kind: Int
    /// `CrosspointConstants.tunnel*` drawn at this end.
    public var tunnel: Int
}

/// A box of a diagram.
public struct DiagramBox {
    public let function: NFunction
    /// Node number ("A0", "A12", ...).
    public let code: String
    /// Number inside the box (Java `getId()`; 0 for DFD objects is not used).
    public let number: Int
    public let name: String
    public let bounds: FRectangle
    public let background: RGBA?
    public let foreground: RGBA?
    public let font: FontSpec?
    /// `FunctionType`.
    public let type: Int
    public let status: Status
    /// True if the box has its own (child) diagram.
    public let isDecomposed: Bool
}

/// A drawn arrow segment.
public struct DiagramArrow {
    public let paintSector: PaintSector
    public var sector: NSector { paintSector.sector }
    /// Polyline in diagram coordinates (orthogonal).
    public let points: [FloatPoint]
    public let start: ArrowEnd
    public let end: ArrowEnd
    /// Arrowhead at the last point, if any.
    public let endArrowHead: ArrowHead?
    /// Label (nil = not drawn on this segment) and its text.
    public let label: SectorLabel?
    public let labelText: String
    public let showTilda: Bool
    /// Point on the polyline the tilde/label refers to.
    public let tildaPoint: FloatPoint
    public let stroke: StrokeSpec
    public let font: FontSpec
    public let color: RGBA
    /// Link texts for boundary arrows whose counterpart is not on the parent diagram.
    public let startLinkText: String?
    public let endLinkText: String?
}

/// Everything a renderer needs for one diagram (the decomposition of `function`).
public struct DiagramSnapshot {
    public let function: NFunction
    public let code: String
    /// `DiagramType` (-1 / 0 = IDEF0).
    public let decompositionType: Int
    public let metrics: DiagramMetrics
    public let boxes: [DiagramBox]
    public let arrows: [DiagramArrow]
    public let texts: [DiagramText]
    /// The loaded refactor (keeps PaintSectors alive; use it for editing).
    public let refactor: SectorRefactor
}

/// Entry points from an opened engine to the IDEF0 model.
public enum IDEF0Models {
    /// All IDEF0 models (qualifiers with the IDEF0 function attributes), sorted by name.
    public static func models(_ engine: Engine) -> [Qualifier] {
        IDEF0Plugin.baseQualifiers(engine).sorted { StringCollator.compare($0.name, $1.name) < 0 }
    }

    /// The per-model data plugin (cached on the engine).
    public static func dataPlugin(_ model: Qualifier, engine: Engine, accessRules: AccessRules? = nil) -> ModelDataPlugin {
        NDataPluginFactory.modelDataPlugin(model, engine: engine, accessRules: accessRules)
    }

    /// Model root function ("A-0" node).
    public static func root(_ model: Qualifier, engine: Engine) -> NFunction? {
        dataPlugin(model, engine: engine).baseFunction
    }

    /// Depth-first list of all functions of a model (root first).
    public static func allFunctions(_ root: NFunction) -> [NFunction] {
        var res: [NFunction] = [root]
        for c in root.childFunctions { res.append(contentsOf: allFunctions(c)) }
        return res
    }

    /// Loads the diagram of `function` (its child boxes, arrows and texts).
    public static func diagram(_ function: NFunction) -> DiagramSnapshot {
        let refactor = SectorRefactor(dataPlugin: function.dataPlugin)
        refactor.loadFromFunction(function)
        let boxes = function.childFunctions.map { f in
            DiagramBox(function: f, code: FunctionCodes.idef0Kod(f), number: f.id, name: f.name,
                       bounds: f.storedBounds ?? FRectangle(), background: f.background, foreground: f.foreground,
                       font: f.font, type: f.type, status: f.status, isDecomposed: f.isHaveRealChilds)
        }
        func end(_ ps: PaintSector, _ b: NSectorBorder, start: Bool) -> ArrowEnd {
            ArrowEnd(functionId: b.function?.elementId, functionSide: b.functionType, borderSide: b.borderType,
                     crosspointId: b.crosspoint?.globalId, kind: b.type,
                     tunnel: start ? ps.startTunnelType : ps.endTunnelType)
        }
        func link(_ ps: PaintSector, start: Bool) -> String? {
            guard let l = ps.boundaryLink(start: start), let outer = l.outer else { return nil }
            return FunctionCodes.linkText(inner: l.inner, outer: outer)
        }
        let arrows = refactor.sectors.map { ps in
            DiagramArrow(paintSector: ps, points: ps.polyline, start: end(ps, ps.sector.start, start: true),
                         end: end(ps, ps.sector.end, start: false), endArrowHead: ps.endArrowHead, label: ps.label,
                         labelText: ps.labelText, showTilda: ps.showTilda, tildaPoint: ps.tildaPoint,
                         stroke: ps.stroke, font: ps.font, color: ps.color,
                         startLinkText: link(ps, start: true), endLinkText: link(ps, start: false))
        }
        return DiagramSnapshot(function: function, code: FunctionCodes.idef0Kod(function),
                               decompositionType: function.decompositionType, metrics: refactor.metrics,
                               boxes: boxes, arrows: arrows, texts: refactor.texts, refactor: refactor)
    }
}
