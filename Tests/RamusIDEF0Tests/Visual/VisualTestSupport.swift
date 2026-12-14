// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Helpers for the Visual (diagram editor) tests.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

enum VisualTestSupport {
    /// A new document with one IDEF0 model (Core.Text name attribute, like NewProjectDialog).
    static func newModel() -> (RamusDocument, Qualifier, ModelDataPlugin) {
        let doc = IDEF0TestSupport.newDocument()
        let engine = doc.engine
        engine.startUserTransaction()
        let q = engine.createQualifier()
        q.name = "Test model"
        let name = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        name.name = "Name"
        engine.updateAttribute(name)
        q.attributes.append(name)
        q.attributeForName = name.id
        engine.updateQualifier(q)
        IDEF0Plugin.installFunctionAttributes(q, engine: engine)
        engine.commitUserTransaction()
        return (doc, q, IDEF0Models.dataPlugin(q, engine: engine))
    }

    /// Canonical text of everything the diagram editor stores for a model (boxes, sectors with
    /// borders/points/properties/visuals, streams, texts) — used for undo/redo and save/reopen checks.
    static func snapshot(_ engine: Engine, model: Qualifier) -> String {
        let dp = IDEF0Models.dataPlugin(model, engine: engine)
        let nd = dp.nDataPlugin
        guard let root = dp.baseFunction else { return "" }
        var out: [String] = []
        func f(_ d: Double) -> String { String(format: "%.4f", d) }
        func r(_ b: FRectangle?) -> String { b.map { "[\(f($0.x)),\(f($0.y)),\(f($0.width)),\(f($0.height))]" } ?? "nil" }
        for fn in IDEF0Models.allFunctions(root) {
            out.append("F \(fn.elementId) p=\(fn.parentRow?.elementId ?? -1) '\(fn.name)' t=\(fn.type) b=\(r(fn.storedBounds)) "
                       + "bg=\(fn.background?.argb ?? 0) fg=\(fn.foreground?.argb ?? 0) font=\(fn.font?.description ?? "-") "
                       + "dt=\(fn.decompositionType) link=\(fn.link) st=\(fn.status.type) code=\(FunctionCodes.idef0Kod(fn))")
            for t in fn.textLabels {
                out.append("  T '\(t.text ?? "")' [\(f(t.x)),\(f(t.y)),\(f(t.width)),\(f(t.height))]")
            }
        }
        for s in nd.allSectors where s.function?.qualifierId == model.id || s.function == nil {
            func border(_ b: NSectorBorder) -> String {
                "bt=\(b.borderType) ft=\(b.functionType) f=\(b.function?.elementId ?? -1) c=\(b.crosspoint?.globalId ?? -1) ts=\(b.tunnelSoft)"
            }
            let st = s.stream
            out.append("S \(s.elementId) fn=\(s.function?.elementId ?? -1) [\(border(s.start))] [\(border(s.end))] "
                       + "stream=\(st?.elementId ?? -1) '\(s.name ?? "")' rows=\((st?.added ?? []).map { $0.elementId }) "
                       + "alt='\(s.alternativeText)' show=\(s.isShowText) cs=\(s.createState)")
            out.append("  P " + s.sectorPointPersistents.map { "(\(f($0.xPosition)),\(f($0.yPosition)),\($0.pointType),\($0.xOrdinateId),\($0.yOrdinateId))" }.joined(separator: " "))
            let p = s.sectorProperties
            out.append("  Q text=\(p.showText) [\(f(p.textX)),\(f(p.textY)),\(f(p.textWidth)),\(f(p.textHieght))] tilda=\(p.showTilda) \(f(p.tildaPos)) tr=\(p.transparent)")
            let v = s.visualState
            out.append("  V \(v.strokeKind ?? "-") \(v.strokeWidth ?? -1) \(v.strokeType ?? -1) \(v.fontName ?? "-") \(v.fontSize ?? -1) \(v.color ?? 0) blob=\(s.visualAttributes.count)")
        }
        return out.joined(separator: "\n")
    }

    /// Asserts the structural invariants of a render model: orthogonal polylines, box-bound ends
    /// on the box side, frame ends inside the client area.
    static func checkRenderModel(_ m: DiagramRenderModel, _ editor: DiagramEditor, file: StaticString = #filePath, line: UInt = #line,
                                 context: String) {
        let boxes = Dictionary(m.boxes.map { ($0.functionId, $0.bounds) }, uniquingKeysWith: { a, _ in a })
        for a in m.arrows {
            XCTAssertGreaterThanOrEqual(a.points.count, 2, context, file: file, line: line)
            for i in 1..<a.points.count {
                let p = a.points[i - 1], q = a.points[i]
                XCTAssertTrue(abs(p.x - q.x) < 1e-6 || abs(p.y - q.y) < 1e-6,
                              "non-orthogonal segment \(p) -> \(q) in sector \(a.sectorId) (\(context))", file: file, line: line)
            }
            guard let ps = editor.refactor.sectors.first(where: { $0.sector.elementId == a.sectorId }) else { continue }
            for (b, pt) in [(ps.sector.start!, a.points.first!), (ps.sector.end!, a.points.last!)] {
                guard let fid = b.function?.elementId, let r = boxes[fid] else { continue }
                let tol = 0.51
                switch b.functionType {
                case IDEF0Side.left: XCTAssertEqual(pt.x, r.left, accuracy: tol, "\(context) sector \(a.sectorId) left side", file: file, line: line)
                case IDEF0Side.right: XCTAssertEqual(pt.x, r.right, accuracy: tol, "\(context) sector \(a.sectorId) right side", file: file, line: line)
                case IDEF0Side.top: XCTAssertEqual(pt.y, r.top, accuracy: tol, "\(context) sector \(a.sectorId) top side", file: file, line: line)
                case IDEF0Side.bottom: XCTAssertEqual(pt.y, r.bottom, accuracy: tol, "\(context) sector \(a.sectorId) bottom side", file: file, line: line)
                default: break
                }
                if b.functionType == IDEF0Side.left || b.functionType == IDEF0Side.right {
                    XCTAssertTrue(pt.y >= r.top - tol && pt.y <= r.bottom + tol, "\(context) sector \(a.sectorId) y on side", file: file, line: line)
                } else if b.functionType >= 0 {
                    XCTAssertTrue(pt.x >= r.left - tol && pt.x <= r.right + tol, "\(context) sector \(a.sectorId) x on side", file: file, line: line)
                }
            }
        }
    }
}
