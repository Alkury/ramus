// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Test fixtures for the YAML project format: an in-memory storage engine and a few
// attribute plugins covering every persistent column kind.

import Foundation
import XCTest
@testable import RamusCore

// MARK: - Persistents

final class FmtTextPersistent: AbstractPersistent {
    var value: String?
    override class var schema: PersistentSchema {
        .define(FmtTextPersistent.self, javaClass: "test.format.TextPersistent", table: "fmt_texts",
                fields: [.text("value", id: 2, \.value)])
    }
}

final class FmtRichPersistent: AbstractPersistent {
    var count: Int = 0
    var ratio: Double = 0
    var when: Date?
    var blob: Data?
    var label: String?
    var other: Int = -1
    var optionalLong: Int?
    var small: Int = 0
    override class var schema: PersistentSchema {
        .define(FmtRichPersistent.self, javaClass: "test.format.RichPersistent", table: "fmt_rich", fields: [
            .long("count", id: 2, \.count),
            .double("ratio", id: 3, \.ratio),
            .date("when", id: 4, \.when),
            .binary("blob", id: 5, \.blob),
            .text("label", id: 6, \.label),
            .element("other", id: 7, \.other),
            .long("optionalLong", id: 8, \.optionalLong),
            .integer("small", id: 9, \.small),
        ])
    }
}

/// Same Java class name as the real one: its `@Long` columns are element references.
final class FmtHierarchicalPersistent: AbstractPersistent {
    var previousElementId: Int = 0
    var parentElementId: Int = 0
    var iconId: Int? = -1
    override class var schema: PersistentSchema {
        .define(FmtHierarchicalPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.HierarchicalPersistent",
                table: "hierarchicals", type: .oneToMany, fields: [
                    .long("previousElementId", id: 2, \.previousElementId),
                    .long("parentElementId", id: 3, \.parentElementId),
                    .long("iconId", id: 4, \.iconId),
                ])
    }
}

final class FmtRowA: AbstractPersistent {
    var text: String?
    override class var schema: PersistentSchema {
        .define(FmtRowA.self, javaClass: "test.format.RowA", table: "fmt_row_a", type: .oneToMany,
                fields: [.text("text", id: 2, \.text)])
    }
}

final class FmtRowB: AbstractPersistent {
    var a: Int = 0
    var b: Int = 0
    var q: Int = -1
    override class var schema: PersistentSchema {
        .define(FmtRowB.self, javaClass: "test.format.RowB", table: "fmt_row_b", type: .oneToMany,
                fields: [.long("a", id: 2, \.a), .long("b", id: 3, \.b), .qualifier("q", id: 4, \.q)])
    }
}

final class FmtPropPersistent: AbstractPersistent {
    var setting: String?
    var level: Int = 0
    override class var schema: PersistentSchema {
        .define(FmtPropPersistent.self, javaClass: "test.format.PropPersistent", table: "fmt_props",
                fields: [.text("setting", id: 2, \.setting), .long("level", id: 3, \.level)])
    }
}

final class FmtLinkPersistent: AbstractPersistent {
    var element1Id: Int = -1
    var element2Id: Int = -1
    var comment: String?
    override class var schema: PersistentSchema {
        .define(FmtLinkPersistent.self, javaClass: "test.format.LinkPersistent", table: "fmt_links",
                type: .manyToMany, fields: [
                    .element("element1Id", id: 2, \.element1Id, primary: true),
                    .element("element2Id", id: 3, \.element2Id, primary: true),
                    .text("comment", id: 4, \.comment),
                ])
    }
}

// MARK: - Plugins

final class FmtConverter: AbstractAttributeConverter {
    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        persistents
    }
    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        object as? [[Persistent]] ?? [[]]
    }
}

class FmtPlugin: AbstractAttributePlugin {
    let pluginName: String
    let type: String
    let tables: [Persistent.Type]
    let properties: [Persistent.Type]
    let system: Bool
    let comparable: Bool
    init(_ plugin: String, _ type: String, _ tables: [Persistent.Type], properties: [Persistent.Type] = [],
         system: Bool = false, comparable: Bool = true) {
        self.pluginName = plugin
        self.type = type
        self.tables = tables
        self.properties = properties
        self.system = system
        self.comparable = comparable
    }
    override var name: String { pluginName }
    override var typeName: String { type }
    override var attributePersistents: [Persistent.Type] { tables }
    override var attributePropertyPersistents: [Persistent.Type] { properties }
    override var attributeConverter: AttributeConverter { FmtConverter() }
    override var isSystem: Bool { system }
    override var isComparable: Bool { comparable }
    override var sequences: [String] { type == "Rich" ? ["rich_sequence", "another_seq"] : [] }
}

enum FmtTypes {
    static let text = AttributeType(pluginName: "Core", typeName: "Text", isComparable: true)
    static let rich = AttributeType(pluginName: "Test", typeName: "Rich", isComparable: false)
    static let hierarchical = AttributeType(pluginName: "Core", typeName: "Hierarchical", isComparable: false)
    static let two = AttributeType(pluginName: "Test", typeName: "Two", isComparable: false)
    static let elementList = AttributeType(pluginName: "Core", typeName: "ElementList", isComparable: false)

    static func makeFactory() -> PluginFactory {
        PluginFactory(plugins: [
            FmtPlugin("Core", "Text", [FmtTextPersistent.self]),
            FmtPlugin("Test", "Rich", [FmtRichPersistent.self], comparable: false),
            FmtPlugin("Core", "Hierarchical", [FmtHierarchicalPersistent.self], system: true, comparable: false),
            FmtPlugin("Test", "Two", [FmtRowA.self, FmtRowB.self], properties: [FmtPropPersistent.self], comparable: false),
            FmtPlugin("Core", "ElementList", [FmtLinkPersistent.self], comparable: false),
        ])
    }
}

// MARK: - In-memory engine

/// A small storage engine: enough of `IEngine` for the project writer and reader.
final class FmtEngine: AbstractJournaledEngine, ProjectReaderEngine {
    var qualifierMap: [Int: Qualifier] = [:]
    var attributeMap: [Int: Attribute] = [:]
    var elementMap: [Int: Element] = [:]
    var values: [String: [[Persistent]]] = [:]
    var streams: [String: Data] = [:]
    var sequenceValues: [String: Int] = [:]
    private var nextId = 1

    private func newId() -> Int { defer { nextId += 1 }; return nextId }
    private func key(_ e: Int, _ a: Int) -> String { "\(e)/\(a)" }

    override var activeBranch: Int { 0 }

    // qualifiers
    override func createQualifier(id: Int) -> Qualifier {
        let q = Qualifier(id: id < 0 ? newId() : id)
        qualifierMap[q.id] = q
        return q
    }
    override func createSystemQualifier(id: Int) -> Qualifier {
        let q = createQualifier(id: id)
        q.isSystem = true
        return q
    }
    override func qualifier(withId id: Int) -> Qualifier? { qualifierMap[id] }
    override func qualifiers() -> [Qualifier] { qualifierMap.values.filter { !$0.isSystem }.sorted { $0.id < $1.id } }
    override func systemQualifiers() -> [Qualifier] { qualifierMap.values.filter { $0.isSystem }.sorted { $0.id < $1.id } }
    override func updateQualifier(_ qualifier: Qualifier) { qualifierMap[qualifier.id] = qualifier }

    // attributes
    func createAttribute(id: Int, type: AttributeType, system: Bool) -> Attribute {
        let a = Attribute(id: id < 0 ? newId() : id)
        a.attributeType = type
        a.isSystem = system
        attributeMap[a.id] = a
        return a
    }
    override func createAttribute(id: Int, type: AttributeType) -> Attribute { createAttribute(id: id, type: type, system: false) }
    override func attribute(withId id: Int) -> Attribute? { attributeMap[id] }
    override func attributes() -> [Attribute] { attributeMap.values.filter { !$0.isSystem }.sorted { $0.id < $1.id } }
    override func systemAttributes() -> [Attribute] { attributeMap.values.filter { $0.isSystem }.sorted { $0.id < $1.id } }
    override func updateAttribute(_ attribute: Attribute) { attributeMap[attribute.id] = attribute }

    // elements
    override func createElement(qualifierId: Int, elementId: Int) -> Element {
        let e = Element(id: elementId < 0 ? newId() : elementId, qualifierId: qualifierId, name: nil)
        elementMap[e.id] = e
        return e
    }
    override func element(withId id: Int) -> Element? { elementMap[id] }
    override func elements(qualifierId: Int) -> [Element] {
        elementMap.values.filter { $0.qualifierId == qualifierId }.sorted { $0.id < $1.id }
    }
    func setElementName(elementId: Int, name: String) { elementMap[elementId]?.name = name }

    // values
    private func tables(_ elementId: Int, _ attributeId: Int) -> [Persistent.Type] {
        guard let a = attributeMap[attributeId], let p = pluginFactory.attributePlugin(for: a.attributeType) else { return [] }
        return elementId < 0 ? p.attributePropertyPersistents : p.attributePersistents
    }
    override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        values[key(elementId, attributeId)] ?? tables(elementId, attributeId).map { _ in [] }
    }
    override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        let classes = tables(elementId, attributeId)
        var lists = binaryAttribute(elementId: elementId, attributeId: attributeId)
        for p in transaction.save {
            guard let i = classes.firstIndex(where: { $0 == type(of: p) }) else { continue }
            if let ap = p as? AbstractPersistent {
                ap.elementId = elementId
                ap.attributeId = attributeId
            }
            lists[i].append(p)
        }
        values[key(elementId, attributeId)] = lists
        return true
    }

    /// Test helper: store rows directly.
    func put(_ elementId: Int, _ attributeId: Int, _ rows: Persistent...) {
        setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: Transaction(save: rows))
    }

    // streams
    override func streamNames() -> [String] { Array(streams.keys) }
    override func stream(path: String) -> Data? { streams[path] }
    override func setStream(path: String, data: Data?) { streams[path] = data }
    override func deleteStream(path: String) -> Bool { streams.removeValue(forKey: path) != nil }

    // sequences
    override func nextValue(sequence: String) -> Int {
        let v = sequenceValues[sequence] ?? 1
        sequenceValues[sequence] = v + 1
        return v
    }
    func setSequenceValue(_ sequence: String, _ value: Int) { sequenceValues[sequence] = value }
}

// MARK: - Helpers

enum FmtFiles {
    static let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static let goldenDirectory = testsDirectory.appendingPathComponent("Golden")
    static let packageDirectory = testsDirectory
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func temporaryDirectory(_ name: String = #function) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ramus-format-tests")
            .appendingPathComponent(name.filter { $0.isLetter || $0.isNumber } + "-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Relative path -> bytes of every regular file below `root`.
    static func snapshot(_ root: URL) -> [String: Data] {
        var result: [String: Data] = [:]
        let base = root.standardizedFileURL.resolvingSymlinksInPath().path
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return [:] }
        for case let url as URL in e {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            result[String(path.dropFirst(base.count + 1))] = try? Data(contentsOf: url)
        }
        return result
    }

    static func assertSameTree(_ expected: URL, _ actual: URL, file: StaticString = #filePath, line: UInt = #line) {
        let a = snapshot(expected)
        let b = snapshot(actual)
        XCTAssertEqual(a.keys.sorted(), b.keys.sorted(), "file sets differ", file: file, line: line)
        for (path, data) in a.sorted(by: { $0.key < $1.key }) {
            guard let other = b[path] else { continue }
            if data != other {
                XCTFail("\(path) differs:\n\(firstDifference(data, other))", file: file, line: line)
            }
        }
    }

    static func firstDifference(_ a: Data, _ b: Data) -> String {
        let la = String(decoding: a, as: UTF8.self).components(separatedBy: "\n")
        let lb = String(decoding: b, as: UTF8.self).components(separatedBy: "\n")
        for i in 0..<max(la.count, lb.count) {
            let x = i < la.count ? la[i] : "<eof>"
            let y = i < lb.count ? lb[i] : "<eof>"
            if x != y { return "line \(i + 1):\n  expected: \(x)\n  actual:   \(y)" }
        }
        return "(binary difference)"
    }
}
