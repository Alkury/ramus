// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
//
// Byte-compatibility of the YAML dialect, StableIds and slugs with the Java implementation.
// Golden/dialect/*.golden, ids.tsv and slugs.golden were produced by the Java code
// (com.ramussoft.core.format.yaml.YamlFormat on snakeyaml-engine 2.7, StableIds) from the
// *.hex inputs next to them; see Golden/dialect/README.txt.

import XCTest
@testable import RamusCore

final class YamlDialectTests: XCTestCase {
    static let dir = FmtFiles.goldenDirectory.appendingPathComponent("dialect")

    static func hexLines(_ name: String) throws -> [String] {
        var lines = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    static func unhex(_ h: String) -> Data {
        var d = Data()
        var i = h.startIndex
        while i < h.endIndex {
            let j = h.index(i, offsetBy: 2)
            d.append(UInt8(h[i..<j], radix: 16)!)
            i = j
        }
        return d
    }

    /// Records written by the harness: "#case <i> <length>\n" + bytes + "\n".
    static func records(_ name: String) throws -> [Data] {
        let data = try Data(contentsOf: dir.appendingPathComponent(name))
        var result: [Data] = []
        var pos = data.startIndex
        while pos < data.endIndex {
            guard let nl = data[pos...].firstIndex(of: 0x0A) else { break }
            let header = String(decoding: data[pos..<nl], as: UTF8.self).split(separator: " ")
            let length = Int(header[2])!
            let start = nl + 1
            result.append(data[start..<(start + length)])
            pos = start + length + 1
        }
        return result
    }

    static func stringDocuments(_ s: String) -> Data {
        var out = Data()
        out += YamlFormat.write(YamlMap([("value", .string(s))]))
        out += YamlFormat.write(YamlMap([(s, .int(1))]))
        out += YamlFormat.write(YamlMap([("list", .list([.string(s), .string(s)]))]))
        let inner = YamlMap([("k", .string(s)), (s, .string(s))])
        let mid = YamlMap([("inner", .list([.map(inner), .list([.string(s)])]))])
        out += YamlFormat.write(YamlMap([("outer", .map(mid))]))
        return out
    }

    func testStringsMatchJava() throws {
        let inputs = try Self.hexLines("strings.hex")
        let golden = try Self.records("strings.golden")
        XCTAssertEqual(inputs.count, golden.count)
        for (i, h) in inputs.enumerated() where i < golden.count {
            let s = String(decoding: Self.unhex(h), as: UTF8.self)
            let mine = Self.stringDocuments(s)
            if mine != golden[i] {
                XCTFail("case \(i) \(s.debugDescription):\n\(FmtFiles.firstDifference(golden[i], mine))\n--- java:\n\(String(decoding: golden[i], as: UTF8.self))--- swift:\n\(String(decoding: mine, as: UTF8.self))")
            }
        }
    }

    func testStringsReadBack() throws {
        for h in try Self.hexLines("strings.hex") {
            let s = String(decoding: Self.unhex(h), as: UTF8.self)
            let docs: [YamlMap] = [
                YamlMap([("value", .string(s))]),
                YamlMap([(s, .int(1))]),
                YamlMap([("list", .list([.string(s), .string(s)]))]),
            ]
            for doc in docs {
                let text = YamlFormat.dump(doc)
                XCTAssertEqual(try YamlFormat.read(text), doc, "\(s.debugDescription) via\n\(text)")
            }
        }
    }

    func testDoublesMatchJava() throws {
        let inputs = try Self.hexLines("doubles.hex")
        let golden = try Self.records("doubles.golden")
        XCTAssertEqual(inputs.count, golden.count)
        for (i, h) in inputs.enumerated() where i < golden.count {
            let d = Double(bitPattern: UInt64(h, radix: 16)!)
            let mine = YamlFormat.write(YamlMap([("v", .double(d))]))
            XCTAssertEqual(String(decoding: mine, as: UTF8.self), String(decoding: golden[i], as: UTF8.self), "double \(d)")
            let back = try YamlFormat.read(mine)["v"]
            if d.isNaN {
                if case .double(let x)? = back { XCTAssertTrue(x.isNaN) } else { XCTFail("NaN read as \(String(describing: back))") }
            } else if case .double(let x)? = back {
                XCTAssertEqual(x.bitPattern, d.bitPattern, "double \(d) read back as \(x)")
            } else {
                XCTFail("double \(d) read back as \(String(describing: back))")
            }
        }
    }

    func testStructureMatchesJava() throws {
        let golden = try Self.records("structure.golden")
        let row = YamlMap([("x", .int(1)), ("y", .string("z\nw"))])
        let nested = YamlMap([("list", .list([.map(YamlMap()), .list([]), .string("s")]))])
        let doc = YamlMap([
            ("schema", .int(4)),
            ("empty-list", .list([])),
            ("empty-map", .map(YamlMap())),
            ("flag", .bool(true)),
            ("neg", .int(-5)),
            ("tables", .list([
                .list([.string("a"), .string("b")]),
                .list([]),
                .list([.map(row), .map(row)]),
                .list([.list([.int(1), .int(2)]), .map(YamlMap())]),
            ])),
            ("nested", .map(YamlMap([("m", .map(nested))]))),
            ("", .string("empty key")),
            ("last", .string("ends\n\n")),
        ])
        let docs = [doc, YamlMap([("only", .string("x\n"))]), YamlMap(), YamlMap([("root", .string("\n"))])]
        XCTAssertEqual(golden.count, docs.count)
        for (i, d) in docs.enumerated() where i < golden.count {
            XCTAssertEqual(String(decoding: YamlFormat.write(d), as: UTF8.self), String(decoding: golden[i], as: UTF8.self))
            if !d.isEmpty { XCTAssertEqual(try YamlFormat.read(golden[i]), d) }
        }
    }

    func testStableIdsMatchJava() throws {
        let lines = try Self.hexLines("ids.tsv")
        XCTAssertGreaterThan(lines.count, 1000)
        for line in lines {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let kind = parts[0]
            let id = Int(parts[1])!
            XCTAssertEqual(StableIds.of(kind, id), parts[2], "\(kind) \(id)")
            XCTAssertEqual(try StableIds.toNumericId(kind, parts[2]), id, "\(kind) \(parts[2])")
        }
    }

    func testSlugsMatchJava() throws {
        let inputs = try Self.hexLines("slugs.hex")
        let golden = try String(contentsOf: Self.dir.appendingPathComponent("slugs.golden"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (i, h) in inputs.enumerated() {
            let name = String(decoding: Self.unhex(h), as: UTF8.self)
            let parts = golden[i].split(separator: "\t").map(String.init)
            XCTAssertEqual(StableIds.slug(name), parts[0], name)
            XCTAssertEqual(StableIds.fileName("qualifier", name, 42), parts[1], name)
        }
        XCTAssertEqual(StableIds.slug(nil), "unnamed")
    }

    func testStableIdErrors() {
        XCTAssertThrowsError(try StableIds.toNumericId("element", ""))
        XCTAssertThrowsError(try StableIds.toNumericId("element", "abc"))
        XCTAssertThrowsError(try StableIds.toNumericId("element", "abcdei")) // 'i' is not in the alphabet
        XCTAssertThrowsError(try StableIds.toNumericId("element", "_zz!"))
    }

    func testReaderDialect() throws {
        // Hand-written YAML beyond what the writer emits.
        let doc = try YamlFormat.read("""
            a: plain text
            b: 12
            c: -3.5e+2
            d: 1.0E10
            d2: 1.
            d3: .5
            e: !!float '1.0E10'
            f: true
            g: null
            h: ~
            i: "esc\\u00e9\\n"
            j: >-
              folded
              text
            k: [1, 'two', {x: y}]
            l: 0x1F
            m: .inf
            n:

            """)
        XCTAssertEqual(doc["a"], .string("plain text"))
        XCTAssertEqual(doc["b"], .int(12))
        XCTAssertEqual(doc["c"], .double(-350))
        XCTAssertEqual(doc["d"], .double(1e10))
        XCTAssertEqual(doc["d2"], .double(1))
        XCTAssertEqual(doc["d3"], .string(".5")) // not a JSON-schema float
        XCTAssertEqual(doc["e"], .double(1e10))
        XCTAssertEqual(doc["f"], .bool(true))
        XCTAssertEqual(doc["g"], .null)
        XCTAssertEqual(doc["h"], .string("~"))
        XCTAssertEqual(doc["i"], .string("esc\u{e9}\n"))
        XCTAssertEqual(doc["j"], .string("folded text"))
        XCTAssertEqual(doc["k"], .list([.int(1), .string("two"), .map(YamlMap([("x", .string("y"))]))]))
        XCTAssertEqual(doc["l"], .string("0x1F"))
        XCTAssertEqual(doc["m"], .double(.infinity))
        XCTAssertEqual(doc["n"], .null)
        XCTAssertEqual(doc.keys, ["a", "b", "c", "d", "d2", "d3", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n"])

        XCTAssertEqual(try YamlFormat.read(""), YamlMap())
        XCTAssertThrowsError(try YamlFormat.read("- a\n- b\n"))
        XCTAssertThrowsError(try YamlFormat.read("a: 1\na: 2\n"))
        XCTAssertThrowsError(try YamlFormat.read("a: [1\n"))
    }

    func testJavaDoubleToString() {
        XCTAssertEqual(JavaNumbers.doubleToString(1.0), "1.0")
        XCTAssertEqual(JavaNumbers.doubleToString(0.001), "0.001")
        XCTAssertEqual(JavaNumbers.doubleToString(1e-4), "1.0E-4")
        XCTAssertEqual(JavaNumbers.doubleToString(1e7), "1.0E7")
        XCTAssertEqual(JavaNumbers.doubleToString(9999999.0), "9999999.0")
        XCTAssertEqual(JavaNumbers.doubleToString(-123.456), "-123.456")
        XCTAssertEqual(JavaNumbers.doubleToString(1.2345e-10), "1.2345E-10")
        XCTAssertEqual(JavaNumbers.doubleToString(-0.0), "-0.0")
    }
}
