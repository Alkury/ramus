// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.MovingArea.addLevel(),
// removeLevel(), checkRemoveLevelFunction(Function) (popup "Add level" / "Remove level" of an
// activity box, IDEFPanel.addLevel/removeLevel) and their texts from
// idef0-common/src/main/resources/resources/clasificators*.properties.

import Foundation
import RamusCore

/// Why `addLevel` / `removeLevel` refused to run. `resourceKey` is the Java ResourceLoader key of
/// the message Java showed with `JOptionPane.showMessageDialog` (texts: `LevelEditingStrings`).
public enum LevelEditError: Error, Hashable {
    /// "MovingArea.functionHaveNotOneChild": Remove level needs exactly one box on the box's diagram.
    case functionHaveNotOneChild
    /// "MovingArea.functionIsLocked".
    case functionIsLocked
    /// "MovingArea.removingLevelSectorError": an arrow of the box's diagram is not a plain
    /// frame <-> single-box connection on the matching side.
    case removingLevelSectorError

    public var resourceKey: String {
        switch self {
        case .functionHaveNotOneChild: return "MovingArea.functionHaveNotOneChild"
        case .functionIsLocked: return "MovingArea.functionIsLocked"
        case .removingLevelSectorError: return "MovingArea.removingLevelSectorError"
        }
    }

    /// The message in the current language (`LevelEditingStrings.language`).
    public var localizedMessage: String { LevelEditingStrings.string(resourceKey) }
}

/// The Java texts of Add level / Remove level (en = clasificators.properties, ru, uk).
public enum LevelEditingStrings {
    /// "en", "ru" or "uk"; nil = from `Locale.preferredLanguages` (fallback "en").
    nonisolated(unsafe) public static var language: String?

    /// Keys: "IDEF0Panel.addLevel", "IDEF0Panel.removeLevel", "MovingArea.addingLevelWarning",
    /// "MovingArea.removingLevelWarning", "MovingArea.functionHaveNotOneChild",
    /// "MovingArea.functionIsLocked", "MovingArea.removingLevelSectorError",
    /// "MovingArea.cantRemoveFunctionByRemovingLevel", "MovingArea.context", "warning".
    public static let table: [String: [String: String]] = [
        "en": [
            "IDEF0Panel.addLevel": "Add level",
            "IDEF0Panel.removeLevel": "Remove level",
            "MovingArea.addingLevelWarning": "You are going to add level, continue?",
            "MovingArea.removingLevelWarning": "You are going to remove level, continue?",
            "MovingArea.functionHaveNotOneChild": "Activity box has not a one child.",
            "MovingArea.functionIsLocked": "Activity is locked",
            "MovingArea.removingLevelSectorError": "Removing level sector error",
            "MovingArea.cantRemoveFunctionByRemovingLevel": "\u{0421}an't remove function by removing level",
            "MovingArea.context": "context",
            "warning": "Warning",
        ],
        "ru": [
            "IDEF0Panel.addLevel": "Добавить уровень",
            "IDEF0Panel.removeLevel": "Удалить уровень",
            "MovingArea.addingLevelWarning": "Вы пытаетесь добавить уровень. Продолжить?",
            "MovingArea.removingLevelWarning": "Вы пытаетесь удалить уровень декомпозиции. Продолжить?",
            "MovingArea.functionHaveNotOneChild": "На контексте функционального блока находится более одного функционального блока",
            "MovingArea.functionIsLocked": "Функциональный блок заблокирован",
            "MovingArea.removingLevelSectorError": "На контексте стрелки размещены неверно",
            "MovingArea.cantRemoveFunctionByRemovingLevel": "Невозможно удалить функциональный блок во время понижения уровня",
            "MovingArea.context": "контекст",
            "warning": "Предупреждение",
        ],
        "uk": [
            "IDEF0Panel.addLevel": "Додати рівень",
            "IDEF0Panel.removeLevel": "Видалити рівень",
            "MovingArea.addingLevelWarning": "Ви додаєте рівень, продовжити?",
            "MovingArea.removingLevelWarning": "Ви намагаєтесь видалити рівень декомпозиції. Продовжити?",
            "MovingArea.functionHaveNotOneChild": "На контексті функціонального блоку знаходиться не один функціональний блок.",
            "MovingArea.functionIsLocked": "Функціональний блок заблокований",
            "MovingArea.removingLevelSectorError": "На контексті стрілки розміщені невірно.",
            "MovingArea.cantRemoveFunctionByRemovingLevel": "Неможливо видалити функціональний блок під час пониження рівня.",
            "MovingArea.context": "контекст",
            "warning": "Попередження",
        ],
    ]

    /// The effective language code.
    public static var currentLanguage: String {
        if let l = language, table[l] != nil { return l }
        for p in Locale.preferredLanguages {
            let code = String(p.prefix(2)).lowercased()
            if table[code] != nil { return code }
        }
        return "en"
    }

    /// Text of `key` in `language` (default: `currentLanguage`); falls back to English, then the key.
    public static func string(_ key: String, language: String? = nil) -> String {
        let l = language ?? currentLanguage
        return table[l]?[key] ?? table["en"]?[key] ?? key
    }
}

extension DiagramEditor {
    // MARK: Add level (Java MovingArea.addLevel)

    /// Java `MovingArea.addLevel()` (box popup "Add level", after the UI confirmed
    /// "MovingArea.addingLevelWarning"): inserts a new box *n* between the box `functionId` (*f*)
    /// and its diagram. *n* takes over f's name, look, bounds, children and arrows; f is renamed
    /// "<name> (context)" and its diagram now shows only *n*, with one frame arrow per arrow that
    /// touches f on its parent diagram (linked to the parent arrow and to n's old frame stub).
    /// One undo step.
    public func addLevel(functionId: Int) throws {
        ensureFresh()
        if isReadOnly { return }
        guard let f = findFunction(functionId), let p = f.parentRow as? NFunction else { return }
        if f.isLocked { throw LevelEditError.functionIsLocked }
        edit { addLevelBody(f, parent: p) }
        reload()
    }

    private func addLevelBody(_ f: NFunction, parent p: NFunction) {
        _ = f.lock()
        let childs = f.childFunctions
        guard let n = dataPlugin.createRow(parent: f, element: true) as? NFunction else { return }
        n.sectorData = f.sectorData
        // Deviation: Java's sector data held the free texts before format 3; they now live in
        // TEXT_LABELS and Java lost them here. They move with the diagram like the arrows do.
        n.textLabels = f.textLabels
        n.bounds = f.bounds
        n.background = f.background
        n.foreground = f.foreground
        n.setName(f.name)
        n.decompositionType = f.decompositionType
        n.type = f.type
        f.setName(f.name + " (" + LevelEditingStrings.string("MovingArea.context") + ")")
        n.font = f.font
        f.sectorData = Data()
        let r = SectorRefactor(dataPlugin: nDataPlugin, metrics: DiagramMetrics(pageSize: f.pageSize))
        let width = r.metrics.clientWidth, height = r.metrics.clientHeight
        let space = IDEF0Defaults.partSpace
        for c in childs { c.setParentRow(n) }
        f.clearSectorsBuffer()
        for s in f.sectors { s.setFunction(n) }

        p.clearSectorsBuffer()
        let srs = p.sectors
        var cnts = [0, 0, 0, 0]
        var poses = [0.0, 0.0, 0.0, 0.0]
        var hs = [0.0, 0.0, 0.0, 0.0]
        for sector in srs {
            if f == sector.start.function { cnts[IDEF0Side.right] += 1 }
            if f == sector.end.function, (0..<4).contains(sector.end.functionType) { cnts[sector.end.functionType] += 1 }
        }
        let nb = n.bounds
        for i in 0..<4 {
            if cnts[i] > 0 {
                hs[i] = (i == IDEF0Side.left || i == IDEF0Side.right) ? nb.height / Double(cnts[i]) : nb.width / Double(cnts[i])
            }
            poses[i] = hs[i] / 2
        }

        for sector in srs {
            if f == sector.start.function {
                let c = sector.start.crosspoint
                let so = c?.opposite(sector).last
                let s = nDataPlugin.createSector()
                s.setThisStream(SectorRefactor.cloneStream(sector.stream, nDataPlugin))
                s.visualAttributes = sector.visualAttributes
                s.setFunction(f)
                let x1 = Ordinate(type: Ordinate.typeX), x2 = Ordinate(type: Ordinate.typeX)
                x1.position = nb.x + nb.width
                x2.position = width - space
                let y = Ordinate(type: Ordinate.typeY)
                y.position = nb.y + poses[IDEF0Side.right]
                poses[IDEF0Side.right] += hs[IDEF0Side.right]
                let ps = PaintSector(sector: s, a: Point(xOrdinate: x1, yOrdinate: y), b: Point(xOrdinate: x2, yOrdinate: y),
                                     refactor: nil)
                r.addSector(ps)
                let cp = nDataPlugin.createCrosspoint()
                if let so = so {
                    so.end.setCrosspointA(cp)
                    so.end.commit()
                }
                s.end.setCrosspointA(c)
                s.start.setCrosspointA(cp)
                s.start.setFunctionA(n)
                s.start.setFunctionTypeA(IDEF0Side.right)
                s.end.setBorderTypeA(IDEF0Side.right)
                s.start.commit()
                s.end.commit()
            }
            if f == sector.end.function {
                let et = sector.end.functionType
                let c = sector.end.crosspoint
                let ss = c?.opposite(sector) ?? []
                var so: NSector?
                for e in ss {
                    so = e
                    e.setFunction(n)
                }
                let s = nDataPlugin.createSector()
                s.setThisStream(SectorRefactor.cloneStream(sector.stream, nDataPlugin))
                s.visualAttributes = sector.visualAttributes
                s.setFunction(f)
                if et == IDEF0Side.left {
                    let x1 = Ordinate(type: Ordinate.typeX), x2 = Ordinate(type: Ordinate.typeX)
                    x2.position = nb.x
                    x1.position = space
                    let y = Ordinate(type: Ordinate.typeY)
                    y.position = nb.y + poses[et]
                    r.addSector(PaintSector(sector: s, a: Point(xOrdinate: x1, yOrdinate: y), b: Point(xOrdinate: x2, yOrdinate: y),
                                            refactor: nil))
                } else if et == IDEF0Side.top {
                    let y1 = Ordinate(type: Ordinate.typeY), y2 = Ordinate(type: Ordinate.typeY)
                    y2.position = nb.y
                    y1.position = space
                    let x = Ordinate(type: Ordinate.typeX)
                    x.position = nb.x + poses[et]
                    r.addSector(PaintSector(sector: s, a: Point(xOrdinate: x, yOrdinate: y1), b: Point(xOrdinate: x, yOrdinate: y2),
                                            refactor: nil))
                } else if et == IDEF0Side.bottom {
                    let y1 = Ordinate(type: Ordinate.typeY), y2 = Ordinate(type: Ordinate.typeY)
                    y2.position = nb.y + nb.height
                    // Java: PART_SPACE + getDoubleHeight() (below the client area, as in Java).
                    y1.position = space + height
                    let x = Ordinate(type: Ordinate.typeX)
                    x.position = nb.x + poses[et]
                    r.addSector(PaintSector(sector: s, a: Point(xOrdinate: x, yOrdinate: y1), b: Point(xOrdinate: x, yOrdinate: y2),
                                            refactor: nil))
                }
                if (0..<4).contains(et) { poses[et] += hs[et] }
                let cp = nDataPlugin.createCrosspoint()
                if let so = so {
                    so.start.setCrosspointA(cp)
                    so.setFunction(n)
                    so.start.commit()
                }
                s.start.setCrosspointA(c)
                s.end.setCrosspointA(cp)
                s.end.setFunctionA(n)
                s.end.setFunctionTypeA(et)
                s.start.setBorderTypeA(et)
                s.start.commit()
                s.end.commit()
            }
        }
        r.saveToFunction(f)
        f.clearSectorsBuffer()
        n.clearSectorsBuffer()
        f.unlock()
    }

    // MARK: Remove level (Java MovingArea.removeLevel)

    /// Java `checkRemoveLevelFunction(Function)`: every arrow of the diagram that shows `context`
    /// joins `context` to the frame on the same side (frame side == box side).
    func checkRemoveLevelFunction(_ context: NFunction) -> Bool {
        guard let f = context.parentRow as? NFunction else { return false }
        f.clearSectorsBuffer()
        for sector in f.sectors {
            if context == sector.start.function {
                if sector.end.borderType != sector.start.functionType { return false }
            } else if context == sector.end.function {
                if sector.start.borderType != sector.end.functionType { return false }
            } else {
                return false
            }
        }
        return true
    }

    /// Whether Remove level would be refused, without changing anything (nil = allowed).
    public func removeLevelProblem(functionId: Int) -> LevelEditError? {
        guard let f = findFunction(functionId) else { return nil }
        if f.childFunctions.count != 1 { return .functionHaveNotOneChild }
        let c = f.childFunctions[0]
        if f.isLocked || c.isLocked { return .functionIsLocked }
        if !checkRemoveLevelFunction(c) { return .removingLevelSectorError }
        return nil
    }

    /// Java `MovingArea.removeLevel()` (box popup "Remove level", after the UI confirmed
    /// "MovingArea.removingLevelWarning"): the inverse of `addLevel`. The box `functionId` (*f*)
    /// must have exactly one child *c* whose diagram arrows all run straight between *c* and the
    /// frame; those arrows are dropped (the inner arrows of *c* are re-linked to f's parent
    /// arrows), *c*'s arrows, texts and children move to f and *c* is deleted. One undo step.
    /// If *c* cannot be deleted, the rest is kept and the request
    /// `.message("MovingArea.cantRemoveFunctionByRemovingLevel")` is raised (as Java did).
    public func removeLevel(functionId: Int) throws {
        ensureFresh()
        if isReadOnly { return }
        guard let f = findFunction(functionId) else { return }
        if let problem = removeLevelProblem(functionId: functionId) { throw problem }
        let c = f.childFunctions[0]
        var removed = true
        edit { removed = removeLevelBody(f, child: c) }
        if !removed { request(.message("MovingArea.cantRemoveFunctionByRemovingLevel")) }
        reload()
    }

    /// Drops a deleted sector from the in-memory crosspoint lists (Java left them stale until
    /// the next full refresh; the persisted model is the same).
    private func detachDeleted(_ s: NSector) {
        s.start.crosspoint?.removeData(s)
        s.end.crosspoint?.removeData(s)
        s.clearFunction()
    }

    private func removeLevelBody(_ f: NFunction, child c: NFunction) -> Bool {
        _ = f.lock()
        _ = c.lock()
        f.clearSectorsBuffer()
        let sectors = f.sectors
        for sector in sectors {
            let opp: NCrosspoint?
            let crosspoint: NCrosspoint?
            let cIsStart = c == sector.start.function
            if cIsStart {
                opp = sector.start.crosspoint
                crosspoint = sector.end.crosspoint
            } else {
                opp = sector.end.crosspoint
                crosspoint = sector.start.crosspoint
            }
            var o = opp?.opposite(sector).last
            struct X {
                var createState: Int
                var createPos: Double
                var stream: NStream?
                var visual: Data
                var sBorderType: Int
                var eBorderType: Int
                var points: [SectorPointPersistent]
                var properties: SectorPropertiesPersistent
            }
            var x: X?
            if let oo = o, oo.start.crosspoint == nil || oo.end.crosspoint == nil {
                x = X(createState: oo.createState, createPos: oo.createPos, stream: oo.stream, visual: oo.visualAttributes,
                      sBorderType: oo.start.borderType, eBorderType: oo.end.borderType,
                      points: oo.sectorPointPersistents, properties: oo.sectorProperties)
            }
            detachDeleted(sector)
            sector.remove()
            if let x = x {
                // Deviation: Java kept the old one-ended stub (an orphan drawn twice until reload).
                if let old = o {
                    detachDeleted(old)
                    old.remove()
                }
                let n = nDataPlugin.createSector()
                n.setCreateState(x.createState, pos: x.createPos)
                n.setThisStream(x.stream)
                n.visualAttributes = x.visual
                n.setFunction(c)
                n.start.setBorderTypeA(x.sBorderType)
                n.end.setBorderTypeA(x.eBorderType)
                n.start.commit()
                n.end.commit()
                // Deviation: Java did not copy the paint data, so a stub already saved on the
                // child diagram (create state -1) came back without points.
                n.sectorPointPersistents = x.points
                n.sectorProperties = x.properties
                o = n
            }
            if let o = o {
                if cIsStart {
                    o.end.setCrosspointA(crosspoint)
                    o.end.commit()
                } else {
                    o.start.setCrosspointA(crosspoint)
                    // Deviation: Java committed the *end* here, so the new start link was lost
                    // on reload.
                    o.start.commit()
                }
            }
        }
        c.clearSectorsBuffer()
        for sector in c.sectors { sector.setFunction(f) }
        f.sectorData = c.sectorData
        c.sectorData = Data()
        // Deviation (see addLevel): the free texts move with the diagram.
        f.textLabels = c.textLabels
        c.textLabels = []
        for c1 in c.childFunctions { c1.setParentRow(f) }
        c.unlock()
        let removed = nDataPlugin.removeRow(c)
        f.unlock()
        f.clearSectorsBuffer()
        return removed
    }
}
