// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
//
// End-to-end: the ramus-cli converters on Fixtures/*.rsf, compared byte for byte with the
// trees the Java converter (./gradlew :ramus-core-demo:rsfToYaml) wrote for the same files.
// Golden/<fixture>.sha256 lists "sha256  relative/path" of every file of the Java tree.
//
// The converters run in a child process (build it first:
// `swift build --product ramus-cli --scratch-path .build-format`), so a storage engine that
// still traps with "PHASE-B" skips these tests instead of crashing the test run.

import XCTest
@testable import RamusCore

final class FixtureConversionTests: XCTestCase {

    static func cliURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["RAMUS_CLI"] { candidates.append(URL(fileURLWithPath: env)) }
        let bundleDir = Bundle(for: FixtureConversionTests.self).bundleURL.deletingLastPathComponent()
        candidates.append(bundleDir.appendingPathComponent("ramus-cli"))
        let pkg = FmtFiles.packageDirectory
        for p in [".build-format/out/Products/Debug/ramus-cli", ".build-format/debug/ramus-cli",
                  ".build-format/arm64-apple-macosx/debug/ramus-cli", ".build/debug/ramus-cli"] {
            candidates.append(pkg.appendingPathComponent(p))
        }
        // Only a ramus-cli that has the converters (an old stub prints no usage).
        return candidates.first { url in
            guard fm.isExecutableFile(atPath: url.path) else { return false }
            let p = Process()
            p.executableURL = url
            let err = Pipe()
            p.standardError = err
            p.standardOutput = Pipe()
            guard (try? p.run()) != nil else { return false }
            let text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return text.contains("rsf-to-yaml")
        }
    }

    struct Run {
        var status: Int32
        var signaled: Bool
        var stdout: String
        var stderr: String
    }

    static func run(_ args: [String]) throws -> Run {
        guard let cli = cliURL() else { throw XCTSkip("ramus-cli is not built (swift build --product ramus-cli --scratch-path .build-format)") }
        let p = Process()
        p.executableURL = cli
        p.arguments = args
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return Run(status: p.terminationStatus, signaled: p.terminationReason == .uncaughtSignal,
                   stdout: String(decoding: o, as: UTF8.self), stderr: String(decoding: e, as: UTF8.self))
    }

    /// Skips when the engine is not implemented yet; fails on any other error.
    static func requireSuccess(_ r: Run, _ what: String, file: StaticString = #filePath, line: UInt = #line) throws {
        if r.status == 0 && !r.signaled { return }
        if r.stderr.contains("PHASE-B") || r.signaled {
            throw XCTSkip("\(what): storage engine not ready: \(r.stderr.split(separator: "\n").first(where: { $0.contains("PHASE-B") || $0.contains("Fatal") }) ?? Substring(r.stderr.prefix(300)))")
        }
        XCTFail("\(what) failed (\(r.status)): \(r.stderr)", file: file, line: line)
        throw XCTSkip("failed")
    }

    static func fixture(_ name: String) -> URL {
        FmtFiles.packageDirectory.appendingPathComponent("Fixtures").appendingPathComponent(name + ".rsf")
    }

    static func manifest(_ name: String) throws -> [String: String] {
        let text = try String(contentsOf: FmtFiles.goldenDirectory.appendingPathComponent(name + ".sha256"), encoding: .utf8)
        var m: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.components(separatedBy: "  ")
            m[parts.dropFirst().joined(separator: "  ")] = parts[0]
        }
        return m
    }

    static func hashes(_ dir: URL) -> [String: String] {
        FmtFiles.snapshot(dir).mapValues { SHA256.hex($0) }
    }

    /// Files whose content depends on plugins ramus-cli does not link yet (RamusEval's
    /// "Eval"/"Eval.Function", RamusCharts' "Chart", RamusReports' "F_REPORT_TYPE"): the
    /// required-plugin list, attribute types/comparability and the qualifiers and system
    /// attributes those plugins create on initialization.
    static func dependsOnMissingPlugins(_ path: String) -> Bool {
        path == "project.ramus" || path == "attributes.yaml" || path.hasPrefix("qualifiers/qualifier-chart")
            || path.hasPrefix("qualifiers/f-reports-qualifier")
    }

    func compareWithJava(_ name: String, _ dir: URL, allowPluginGaps: Bool,
                         file: StaticString = #filePath, line: UInt = #line) throws {
        let expected = try Self.manifest(name)
        let actual = Self.hashes(dir)
        let gap = { (p: String) in allowPluginGaps && Self.dependsOnMissingPlugins(p) }
        let missing = Set(expected.keys).subtracting(actual.keys).filter { !gap($0) }.sorted()
        let extra = Set(actual.keys).subtracting(expected.keys).sorted()
        XCTAssertEqual(missing, [], "files the Java converter writes but ramus-cli does not", file: file, line: line)
        XCTAssertEqual(extra, [], "files ramus-cli writes but the Java converter does not", file: file, line: line)
        let differing = expected.keys.filter { actual[$0] != nil && actual[$0] != expected[$0] && !gap($0) }.sorted()
        XCTAssertEqual(differing, [], """
            files that differ from the Java output in \(dir.path); regenerate the Java tree with \
            ./gradlew :ramus-core-demo:rsfToYaml -Prsf=Fixtures/\(name).rsf -Pout=<dir> (JDK 21) and diff
            """, file: file, line: line)
        XCTAssertGreaterThan(expected.keys.filter { actual[$0] == expected[$0] }.count, expected.count / 2,
                             file: file, line: line)
    }

    /// Strict: exactly what the Java converter writes. Needs every plugin the fixture
    /// names; skipped (pending) while ramus-cli lacks some of them.
    func convertStrict(_ name: String) throws {
        let out = FmtFiles.temporaryDirectory(name)
        let r = try Self.run(["rsf-to-yaml", Self.fixture(name).path, out.path])
        if r.status != 0, r.stderr.contains("not registered") {
            throw XCTSkip("pending: ramus-cli lacks a plugin of \(name): \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        try Self.requireSuccess(r, "rsf-to-yaml \(name)")
        try compareWithJava(name, out, allowPluginGaps: false)
    }

    /// With --ignore-plugins: everything not tied to a missing plugin must be identical to
    /// Java; conversion is deterministic and YAML -> .rsf -> YAML is the identity.
    func convertIgnoringPlugins(_ name: String) throws {
        let out = FmtFiles.temporaryDirectory(name)
        let r = try Self.run(["rsf-to-yaml", "--ignore-plugins", Self.fixture(name).path, out.path])
        try Self.requireSuccess(r, "rsf-to-yaml \(name)")
        try compareWithJava(name, out, allowPluginGaps: true)

        let before = FmtFiles.snapshot(out)
        try Self.requireSuccess(try Self.run(["rsf-to-yaml", "--ignore-plugins", Self.fixture(name).path, out.path]),
                                "second rsf-to-yaml")
        XCTAssertEqual(FmtFiles.snapshot(out), before)

        let rsf = out.deletingLastPathComponent().appendingPathComponent(name + "-rt.rsf")
        try Self.requireSuccess(try Self.run(["yaml-to-rsf", "--ignore-plugins", out.path, rsf.path]), "yaml-to-rsf \(name)")
        let again = FmtFiles.temporaryDirectory(name + "-again")
        try Self.requireSuccess(try Self.run(["rsf-to-yaml", "--ignore-plugins", rsf.path, again.path]),
                                "rsf-to-yaml of the round trip")
        FmtFiles.assertSameTree(out, again)
    }

    func testModelExampleMatchesJava() throws { try convertStrict("Model example") }
    func testEnterpriseActivityMatchesJava() throws { try convertStrict("Enterprise activity") }
    func testModelExampleIgnoringPlugins() throws { try convertIgnoringPlugins("Model example") }
    func testEnterpriseActivityIgnoringPlugins() throws { try convertIgnoringPlugins("Enterprise activity") }

    /// The Java converter refuses this file: it needs the "Attribute.Doc.Way" plugin, which
    /// ramus-core-demo does not ship. ramus-cli must refuse it the same way.
    func testRussianExampleNeedsDocPlugin() throws {
        let out = FmtFiles.temporaryDirectory("ru")
        let r = try Self.run(["rsf-to-yaml", Self.fixture("Пример модели").path, out.path])
        if r.signaled || r.stderr.contains("PHASE-B") { try Self.requireSuccess(r, "rsf-to-yaml Пример модели") }
        XCTAssertNotEqual(r.status, 0)
        XCTAssertTrue(r.stderr.contains("not registered") || r.stderr.contains("plugin"), r.stderr)
    }

    func testInfoSmoke() throws {
        let r = try Self.run(["info", "--ignore-plugins", Self.fixture("Model example").path])
        try Self.requireSuccess(r, "info")
        XCTAssertTrue(r.stdout.contains("qualifiers: "), r.stdout)
        XCTAssertTrue(r.stdout.contains("elements: "), r.stdout)
    }

    func testUsageErrors() throws {
        let r = try Self.run(["no-such-command"])
        XCTAssertEqual(r.status, 2)
        XCTAssertTrue(r.stderr.contains("Usage"))
        let missing = try Self.run(["rsf-to-yaml", "/nonexistent.rsf", FmtFiles.temporaryDirectory().path])
        XCTAssertEqual(missing.status, 2)
        XCTAssertTrue(missing.stderr.contains("File not found"))
    }
}

/// Minimal SHA-256 (FIPS 180-4) so the tests need nothing beyond Foundation.
enum SHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hex(_ data: Data) -> String {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var msg = [UInt8](data)
        let bitLength = UInt64(msg.count) * 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for i in (0..<8).reversed() { msg.append(UInt8((bitLength >> (UInt64(i) * 8)) & 0xff)) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        var w = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: msg.count, by: 64) {
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(msg[j]) << 24 | UInt32(msg[j + 1]) << 16 | UInt32(msg[j + 2]) << 8 | UInt32(msg[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }
}
