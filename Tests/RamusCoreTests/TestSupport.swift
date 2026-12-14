// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
@testable import RamusCore

/// Minimal copy of core-simple-attributes' HierarchicalPlugin (value = the persistent itself).
final class TestHierarchicalConverter: AbstractAttributeConverter {
    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        persistents.first?.first
    }
    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let p = object as? TestHierarchicalPersistent else { return [[]] }
        return [[p.copy()]]
    }
}

final class TestHierarchicalPlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Hierarchical" }
    override var isSystem: Bool { true }
    override var attributePersistents: [Persistent.Type] { [TestHierarchicalPersistent.self] }
    override var attributeConverter: AttributeConverter { TestHierarchicalConverter() }
}

/// A non-attribute plugin with a sequence.
final class TestSequencePlugin: AbstractPlugin {
    override var name: String { "TestSeq" }
    override var sequences: [String] { ["test_sequence"] }
}
