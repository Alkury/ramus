// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusAttributes

/// The persistent schemas are the .rsf compatibility contract.
final class SchemaTests: XCTestCase {
    static let allTypes: [Persistent.Type] = [
        TextPersistent.self, DoublePersistent.self, LongPersistent.self, DatePersistent.self, BooleanPersistent.self,
        CurrencyPersistent.self, CurrencyPropertyPersistent.self, VariantPersistent.self, VariantPropertyPersistent.self,
        HierarchicalPersistent.self, IconPersistent.self, OtherElementPersistent.self, OtherElementPropertyPersistent.self,
        ElementListPersistent.self, ElementListPropertyPersistent.self, FilePersistent.self, PricePersistent.self,
        TableGroupablePropertyPersistent.self,
    ]

    func testSchemasAreValidAndRegistered() {
        for t in Self.allTypes {
            XCTAssertEqual(t.schema.validationErrors, [], "\(t)")
            XCTAssertTrue(t.schema.persistentType == t, "\(t) must override schema")
            XCTAssertTrue(t.schema.javaClassName.hasPrefix("com.ramussoft.core.attribute.simple."))
            XCTAssertTrue(t.schema.javaClassName.hasSuffix("." + String(describing: t)), "\(t): Java class name keeps the Swift name")
        }
        // Every persistent of the suit's plugins ends up in the factory registry (no trap = no clash).
        let factory = PluginFactory(plugins: SimpleAttributePluginSuit().plugins())
        for t in Self.allTypes {
            XCTAssertTrue(factory.persistentRegistry.type(forJavaClass: t.schema.javaClassName) == t, "\(t)")
        }
    }

    /// Expectations hand-copied from the Java annotations (tables/fields not present in the 2009
    /// fixture files: booleans, prices, currency_properties, table_column_groups, connectionType*).
    func testJavaAnnotationsOfNewerTables() {
        func fields(_ t: Persistent.Type) -> [String] {
            t.schema.allFields.map { "\($0.name):\($0.databaseName):\($0.fieldId):\($0.type.rawValue):\($0.isAutoset ? "A" : "-")\($0.isPrimary ? "P" : "-")" }
        }
        XCTAssertEqual(BooleanPersistent.schema.tableName, "booleans")
        XCTAssertEqual(fields(BooleanPersistent.self),
                       ["attributeId:attribute_id:0:1:AP", "elementId:element_id:1:0:AP", "value:value:2:9:--",
                        "valueBranchId:value_branch_id:-2:10:AP"])
        XCTAssertEqual(PricePersistent.schema.tableName, "prices")
        XCTAssertEqual(PricePersistent.schema.tableType, .oneToMany)
        XCTAssertEqual(fields(PricePersistent.self),
                       ["attributeId:attribute_id:0:1:AP", "elementId:element_id:1:0:AP", "position:position:4:9:-P",
                        "startDate:start_date:3:4:--", "value:value:2:5:--", "valueBranchId:value_branch_id:-2:10:AP"])
        XCTAssertEqual(CurrencyPropertyPersistent.schema.tableName, "currency_properties")
        XCTAssertEqual(fields(CurrencyPropertyPersistent.self),
                       ["attribute:attribute:0:1:AP", "code:code:1:2:--", "valueBranchId:value_branch_id:-2:10:AP"])
        XCTAssertEqual(TableGroupablePropertyPersistent.schema.tableName, "table_column_groups")
        XCTAssertEqual(TableGroupablePropertyPersistent.schema.tableType, .oneToMany)
        XCTAssertEqual(fields(TableGroupablePropertyPersistent.self),
                       ["attribute:attribute:0:1:AP", "name:name:2:2:--", "otherAttribute:other_attribute:1:1:-P",
                        "subName:sub_name:3:2:--", "valueBranchId:value_branch_id:-2:10:AP"])
        XCTAssertEqual(ElementListPersistent.schema.field(named: "connectionType")?.fieldId, 4)
        XCTAssertEqual(ElementListPropertyPersistent.schema.field(named: "connectionTypes")?.fieldId, 3)
        XCTAssertNil(FilePersistent.schema.field(named: "data"), "FilePersistent.data is transient")
    }

    /// Every Core persistent in every fixture's `persistents.xml`/`persistent_fields.xml` must map
    /// to a Swift class with the same table name, table type and fields (name, column, id, type,
    /// autoset, primary).
    func testSchemasMatchFixtureMetadata() throws {
        let fixtures = Fixtures.all
        XCTAssertFalse(fixtures.isEmpty, "no fixtures in \(Fixtures.directory.path)")
        let factory = PluginFactory(plugins: SimpleAttributePluginSuit().plugins())
        var checkedClasses = Set<String>()
        for rsf in fixtures {
            let persistents = try Fixtures.table(rsf, "data/persistents.xml")
            let fields = try Fixtures.table(rsf, "data/persistent_fields.xml")
            XCTAssertFalse(persistents.isEmpty, rsf.lastPathComponent)
            for p in persistents {
                let cls = p["CLASS_NAME"] ?? ""
                guard cls.hasPrefix("com.ramussoft.core.attribute.simple.") else { continue }
                guard let type = factory.persistentRegistry.type(forJavaClass: cls) else {
                    XCTFail("\(rsf.lastPathComponent): no Swift persistent for \(cls)")
                    continue
                }
                checkedClasses.insert(cls)
                let schema = type.schema
                XCTAssertEqual("ramus_attribute_" + (schema.tableName ?? ""), p["TABLE_NAME"], cls)
                XCTAssertEqual(String(schema.tableType.rawValue), p["TABLE_TYPE"], cls)
                let plugin = factory.attributePlugins.first { $0.persistents.contains { $0 == type } }
                XCTAssertEqual(plugin?.name, p["PLUGIN_NAME"], cls)
                XCTAssertEqual(plugin?.typeName, p["TYPE_NAME"], cls)
                let fileFields = fields.filter { $0["PERSISTENT_ID"] == p["PERSISTENT_ID"] }
                XCTAssertFalse(fileFields.isEmpty, cls)
                for f in fileFields {
                    let name = f["FIELD_NAME"] ?? ""
                    guard let d = schema.field(named: name) else {
                        XCTFail("\(cls): field \(name) missing in Swift schema")
                        continue
                    }
                    XCTAssertEqual(d.databaseName, f["FIELD_DATABASE_NAME"], "\(cls).\(name)")
                    XCTAssertEqual(String(d.fieldId), f["FIELD_ID"], "\(cls).\(name)")
                    XCTAssertEqual(String(d.type.rawValue), f["FIELD_TYPE"], "\(cls).\(name)")
                    XCTAssertEqual(d.isAutoset ? "TRUE" : "FALSE", f["FIELD_AUTOSET"], "\(cls).\(name)")
                    XCTAssertEqual(d.isPrimary ? "TRUE" : "FALSE", f["FIELD_PRIMARY"], "\(cls).\(name)")
                }
                // Swift-only fields must be the known post-2009 additions.
                let fileNames = Set(fileFields.compactMap { $0["FIELD_NAME"] })
                let extra = schema.fields.map { $0.name }.filter { !fileNames.contains($0) }
                XCTAssertTrue(Set(extra).isSubset(of: ["connectionType", "connectionTypes", "position"]), "\(cls): unexpected \(extra)")
            }
        }
        XCTAssertEqual(checkedClasses.count, 14, "\(checkedClasses.sorted())")
    }

    func testPersistentFactoryRowsUseJavaTableNames() {
        let factory = PluginFactory(plugins: SimpleAttributePluginSuit().plugins())
        let pf = PersistentFactory(prefix: "ramus_", plugins: factory.attributePlugins)
        pf.rebuild()
        let row = pf.row(forClassName: "com.ramussoft.core.attribute.simple.HierarchicalPersistent")
        XCTAssertEqual(row?.tableName, "ramus_attribute_hierarchicals")
        XCTAssertEqual(row?.pluginName, "Core")
        XCTAssertEqual(row?.typeName, "Hierarchical")
        XCTAssertEqual(pf.row(forClassName: "com.ramussoft.core.attribute.simple.ElementListPropertyPersistent")?.typeName,
                       "ElementList")
    }

    func testJavaEqualityOverrides() {
        let a = HierarchicalPersistent(parentElementId: 1, previousElementId: 2)
        let b = HierarchicalPersistent(a)
        b.elementId = 99
        XCTAssertEqual(a, b)
        XCTAssertEqual(b.attributeId, -1, "copy constructor doesn't copy autoset ids")
        b.iconId = nil
        XCTAssertEqual(b.iconId, -1, "setIconId(null) == -1")
        XCTAssertEqual(a.description, "Parent: 1, Prev: 2")
        let e1 = ElementListPersistent(element1Id: 1, element2Id: 2)
        let e2 = ElementListPersistent(element1Id: 1, element2Id: 2)
        e2.attributeId = 7
        XCTAssertEqual(e1, e2)
        e2.connectionType = "x"
        XCTAssertNotEqual(e1, e2)
        XCTAssertEqual(e2.description, "x")
        XCTAssertTrue(ElementListPersistent(element1Id: 1, element2Id: 5) < ElementListPersistent(element1Id: 2, element2Id: 0))
        let r = PersistentRecord(["iconId": .null, "parentElementId": .int(3), "previousElementId": .int(-1)])
        let fromFile = HierarchicalPersistent(record: r)
        XCTAssertEqual(fromFile.iconId, -1)
        XCTAssertEqual(fromFile.parentElementId, 3)
    }
}
