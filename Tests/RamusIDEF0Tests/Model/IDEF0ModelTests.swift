// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class IDEF0SchemaTests: XCTestCase {
    static let persistents: [Persistent.Type] = [
        AnyToAnyPersistent.self, ColorPersistent.self, DecompositionTypePersistent.self, FRectanglePersistent.self,
        FontPersistent.self, FunctionOunerPersistent.self, FunctionTypePersistent.self,
        IDEF0ModelPreferencesPersistent.self, ReaderPersistent.self, SectorBorderPersistent.self, SectorPersistent.self,
        SectorPointPersistent.self, SectorPropertiesPersistent.self, StatusPersistent.self, TextLabelPersistent.self,
        VisualDataPersisitent.self, DFDSName.self,
    ]

    func testSchemasValid() {
        for p in IDEF0SchemaTests.persistents {
            XCTAssertEqual(p.schema.validationErrors, [], "\(p)")
            XCTAssertTrue(p.schema.javaClassName.hasPrefix("com.ramussoft.idef0.attribute."))
        }
        XCTAssertEqual(SectorPointPersistent.schema.field(named: "xOrdinateId")?.databaseName, "x_ordinate_id")
        XCTAssertEqual(TextLabelPersistent.schema.tableType, .oneToMany)
        XCTAssertEqual(VisualDataPersisitent.schema.tableName, "visual_datas")
        XCTAssertEqual(FunctionOunerPersistent.schema.tableName, "function_ouners")
    }

    /// Field names, ids, types and flags must match data/persistent_fields.xml of the fixtures.
    func testSchemasMatchFixtureMetadata() throws {
        let doc = try IDEF0TestSupport.open(IDEF0TestSupport.fixture("Model example.rsf"))
        defer { doc.close() }
        _ = doc
        // The engine rebuilt its metadata from the file; compare with our schemas via a fresh
        // parse of the XML inside the archive (unzip -p).
        let url = IDEF0TestSupport.fixture("Model example.rsf")
        func entry(_ name: String) throws -> String {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            p.arguments = ["-p", url.path, name]
            let pipe = Pipe()
            p.standardOutput = pipe
            try p.run()
            let d = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(decoding: d, as: UTF8.self)
        }
        func rows(_ xml: String) -> [[String: String]] {
            let rowRe = try! NSRegularExpression(pattern: "<row>(.*?)</row>")
            let fRe = try! NSRegularExpression(pattern: "<f id=\"(\\d+)\">(.*?)</f>")
            let ns = xml as NSString
            return rowRe.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map { m in
                let r = ns.substring(with: m.range(at: 1)) as NSString
                var d: [String: String] = [:]
                for f in fRe.matches(in: r as String, range: NSRange(location: 0, length: r.length)) {
                    d[r.substring(with: f.range(at: 1))] = r.substring(with: f.range(at: 2))
                }
                return d
            }
        }
        var classById: [String: String] = [:]
        for r in rows(try entry("data/persistents.xml")) { classById[r["0"]!] = r["3"] }
        var checked = 0
        for r in rows(try entry("data/persistent_fields.xml")) {
            guard let cls = classById[r["1"]!],
                  let type = IDEF0SchemaTests.persistents.first(where: { $0.schema.javaClassName == cls }) else { continue }
            let field = try XCTUnwrap(type.schema.field(named: r["2"]!), "\(cls).\(r["2"]!)")
            XCTAssertEqual(field.databaseName, r["3"])
            XCTAssertEqual(field.fieldId, Int(r["4"]!))
            XCTAssertEqual(field.type.rawValue, Int(r["6"]!), "\(cls).\(field.name)")
            XCTAssertEqual(field.isAutoset, r["7"] == "TRUE")
            XCTAssertEqual(field.isPrimary, r["8"] == "TRUE", "\(cls).\(field.name)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 50)
    }

    func testDataLoaderRoundTrip() {
        let memory = MemoryData()
        let s = DataSaver()
        s.saveInteger(-5)
        s.saveLong(1 << 40)
        s.saveDouble(1.5)
        s.saveString("Привіт")
        s.saveFont(FontSpec(name: "Dialog", style: 1, size: 12), memory)
        s.saveColor(RGBA(r: 1, g: 2, b: 3), memory)
        s.saveColor(RGBA(r: 1, g: 2, b: 3), memory)
        s.saveStroke(.way(type: 1), memory)
        s.saveStroke(.basic(width: 2, endCap: 0, lineJoin: 1, miterLimit: 10, dash: [4, 2], dashPhase: 0), memory)
        let l = DataLoader(s.data)
        let m2 = MemoryData()
        XCTAssertEqual(l.readInteger(), -5)
        XCTAssertEqual(l.readLong(), 1 << 40)
        XCTAssertEqual(l.readDouble(), 1.5)
        XCTAssertEqual(l.readString(), "Привіт")
        XCTAssertEqual(l.readFont(m2), FontSpec(name: "Dialog", style: 1, size: 12))
        XCTAssertEqual(l.readColor(m2), RGBA(r: 1, g: 2, b: 3))
        XCTAssertEqual(l.readColor(m2), RGBA(r: 1, g: 2, b: 3))
        XCTAssertEqual(l.readStroke(m2), .way(type: 1))
        XCTAssertEqual(l.readStroke(m2), .basic(width: 2, endCap: 0, lineJoin: 1, miterLimit: 10, dash: [4, 2], dashPhase: 0))
        XCTAssertTrue(l.isAtEnd)
        XCTAssertEqual(RGBA(rgb: -1).argb, -1)
        XCTAssertEqual(RGBA(argb: 0x10FF0000).alpha, 0x10)
        XCTAssertEqual(FRectangle.transform(10, 3), 9)
        XCTAssertEqual(FRectangle.transform(11, 3), 12)
    }
}

final class IDEF0EditingTests: XCTestCase {
    private func makeModel(_ engine: TransactionalEngine) -> (Qualifier, ModelDataPlugin) {
        engine.startUserTransaction()
        let q = engine.createQualifier()
        q.name = "Test model"
        // like Java NewProjectDialog: a Core.Text name attribute
        let name = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        name.name = "Name"
        engine.updateAttribute(name)
        q.attributes.append(name)
        q.attributeForName = name.id
        engine.updateQualifier(q)
        IDEF0Plugin.installFunctionAttributes(q, engine: engine)
        engine.commitUserTransaction()
        return (q, IDEF0Models.dataPlugin(q, engine: engine))
    }

    func testCreateModelFunctionsArrowsAndRoundTrip() throws {
        let doc = IDEF0TestSupport.newDocument()
        defer { doc.close() }
        let engine = doc.engine
        XCTAssertNotNil(IDEF0Plugin.baseFunctions(engine))
        XCTAssertNotNil(IDEF0Plugin.baseSectorQualifier(engine))
        let (model, dp) = makeModel(engine)
        XCTAssertTrue(IDEF0Plugin.isFunction(model))
        XCTAssertEqual(IDEF0Models.models(engine).map { $0.name }, ["Test model"])
        let root = try XCTUnwrap(dp.baseFunction)
        XCTAssertEqual(root.name, "Test model")

        engine.startUserTransaction()
        let a0 = try XCTUnwrap(dp.createFunction(parent: root, type: FunctionType.process))
        a0.setName("Do business")
        let a1 = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        a1.setName("Plan")
        a1.bounds = FRectangle(50, 50, 100, 60)
        let a2 = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        a2.setName("Act")
        a2.bounds = FRectangle(300, 200, 100, 60)
        engine.commitUserTransaction()

        XCTAssertEqual(root.childFunctions.count, 1)
        XCTAssertEqual(a0.childFunctions.map { $0.name }, ["Plan", "Act"])
        XCTAssertEqual(FunctionCodes.idef0Kod(a0), "A0")
        XCTAssertEqual(FunctionCodes.idef0Kod(a2), "A2")
        XCTAssertEqual(a1.background, IDEF0Defaults.functionalBlockColor)
        XCTAssertEqual(a1.status, Status())

        // moving A2 left of A1 renumbers (sibling order follows x)
        engine.startUserTransaction()
        a2.bounds = FRectangle(10, 200, 100, 60)
        engine.commitUserTransaction()
        XCTAssertEqual(a0.childFunctions.map { $0.name }, ["Act", "Plan"])
        XCTAssertEqual(FunctionCodes.idef0Kod(a2), "A1")
        engine.startUserTransaction()
        a2.bounds = FRectangle(300, 200, 100, 60)
        engine.commitUserTransaction()

        // an arrow A1 (right side) -> A2 (left side) on A0's diagram, named "Plan data"
        engine.startUserTransaction()
        let nd = dp.nDataPlugin
        let sector = nd.createSector()
        sector.setFunction(a0)
        sector.start.setFunctionA(a1)
        sector.start.setFunctionTypeA(IDEF0Side.right)
        sector.start.commit()
        sector.end.setFunctionA(a2)
        sector.end.setFunctionTypeA(IDEF0Side.left)
        sector.end.commit()
        let stream = try XCTUnwrap(nd.createRow(parent: nd.baseStream, element: true) as? NStream)
        stream.setName("Plan data")
        sector.setThisStream(stream)
        let refactor = SectorRefactor(dataPlugin: nd)
        refactor.loadFromFunction(a0)
        let pa = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: Ordinate(type: Ordinate.typeY))
        pa.x = 150; pa.y = 80
        let pb = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: Ordinate(type: Ordinate.typeY))
        pb.x = 300; pb.y = 230
        let ps = PaintSector(sector: sector, a: pa, b: pb, refactor: refactor)
        refactor.addSector(ps)
        ps.label?.bounds = FRectangle(200, 60, 60, 20)
        ps.color = RGBA(r: 255, g: 0, b: 0)
        ps.saveVisual()
        refactor.saveToFunction()
        engine.commitUserTransaction()

        XCTAssertEqual(a0.sectors.count, 1)
        let d = IDEF0Models.diagram(a0)
        XCTAssertEqual(d.refactor.loadVersion, SectorRefactor.binVersion)
        XCTAssertEqual(d.arrows.count, 1)
        let arrow = d.arrows[0]
        XCTAssertEqual(arrow.labelText, "Plan data")
        XCTAssertEqual(arrow.points.first, FloatPoint(150, 80))
        XCTAssertEqual(arrow.points.last, FloatPoint(300, 230))
        XCTAssertEqual(arrow.endArrowHead?.side, IDEF0Side.left)
        XCTAssertEqual(arrow.color, RGBA(r: 255, g: 0, b: 0))
        XCTAssertEqual(arrow.label?.bounds, FRectangle(200, 60, 60, 20))
        let matrix = MatrixProjectionIDEF0(type: IDEF0Side.left)
        XCTAssertEqual(matrix.left(a2).map { $0.name }, ["Plan data"])

        // split / join keep the topology consistent
        engine.startUserTransaction()
        let second = sector.splitSector()
        engine.commitUserTransaction()
        let cp = try XCTUnwrap(sector.end.crosspoint)
        XCTAssertTrue(cp === second.start.crosspoint)
        XCTAssertEqual(second.end.function, a2)
        XCTAssertNil(sector.end.function)
        XCTAssertEqual(second.stream, stream)
        XCTAssertTrue(cp.isRemoveable)
        engine.startUserTransaction()
        sector.joinSector(second)
        engine.commitUserTransaction()
        // Java quirk kept: joinSector copies the far end's binding only when it has a crosspoint.
        XCTAssertNil(sector.end.crosspoint)
        XCTAssertNil(nd.findSector(globalId: second.elementId))
        engine.startUserTransaction()
        sector.end.setFunctionA(a2)
        sector.end.setFunctionTypeA(IDEF0Side.left)
        sector.end.commit()
        engine.commitUserTransaction()
        XCTAssertEqual(sector.end.function, a2)

        // save as .rsf and reopen with a fresh engine
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("idef0-roundtrip-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try doc.save(to: tmp)
        let doc2 = try IDEF0TestSupport.open(tmp)
        defer { doc2.close() }
        let model2 = try XCTUnwrap(IDEF0Models.models(doc2.engine).first)
        let root2 = try XCTUnwrap(IDEF0Models.root(model2, engine: doc2.engine))
        let a0b = try XCTUnwrap(root2.childFunctions.first)
        XCTAssertEqual(a0b.name, "Do business")
        XCTAssertEqual(a0b.childFunctions.map { $0.name }, ["Plan", "Act"])
        XCTAssertEqual(a0b.childFunctions[1].bounds, FRectangle(300, 200, 100, 60))
        let d2 = IDEF0Models.diagram(a0b)
        XCTAssertEqual(d2.arrows.count, 1)
        XCTAssertEqual(d2.arrows[0].labelText, "Plan data")
        XCTAssertEqual(d2.arrows[0].end.functionSide, IDEF0Side.left)
        XCTAssertEqual(d2.arrows[0].color, RGBA(r: 255, g: 0, b: 0))
        XCTAssertEqual(d2.arrows[0].points.first, FloatPoint(150, 80))
    }

    func testOldFormatDiagramConvertsToFormat3() throws {
        let doc = try IDEF0TestSupport.open(IDEF0TestSupport.fixture("Model example.rsf"))
        defer { doc.close() }
        let engine = doc.engine
        let model = try XCTUnwrap(IDEF0Models.models(engine).first)
        let a0 = try XCTUnwrap(IDEF0Models.root(model, engine: engine)?.childFunctions.first)
        let before = IDEF0Models.diagram(a0)
        engine.startUserTransaction()
        before.refactor.saveToFunction()
        engine.commitUserTransaction()
        let after = IDEF0Models.diagram(a0)
        XCTAssertEqual(after.refactor.loadVersion, 3)
        XCTAssertEqual(after.arrows.count, before.arrows.count)
        func key(_ a: DiagramArrow) -> String { "\(a.sector.elementId)" }
        let b = Dictionary(uniqueKeysWithValues: before.arrows.map { (key($0), $0) })
        for a in after.arrows {
            let o = try XCTUnwrap(b[key(a)])
            XCTAssertEqual(a.points, o.points)
            XCTAssertEqual(a.label?.bounds, o.label?.bounds)
            XCTAssertEqual(a.showTilda, o.showTilda)
            XCTAssertEqual(a.color, o.color)
        }
    }

    func testModelLetterAndDiagramMetrics() throws {
        let doc = IDEF0TestSupport.newDocument()
        defer { doc.close() }
        let engine = doc.engine
        let (_, dp) = makeModel(engine)
        let root = try XCTUnwrap(dp.baseFunction)
        engine.startUserTransaction()
        let a0 = try XCTUnwrap(dp.createFunction(parent: root, type: FunctionType.process))
        let a1 = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        let ext = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.externalReference))
        let opts = ProjectOptions()
        opts.modelLetter = "B"
        dp.projectOptions = opts
        engine.commitUserTransaction()
        XCTAssertEqual(FunctionCodes.idef0Kod(root), "B-0")
        XCTAssertEqual(FunctionCodes.idef0Kod(a1), "B1")
        XCTAssertEqual(a0.realChildCount, 1)
        XCTAssertEqual(ext.id, 1) // DFD objects do not advance the numbering
        XCTAssertEqual(DiagramMetrics(pageSize: "A3").clientWidth, 1600)
        XCTAssertEqual(DiagramMetrics(pageSize: "A4x2").clientWidth, 1600)
        XCTAssertEqual(DiagramMetrics(pageSize: "A4").clientHeight, 555 - 111, accuracy: 0.001)
    }

    func testTunnelStubOnChildDiagram() throws {
        let doc = IDEF0TestSupport.newDocument()
        defer { doc.close() }
        let engine = doc.engine
        let (_, dp) = makeModel(engine)
        let root = try XCTUnwrap(dp.baseFunction)
        engine.startUserTransaction()
        let a0 = try XCTUnwrap(dp.createFunction(parent: root, type: FunctionType.process))
        let a1 = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        a1.bounds = FRectangle(100, 100, 120, 80)
        _ = try XCTUnwrap(dp.createFunction(parent: a1, type: FunctionType.process))
        let nd = dp.nDataPlugin
        // frame (left) -> A1 left side, on A0's diagram, end at a crosspoint
        let sector = nd.createSector()
        sector.setFunction(a0)
        sector.start.setBorderTypeA(IDEF0Side.left)
        sector.start.commit()
        sector.end.setFunctionA(a1)
        sector.end.setFunctionTypeA(IDEF0Side.left)
        sector.end.setCrosspointA(nd.createCrosspoint())
        sector.end.commit()
        let refactor = SectorRefactor(dataPlugin: nd)
        refactor.loadFromFunction(a0)
        let y = Ordinate(type: Ordinate.typeY)
        y.position = 140
        let pa = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: y)
        pa.x = 7
        let pb = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: y)
        pb.x = 100
        let ps = PaintSector(sector: sector, a: pa, b: pb, refactor: refactor)
        refactor.addSector(ps)
        let stub = try XCTUnwrap(refactor.createSectorOnIn(ps, start: false))
        refactor.saveToFunction()
        engine.commitUserTransaction()
        XCTAssertEqual(stub.function, a1)
        XCTAssertEqual(stub.createState, -1) // saved paint part resets the create state
        // the child-diagram stub continues the arrow from the child's LEFT frame side
        XCTAssertTrue(stub.start.crosspoint === sector.end.crosspoint)
        XCTAssertEqual(stub.start.borderType, IDEF0Side.left)
        let d = IDEF0Models.diagram(a1)
        XCTAssertEqual(d.arrows.count, 1)
        let a = d.arrows[0]
        XCTAssertEqual(a.points.count, 2)
        XCTAssertEqual(a.points[0].y, a.points[1].y)
        XCTAssertEqual(a.start.borderSide, IDEF0Side.left)
        XCTAssertEqual(a.points[0].x, IDEF0Defaults.partSpace)
        XCTAssertTrue(sector.end.crosspoint!.isDLevel)
        // the parent arrow's end shows a tunnel only when configured
        XCTAssertEqual(IDEF0Models.diagram(a0).arrows[0].end.tunnel, CrosspointConstants.tunnelNone)
    }
}
