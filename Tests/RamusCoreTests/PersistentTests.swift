// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
@testable import RamusCore

// Test copies of two core-simple-attributes persistents (the real ones live in RamusAttributes).
final class TestTextPersistent: AbstractPersistent {
    var value: String?

    override class var schema: PersistentSchema {
        .define(TestTextPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.TextPersistent",
                table: "texts", fields: [
                    .text("value", id: 2, \.value),
                ])
    }
}

final class TestHierarchicalPersistent: AbstractPersistent {
    var previousElementId: Int = 0
    var parentElementId: Int = 0
    var iconId: Int? = -1

    override class var schema: PersistentSchema {
        .define(TestHierarchicalPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.HierarchicalPersistent",
                table: "hierarchicals", type: .oneToMany, fields: [
                    .long("previousElementId", id: 2, \.previousElementId),
                    .long("parentElementId", id: 3, \.parentElementId),
                    .long("iconId", id: 4, \.iconId),
                ])
    }
}

final class ForgotSchemaPersistent: AbstractPersistent {
    var x: Int = 0
}

final class PersistentTests: XCTestCase {
    func testFieldOrderAndMetadataMatchJavaFile() {
        // Expected values come from Fixtures/Model example.rsf data/persistent_fields.xml (PERSISTENT_ID 1).
        let s = TestHierarchicalPersistent.schema
        XCTAssertEqual(s.fields.map { $0.name }, ["attributeId", "elementId", "iconId", "parentElementId", "previousElementId"])
        XCTAssertEqual(s.fields.map { $0.databaseName },
                       ["attribute_id", "element_id", "icon_id", "parent_element_id", "previous_element_id"])
        XCTAssertEqual(s.fields.map { $0.fieldId }, [0, 1, 4, 3, 2])
        XCTAssertEqual(s.fields.map { $0.type.rawValue }, [1, 0, 3, 3, 3])
        XCTAssertEqual(s.fields.map { $0.isAutoset }, [true, true, false, false, false])
        XCTAssertEqual(s.fields.map { $0.isPrimary }, [true, true, false, false, false])
        XCTAssertEqual(s.allFields.last?.name, "valueBranchId")
        XCTAssertEqual(s.allFields.last?.fieldId, -2)
        XCTAssertEqual(s.tableType, .oneToMany)
        XCTAssertEqual(s.validationErrors, [])

        let row = PersistentRow(schema: s, pluginName: "Core", typeName: "Hierarchical", tablePrefix: "ramus_attribute_")
        XCTAssertEqual(row.tableName, "ramus_attribute_hierarchicals")
        XCTAssertEqual(row.className, "com.ramussoft.core.attribute.simple.HierarchicalPersistent")
        XCTAssertEqual(row.tableType.rawValue, 1)

        XCTAssertEqual(TestTextPersistent.schema.fields.map { $0.name }, ["attributeId", "elementId", "value"])
    }

    func testRecordRoundTripAndCopy() {
        let p = TestHierarchicalPersistent()
        p.attributeId = 7; p.elementId = 9; p.parentElementId = 3; p.iconId = nil; p.valueBranchId = 2
        let r = p.record()
        XCTAssertEqual(r["iconId"], .null)
        XCTAssertEqual(r["parentElementId"], .int(3))
        let q = TestHierarchicalPersistent(record: r)
        XCTAssertEqual(q.parentElementId, 3)
        XCTAssertNil(q.iconId)
        XCTAssertEqual(q.valueBranchId, 2)
        XCTAssertTrue(q.hasSameFieldValues(as: p))
        XCTAssertTrue(q.hasSamePrimaryKey(as: p))
        let c = p.copy()
        XCTAssertTrue(c !== p)
        XCTAssertTrue(type(of: c) == TestHierarchicalPersistent.self)
        c.previousElementId = 1
        XCTAssertFalse(c.hasSameFieldValues(as: p))

        let t = TestTextPersistent()
        t.setValue(.text("hi"), forField: "value")
        XCTAssertEqual(t.value, "hi")
        XCTAssertEqual(t.value(forField: "attributeId"), .int(-1))
    }

    func testRegistryValidates() {
        let reg = PersistentRegistry([TestTextPersistent.self, TestHierarchicalPersistent.self])
        XCTAssertTrue(reg.type(forJavaClass: "com.ramussoft.core.attribute.simple.TextPersistent") == TestTextPersistent.self)
        XCTAssertTrue(reg.type(forTable: "hierarchicals") == TestHierarchicalPersistent.self)
        // A subclass that forgot `override class var schema` inherits AbstractPersistent's.
        XCTAssertFalse(ForgotSchemaPersistent.schema.persistentType == ForgotSchemaPersistent.self)
        XCTAssertFalse(ForgotSchemaPersistent.schema.validationErrors.isEmpty)
    }

    func testFindChanges() {
        let a = TestTextPersistent(); a.attributeId = 1; a.elementId = 2; a.value = "a"
        let b = TestTextPersistent(); b.attributeId = 1; b.elementId = 2; b.value = "b"
        let same = AbstractJournaledEngine.findChanges(old: [[a]], new: [[a.copy()]])
        XCTAssertTrue(same.isEmpty)
        let changed = AbstractJournaledEngine.findChanges(old: [[a]], new: [[b]])
        XCTAssertEqual(changed.count, 1)
        XCTAssertTrue(changed[0].0 === a && changed[0].1 === b)
        let deleted = AbstractJournaledEngine.findChanges(old: [[a]], new: [[]])
        XCTAssertTrue(deleted[0].1 == nil)
    }

    func testPersistentFactoryKeepsLoadedIds() {
        let plugin = TestTextPlugin()
        let f = PersistentFactory(plugins: [plugin])
        let loaded = PersistentRow()
        loaded.className = "com.ramussoft.core.attribute.simple.TextPersistent"
        loaded.id = 4
        loaded.status = .loaded
        let field = PersistentField(); field.databaseName = "value"; field.id = 18; field.status = .loaded
        loaded.fields = [field]
        f.load([loaded])
        f.rebuild()
        XCTAssertEqual(f.rows.count, 1)
        XCTAssertEqual(f.rows[0].id, 4)
        XCTAssertEqual(f.rows[0].tableName, "ramus_attribute_texts")
        XCTAssertEqual(f.rows[0].field(databaseName: "value")?.id, 18)
        XCTAssertEqual(f.rows[0].fields.count, 4) // value, attribute_id, element_id, value_branch_id
        XCTAssertTrue(f.rows[0].fields.allSatisfy { $0.id > 0 })
    }
}
