// Part of Ramus for macOS, GPL-3.0.

import XCTest
@testable import RamusCore
@testable import RamusNet

final class WireTests: XCTestCase {
    func roundTrip(_ v: WireValue, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try WireValue.decode(v.encoded), v, file: file, line: line)
    }

    func testPrimitiveRoundTrips() {
        for i in [0, 1, -1, 63, -64, 64, 127, 128, 300, -300, Int.max, Int.min, 1 << 40] { roundTrip(.int(i)) }
        roundTrip(.null)
        roundTrip(.bool(true))
        roundTrip(.bool(false))
        roundTrip(.double(3.25))
        roundTrip(.double(-0.0))
        roundTrip(.string(""))
        roundTrip(.string("Привіт, світ — ✓"))
        roundTrip(.data(Data([0, 1, 2, 255])))
        roundTrip(.date(Date(timeIntervalSince1970: 1_700_000_000.5)))
        roundTrip(.array([.int(1), .null, .array([.string("x")])]))
        roundTrip(.map(["b": .int(2), "a": .map(["z": .bool(true)])]))
        roundTrip(.record(.element, [.int(1), .int(2), .string("e")]))
        roundTrip(.ext("Test.Key", .array([.double(1), .double(2)])))
    }

    func testCompactness() {
        XCTAssertEqual(WireValue.int(5).encoded.count, 2)
        XCTAssertEqual(WireValue.int(-1).encoded.count, 2)
        XCTAssertEqual(WireValue.string("abc").encoded.count, 5)
    }

    func testMalformedInputIsRejected() {
        XCTAssertThrowsError(try WireValue.decode(Data([99])))
        XCTAssertThrowsError(try WireValue.decode(Data([5, 10, 65])))          // string longer than data
        XCTAssertThrowsError(try WireValue.decode(Data([8, 0xFF, 0xFF, 0xFF, 0x0F]))) // absurd array count
        XCTAssertThrowsError(try WireValue.decode(Data([3, 1, 0])))            // trailing bytes
        XCTAssertThrowsError(try WireValue.decode(Data([10, 200, 0])))         // unknown record kind
        var deep = Data()
        for _ in 0..<300 { deep.append(contentsOf: [8, 1]) }
        deep.append(0)
        XCTAssertThrowsError(try WireValue.decode(deep))                       // nesting limit
    }

    func testFramesRoundTripAndIncrementalParsing() throws {
        let frames: [Frame] = [
            .hello(version: 1, minVersion: 1, clientName: "t"),
            .welcome(version: 1, serverName: "S", serverVersion: "1", features: ["canUndoRedo": .bool(true)]),
            .request(callId: 7, method: "engine.getQualifiers", args: [.int(1), .string("x")]),
            .responseOK(callId: 7, result: .array([]), events: [.array([.int(20), .bool(false)])]),
            .responseError(callId: 8, code: "accessDenied", message: "Can not create qualifier."),
            .events(seq: 3, origin: "ann", events: []),
            .ping(9), .pong(9), .bye("bye"),
        ]
        var all = Data()
        for f in frames { all.append(f.encoded()) }
        var parser = FrameParser()
        var out: [Frame] = []
        // Feed byte by byte to exercise partial frames.
        for b in all { out += try parser.append(Data([b])) }
        XCTAssertEqual(out, frames)
        var bad = FrameParser()
        XCTAssertThrowsError(try bad.append(Data([0x7F, 0xFF, 0xFF, 0xFF, 1])))   // oversized frame
    }

    func testModelObjectCoding() throws {
        let c = WireCoder(persistentRegistries: [PersistentRegistry([NetTextPersistent.self, NetPointPersistent.self])])
        let a = Attribute(id: 5, name: "Name", attributeType: AttributeType(pluginName: "Core", typeName: "Text", isComparable: false), isSystem: false)
        let q = Qualifier(id: 3, name: "Q", isSystem: true)
        q.attributes = [a]
        q.attributeForName = 5
        let q2 = try c.decodeQualifier(c.encodeQualifier(q))
        XCTAssertEqual(q2.id, 3); XCTAssertEqual(q2.name, "Q"); XCTAssertTrue(q2.isSystem)
        XCTAssertEqual(q2.attributes.first?.name, "Name"); XCTAssertEqual(q2.attributeForName, 5)
        XCTAssertFalse(q2.attributes[0].attributeType.isComparable)

        let e = try c.decode(c.encode(Element(id: 9, qualifierId: 3, name: "El"))) as! Element
        XCTAssertEqual(e, Element(id: 9, qualifierId: 3, name: "El")); XCTAssertEqual(e.name, "El")

        let p = NetTextPersistent(); p.value = "hello"; p.attributeId = 5; p.elementId = 9; p.valueBranchId = 2
        let p2 = try c.decodePersistent(c.encodePersistent(p)) as! NetTextPersistent
        XCTAssertTrue(p.hasSameFieldValues(as: p2)); XCTAssertEqual(p2.valueBranchId, 2)

        let t = Transaction(save: [p], update: [], delete: [p2])
        t.removeBranchInfo = true
        let t2 = try c.decodeTransaction(c.encodeTransaction(t))
        XCTAssertEqual(t2.save.count, 1); XCTAssertEqual(t2.delete.count, 1); XCTAssertTrue(t2.removeBranchInfo)

        let b = Branch(branchId: 0); b.children = [Branch(branchId: 4, parentBranchId: 0, reason: "r")]
        XCTAssertEqual(try c.decodeBranch(c.encodeBranch(b)).children.first?.reason, "r")

        var dl = DeleteStatusList(); dl.add(DeleteStatus(pluginName: "IDEF0", delete: .canNot, pluginAnswer: "no"))
        let dl2 = try c.decodeDeleteStatusList(c.encodeDeleteStatusList(dl))
        XCTAssertFalse(dl2.canDelete); XCTAssertEqual(dl2.statuses.first?.pluginAnswer, "no")

        XCTAssertThrowsError(try WireCoder().decodePersistent(c.encodePersistent(p))) // unknown class without registry
    }

    func testGenericAnyCoding() throws {
        let c = WireCoder()
        let v: [String: Any] = ["s": "x", "i": 3, "d": 1.5, "b": true, "list": [1, 2, 3], "opt": (["a", nil] as [String?]) as Any]
        let back = try c.decode(c.encode(v)) as! [String: Any]
        XCTAssertEqual(back["s"] as? String, "x")
        XCTAssertEqual(back["i"] as? Int, 3)
        XCTAssertEqual(back["d"] as? Double, 1.5)
        XCTAssertEqual(back["b"] as? Bool, true)
        XCTAssertEqual(back["list"] as? [Int], [1, 2, 3])
        XCTAssertEqual((back["opt"] as? [Any?])?.count, 2)
        XCTAssertNil(try c.decode(c.encode(nil)))
        XCTAssertEqual(try c.decode(c.encode(Optional(Optional(7)))) as? Int, 7)
        XCTAssertEqual(try c.decode(c.encode(NSNumber(value: true))) as? Bool, true)
        XCTAssertEqual(try c.decode(c.encode(Decimal(string: "1.25")!)) as? Decimal, Decimal(string: "1.25"))
        let pairs = try c.decode(c.encode([1: "a", 2: "b"] as [Int: String])) as! [AnyHashable: Any]
        XCTAssertEqual(pairs[1] as? String, "a")
        XCTAssertThrowsError(try c.encode(NetPoint(x: 1, y: 2)))
    }

    func testAttributeValueCodecsAndConverterFallback() throws {
        let registry = ValueCodecRegistry()
        let c = WireCoder(persistentRegistries: [PersistentRegistry([NetPointPersistent.self])], codecs: registry)
        let attr = Attribute(id: 4, name: "Loc", attributeType: pointType)
        let conv = NetPointConverter()
        let storage = MemoryStorage(pluginFactory: PluginFactory(plugins: []))

        // No codec: shipped as converter rows and rebuilt by the receiver's converter.
        let rows = try c.encodeAttributeValue(NetPoint(x: 1, y: 2), attribute: attr, elementId: 7, engine: storage, converter: conv)
        guard case .record(.attributeRows, _) = rows else { return XCTFail("expected rows, got \(rows)") }
        XCTAssertEqual(try c.decodeAttributeValue(rows, attribute: attr, elementId: 7, engine: storage, converter: conv) as? NetPoint,
                       NetPoint(x: 1, y: 2))
        // Without converter the value is unencodable; lossy encoding marks it.
        XCTAssertThrowsError(try c.encodeAttributeValue(NetPoint(x: 1, y: 2), attribute: attr, elementId: 7, engine: nil, converter: nil))
        if case .record(.unencodable, _) = c.encodeAttributeValueLossy(NetPoint(x: 1, y: 2), attribute: attr, elementId: 7, engine: nil, converter: nil) {} else { XCTFail() }

        // Registered codec wins.
        registry.register(ClosureAttributeValueCodec(encode: { v, _ in
            let p = v as! NetPoint
            return .array([.double(p.x), .double(p.y)])
        }, decode: { w, _ in
            let a = w.arrayValue ?? []
            return NetPoint(x: a[0].doubleValue ?? 0, y: a[1].doubleValue ?? 0)
        }), for: pointType)
        let w = try c.encodeAttributeValue(NetPoint(x: 3, y: 4), attribute: attr, elementId: 7, engine: nil, converter: nil)
        XCTAssertEqual(w, .ext("attr:Test.Point", .array([.double(3), .double(4)])))
        XCTAssertEqual(try c.decodeAttributeValue(w, attribute: attr, elementId: 7, engine: nil, converter: nil) as? NetPoint, NetPoint(x: 3, y: 4))

        // Type codecs for values nested anywhere.
        registry.register(NetPoint.self, key: "Test.NetPoint", encode: { p, _ in .array([.double(p.x), .double(p.y)]) },
                          decode: { w, _ in NetPoint(x: w.arrayValue?[0].doubleValue ?? 0, y: w.arrayValue?[1].doubleValue ?? 0) })
        let nested = try c.decode(c.encode([NetPoint(x: 5, y: 6)])) as! [Any]
        XCTAssertEqual(nested.first as? NetPoint, NetPoint(x: 5, y: 6))
    }

    func testEventEncoding() throws {
        let factory = PluginFactory(providers: [NetTestProvider()])
        let coder = WireCoder(persistentRegistries: [factory.persistentRegistry])
        let enc = EventEncoder(coder: coder, pluginFactory: factory, engine: nil)
        let dec = EventDecoder(coder: coder, pluginFactory: factory)
        let attr = Attribute(id: 4, name: "Name", attributeType: textType)
        let el = Element(id: 9, qualifierId: 3, name: "x")
        let w = enc.elementAttributeChanged(AttributeEvent(engine: nil, element: el, attribute: attr, oldValue: "a", newValue: "b"))
        guard case .elementAttribute(let e) = try dec.decode(w, engine: nil, forceJournaled: true) else { return XCTFail() }
        XCTAssertEqual(e.newValue as? String, "b"); XCTAssertEqual(e.oldValue as? String, "a"); XCTAssertTrue(e.isJournaled)
        let w2 = enc.elementEvent(.elementCreated, ElementEvent(engine: nil, oldElement: nil, newElement: el, qualifierId: 3))
        guard case .element(.elementCreated, let ee) = try dec.decode(w2, engine: nil, forceJournaled: false) else { return XCTFail() }
        XCTAssertEqual(ee.newElement, el)
        XCTAssertNil(enc.journalEvent(.journalAfterStore, JournalEvent(journal: nil, command: NewBranchCommand(engine: nil), index: 1)))
        XCTAssertNotNil(enc.journalEvent(.journalAfterStore, JournalEvent(journal: nil, command: EndUserTransactionCommand(engine: nil), index: 1)))
    }

    func testErrorWireMapping() {
        let all: [RamusNetError] = [.notConnected, .connectionLost("x"), .timeout, .protocolMismatch(server: 2, client: 1),
                                    .malformed("m"), .authenticationFailed, .serverBusy, .notAuthenticated, .accessDenied("a"),
                                    .adminRequired, .notFound("n"), .invalidArgument("i"), .unsupported("u"), .encoding("e"),
                                    .tls("t"), .server("s")]
        for e in all { XCTAssertEqual(RamusNetError.fromWire(code: e.code, message: e.message), e) }
    }
}
