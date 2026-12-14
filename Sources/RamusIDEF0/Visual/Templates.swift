// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.dmaster.{SimpleTemplate,
// AbstractClassicTemplate, ClassicTemplate, DetailedTemplate, UserTemplate} and
// com.ramussoft.pb.data.FunctionBeansClipboard (copy/paste of boxes with their arrows).
//
// Deviation: Java serialised user templates / the clipboard with ObjectOutputStream; here the data
// is a Swift value (`UserTemplateData`, Codable) — the same content, not the same bytes.

import Foundation
import RamusCore

enum Templates {
    /// Java `Template.createChilds(function, dataPlugin)`.
    static func createChilds(_ t: DecompositionTemplate, in f: NFunction, editor: DiagramEditor) {
        switch t {
        case .simple(let count): simple(count, f, editor)
        case .classic: classic(f, editor)
        case .detailed: detailed(f, editor)
        case .user(let data): data.createChilds(in: f, editor: editor)
        }
    }

    private static func headless(_ f: NFunction, _ editor: DiagramEditor) -> DiagramEditor {
        let ma = DiagramEditor(function: f, measurer: editor.measurer, headless: true)
        ma.setTool(.arrow)
        return ma
    }

    /// Java `SimpleTemplate.createChilds`: `count` boxes on a diagonal, 80 units from the edges.
    @discardableResult
    static func simple(_ count: Int, _ function: NFunction, _ editor: DiagramEditor) -> DiagramEditor {
        let ma = headless(function, editor)
        let x = 80.0, y = 80.0
        let width = ma.metrics.movingAreaWidth - x * 2 - IDEF0Defaults.defaultWidth
        let height = ma.clientHeight - y * 2 - IDEF0Defaults.defaultHeight
        for i in 0..<count {
            guard let c = ma.dataPlugin.createRow(parent: function, element: true) as? NFunction else { continue }
            var r = c.bounds
            r.x = x + width / Double(count - 1) * Double(i)
            r.y = y + height / Double(count - 1) * Double(i)
            c.bounds = r
        }
        ma.reload()
        return ma
    }

    private static func center(_ f: NFunction) -> (x: Double, y: Double) {
        let b = f.bounds
        return (b.left + b.width / 2, b.top + b.height / 2)
    }

    private static func startBorder(_ ma: DiagramEditor, _ x: Double, _ y: Double, _ type: Int) {
        let pp = PerspectivePoint()
        pp.x = x
        pp.y = y
        pp.borderType = type
        pp.type = SectorRefactor.typeStart
        ma.setPoint(pp)
        ma.doSector()
    }

    private static func rightBorder(_ ma: DiagramEditor, _ y: Double) {
        let pp = PerspectivePoint()
        pp.x = 10
        pp.y = y
        pp.borderType = IDEF0Side.right
        pp.type = SectorRefactor.typeEnd
        ma.setPoint(pp)
        ma.doSector()
    }

    private static func inPoint(_ ma: DiagramEditor, _ f: NFunction, _ type: Int, _ xp: Double, _ yp: Double) {
        let x = Ordinate(type: Ordinate.typeX), y = Ordinate(type: Ordinate.typeY)
        let p = Point(xOrdinate: x, yOrdinate: y)
        let pp = PerspectivePoint()
        pp.point = p
        pp.setFunction(f, type)
        pp.type = SectorRefactor.typeEnd
        x.position = xp
        y.position = yp
        ma.setPoint(pp)
        ma.doSector()
    }

    private static func inPoint(_ ma: DiagramEditor, _ type: Int, _ f: NFunction) {
        inPoint(ma, f, type, center(f).x, type == IDEF0Side.top ? f.bounds.top : f.bounds.bottom)
    }

    private static func outPoint(_ ma: DiagramEditor, _ f: NFunction) {
        let x = Ordinate(type: Ordinate.typeX), y = Ordinate(type: Ordinate.typeY)
        let p = Point(xOrdinate: x, yOrdinate: y)
        let pp = PerspectivePoint()
        pp.point = p
        pp.setFunction(f, IDEF0Side.right)
        pp.type = SectorRefactor.typeStart
        x.position = f.bounds.right
        y.position = center(f).y
        ma.setPoint(pp)
        ma.doSector()
    }

    /// Java `AbstractClassicTemplate.createChilds`: simple layout + the input/output chain.
    private static func classicBase(_ function: NFunction, _ editor: DiagramEditor) -> DiagramEditor {
        let ma = simple(4, function, editor)
        let kids = function.childFunctions
        var f = kids[0]
        startBorder(ma, 10, center(f).y, IDEF0Side.left)
        inPoint(ma, f, IDEF0Side.left, f.bounds.left, center(f).y)
        for i in 1..<kids.count {
            let sF = kids[i]
            outPoint(ma, f)
            inPoint(ma, sF, IDEF0Side.left, sF.bounds.left, center(sF).y)
            f = sF
        }
        outPoint(ma, f)
        rightBorder(ma, center(f).y)
        return ma
    }

    private static func simpleArrow(_ function: NFunction, _ ma: DiagramEditor, _ num: Int, _ type: Int) {
        let f = function.childFunctions[num]
        startBorder(ma, center(f).x, 10, type)
        inPoint(ma, type, f)
    }

    private static func from(_ ma: DiagramEditor, _ ps: PaintSector, _ x: Double, _ y: Double) {
        let pp = PerspectivePoint()
        pp.type = SectorRefactor.typeStart
        pp.pin = ps.pin(0)
        pp.x = x
        pp.y = y
        ma.setPoint(pp)
        ma.doSector()
    }

    /// Java `ClassicTemplate.createChilds`.
    static func classic(_ function: NFunction, _ editor: DiagramEditor) {
        let ma = classicBase(function, editor)
        let count = 4
        let pos = 40.0
        var num = count / 2
        if 2 * num == count { num -= 1 }
        let kids = function.childFunctions
        simpleArrow(function, ma, num, IDEF0Side.top)
        guard let top = ma.drawSector else { return }
        simpleArrow(function, ma, num, IDEF0Side.bottom)
        guard let bottom = ma.drawSector else { return }
        let f = kids[num]
        from(ma, top, center(f).x, pos)
        inPoint(ma, IDEF0Side.top, kids[count - 1])
        var s = ma.drawSector!
        var i = count - 2
        while i > num {
            from(ma, s, center(kids[i]).x, pos)
            inPoint(ma, IDEF0Side.top, kids[i])
            i -= 1
        }
        from(ma, bottom, center(f).x, ma.clientHeight - pos)
        inPoint(ma, IDEF0Side.bottom, kids[count - 1])
        s = ma.drawSector!
        i = count - 2
        while i > num {
            from(ma, s, center(kids[i]).x, ma.clientHeight - pos)
            inPoint(ma, IDEF0Side.bottom, kids[i])
            i -= 1
        }
        if num > 0 {
            from(ma, top, center(f).x, pos - 1)
            inPoint(ma, IDEF0Side.top, kids[0])
            s = ma.drawSector!
            for j in 1..<max(1, num) {
                from(ma, s, center(kids[j]).x, pos)
                inPoint(ma, IDEF0Side.top, kids[j])
            }
            from(ma, bottom, center(f).x, ma.clientHeight - pos)
            inPoint(ma, IDEF0Side.bottom, kids[0])
            s = ma.drawSector!
            for j in 1..<max(1, num) {
                from(ma, s, center(kids[j]).x, ma.clientHeight - pos)
                inPoint(ma, IDEF0Side.bottom, kids[j])
            }
        }
        ma.refactor.saveToFunction()
    }

    /// Java `DetailedTemplate.createChilds`.
    static func detailed(_ function: NFunction, _ editor: DiagramEditor) {
        let ma = classicBase(function, editor)
        for num in 0..<4 {
            simpleArrow(function, ma, num, IDEF0Side.top)
            simpleArrow(function, ma, num, IDEF0Side.bottom)
        }
        ma.refactor.saveToFunction()
    }
}

/// Java `UserTemplate` (also the clipboard content of FunctionBeansClipboard).
public struct UserTemplateData: Codable, Hashable {
    public struct Box: Codable, Hashable {
        public var id: Int
        public var name: String
        public var type: Int
        public var link: Int
        public var bounds: [Double]
        public var fontName: String?
        public var fontStyle: Int?
        public var fontSize: Int?
        public var background: Int?
        public var foreground: Int?
    }

    public struct Border: Codable, Hashable {
        public var crosspoint: Int?
        public var borderType: Int
        public var functionType: Int
        public var functionId: Int
    }

    public struct PointData: Codable, Hashable {
        public var xOrdinateId: Int
        public var yOrdinateId: Int
        public var x: Double
        public var y: Double
        public var pointType: Int
    }

    public struct Sector: Codable, Hashable {
        public var id: Int
        public var visual: Data
        public var points: [PointData]
        public var showText: Int
        public var showTilda: Int
        public var transparent: Int
        public var tildaPos: Double
        public var text: [Double]
        public var start: Border
        public var end: Border
        /// (qualifier name, element name) of the added rows, nil = absent row.
        public var rows: [[String]]?
    }

    public var name: String
    public var boxes: [Box]
    public var sectors: [Sector]

    /// Java `UserTemplate(function, dataPlugin, name, refactor, functions)`.
    init(function: NFunction, refactor: SectorRefactor, functions: [NFunction]?, name: String) {
        self.name = name
        let fns = function.childFunctions.filter { functions == nil || functions!.contains($0) }
        boxes = fns.map { c in
            let b = c.bounds
            return Box(id: c.elementId, name: c.name, type: c.type, link: c.link, bounds: [b.x, b.y, b.width, b.height],
                       fontName: c.font?.name, fontStyle: c.font?.style, fontSize: c.font?.size,
                       background: c.background?.argb, foreground: c.foreground?.argb)
        }
        var paintSectors = refactor.sectors
        if let fs = functions { UserTemplateData.clearSectors(&paintSectors, functions: fs) }
        var localId = -2
        var ids: [ObjectIdentifier: Int] = [:]
        func oid(_ o: Ordinate) -> Int {
            if o.ordinateId >= 0 { return o.ordinateId }
            if let i = ids[ObjectIdentifier(o)] { return i }
            localId -= 1
            ids[ObjectIdentifier(o)] = localId
            return localId
        }
        func border(_ b: NSectorBorder) -> Border {
            Border(crosspoint: b.crosspoint?.globalId, borderType: b.borderType, functionType: b.functionType,
                   functionId: b.function?.elementId ?? -1)
        }
        sectors = paintSectors.map { ps in
            let s = ps.sector!
            let l = ps.label
            var rows: [[String]]?
            if let st = s.stream {
                rows = st.added.map { r in [r.qualifier?.name ?? "", r.name] }
            }
            return Sector(id: s.elementId, visual: s.visualAttributes,
                          points: ps.points.map { PointData(xOrdinateId: oid($0.xOrdinate), yOrdinateId: oid($0.yOrdinate),
                                                            x: $0.x, y: $0.y, pointType: $0.storedType) },
                          showText: l == nil ? 0 : 1, showTilda: ps.showTilda ? 1 : 0,
                          transparent: (l?.isTransparent ?? false) ? 1 : 0, tildaPos: ps.tildaPos,
                          text: l.map { [$0.bounds.x, $0.bounds.y, $0.bounds.width, $0.bounds.height] } ?? [0, 0, 0, 0],
                          start: border(s.start), end: border(s.end), rows: rows)
        }
    }

    /// Java `UserTemplate.clearSectors(paintSectors, functions, dataPlugin)`: keeps only arrows
    /// whose box ends are all among `functions` (and their connected branches).
    static func clearSectors(_ paintSectors: inout [PaintSector], functions: [NFunction]) {
        func hasFunction(_ f: NFunction?) -> Bool { f == nil || functions.contains(f!) }
        func hasCross(_ ps: PaintSector, _ c: NCrosspoint?) -> Bool {
            guard let c = c else { return false }
            return c.isOut(ps.sector) || c.isIn(ps.sector)
        }
        func recRemove(_ ps: PaintSector) {
            var remed: Bool
            repeat {
                remed = false
                for i in paintSectors.indices {
                    let s = paintSectors[i]
                    if hasCross(s, ps.startCrosspoint) || hasCross(s, ps.endCrosspoint) {
                        remed = true
                        recRemove(paintSectors.remove(at: i))
                        break
                    }
                }
            } while remed
        }
        var remed: Bool
        repeat {
            remed = false
            for i in paintSectors.indices {
                let ps = paintSectors[i]
                if hasFunction(ps.sector.start.function) && hasFunction(ps.sector.end.function) { continue }
                paintSectors.remove(at: i)
                recRemove(ps)
                remed = true
                break
            }
        } while remed
    }

    /// Java `UserTemplate.createChilds(function, dataPlugin)`.
    func createChilds(in function: NFunction, editor: DiagramEditor) {
        let ma = DiagramEditor(function: function, measurer: editor.measurer, headless: true)
        let dp = ma.dataPlugin
        let nd = ma.nDataPlugin
        let engine = ma.engine
        var trans: [Int: Int] = [:]
        for b in boxes {
            guard let c = dp.createRow(parent: function, element: true) as? NFunction else { continue }
            c.setName(b.name)
            c.type = b.type
            if let st = nd.findRow(globalId: b.link) as? NStream,
               let s = nd.createRow(parent: nd.baseStream, element: true) as? NStream {
                s.setEmptyName(st.isEmptyName)
                s.setRows(st.added)
                c.link = s.elementId
            }
            trans[b.id] = c.elementId
            c.bounds = FRectangle(b.bounds[0], b.bounds[1], b.bounds[2], b.bounds[3])
            if let n = b.fontName { c.font = FontSpec(name: n, style: b.fontStyle ?? 0, size: b.fontSize ?? 10) }
            if let v = b.background { c.background = RGBA(argb: v) }
            if let v = b.foreground { c.foreground = RGBA(argb: v) }
        }
        var pointIds: [Int: Int] = [:]
        var crossTrans: [Int: Int] = [:]
        var created: [(NSector, [SectorPointPersistent])] = []
        for sd in sectors {
            let s = nd.createSector()
            s.setFunction(function)
            trans[sd.id] = s.elementId
            s.visualAttributes = sd.visual
            let pts: [SectorPointPersistent] = sd.points.map { p in
                let spp = SectorPointPersistent()
                if pointIds[p.xOrdinateId] == nil { pointIds[p.xOrdinateId] = IDEF0Plugin.nextOrdinateId(engine) }
                if pointIds[p.yOrdinateId] == nil { pointIds[p.yOrdinateId] = IDEF0Plugin.nextOrdinateId(engine) }
                spp.xOrdinateId = pointIds[p.xOrdinateId]!
                spp.yOrdinateId = pointIds[p.yOrdinateId]!
                spp.xPosition = p.x
                spp.yPosition = p.y
                spp.pointType = p.pointType
                return spp
            }
            created.append((s, pts))
            s.sectorPointPersistents = pts
            let spp = SectorPropertiesPersistent()
            spp.showText = sd.showText
            spp.showTilda = sd.showTilda
            spp.transparent = sd.transparent
            spp.tildaPos = sd.tildaPos
            spp.textX = sd.text[0]
            spp.textY = sd.text[1]
            spp.textWidth = sd.text[2]
            spp.textHieght = sd.text[3]
            s.sectorProperties = spp
            let ps = PaintSector.load(from: s, memory: MemoryData(), refactor: ma.refactor)
            ma.refactor.addSector(ps)
            func crosspoint(_ id: Int) -> NCrosspoint {
                if let c = crossTrans[id], let cp = nd.findCrosspoint(globalId: c) { return cp }
                let cp = nd.createCrosspoint()
                crossTrans[id] = cp.globalId
                return cp
            }
            func loadBorder(_ border: NSectorBorder, _ bd: Border, start: Bool) {
                if let c = bd.crosspoint { border.setCrosspointA(crosspoint(c)) }
                border.setBorderTypeA(bd.borderType)
                border.setFunctionTypeA(bd.functionType)
                if bd.functionId > 0, let fId = trans[bd.functionId] {
                    border.setFunctionA(nd.findRow(globalId: fId) as? NFunction)
                    if border.function != nil {
                        ma.refactor.createSectorOnIn(border.crosspoint, border, ps, start: start)
                    }
                }
                border.commit()
            }
            loadBorder(s.start, sd.start, start: true)
            loadBorder(s.end, sd.end, start: false)
            if let rows = sd.rows {
                var rs: [AbstractRow] = []
                for r in rows where r.count == 2 {
                    if let q = engine.qualifier(named: r[0]), let e = engine.element(named: r[1], qualifierId: q.id),
                       let row = nd.findRow(globalId: e.id) {
                        rs.append(row)
                    }
                }
                if !rs.isEmpty, let st = nd.createRow(parent: nd.baseStream, element: true) as? NStream {
                    st.setRows(rs)
                    s.setThisStream(st)
                }
            }
        }
        for (s, pts) in created { s.sectorPointPersistents = pts }
        ma.refactor.saveToFunction()
    }

    /// Box names of the template (Diagram Templates dialog, right table).
    public var functionNames: [String] { boxes.map { $0.name } }
}
