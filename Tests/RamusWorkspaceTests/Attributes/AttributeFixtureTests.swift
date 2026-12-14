// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Real-fixture tests: Fixtures/Enterprise activity.rsf through the
// element inspector and the Attributes view.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class AttributeFixtureTests: AttributeEditorTestCase {

    func testInspectorFieldsMatchStoredValues() throws {
        try openFixture()
        let inspector = ElementInspectorModel(engine: engine, language: .en)
        defer { inspector.close() }
        var checkedElements = 0
        var nonEmpty = 0
        for q in engine.qualifiers() {
            for e in engine.elements(qualifierId: q.id).prefix(5) {
                inspector.select(element: e)
                XCTAssertEqual(inspector.fields.map(\.attribute.id), q.attributes.map(\.id), q.name)
                for f in inspector.fields {
                    let raw = engine.attributeValue(element: e, attribute: f.attribute)
                    let ctx = AttributeEditingContext(engine: engine, attribute: f.attribute, element: e, language: .en)
                    let ed = AttributeEditorRegistry.shared.editor(for: f.attribute.attributeType)
                    XCTAssertEqual(f.displayText, ed.displayText(raw, context: ctx), "\(q.name)/\(e.name)/\(f.attribute.name)")
                    XCTAssertFalse(f.isDirty)
                    switch (f.attribute.attributeType.description, raw) {
                    case ("Core.Text", let s as String):
                        XCTAssertEqual(f.value, .text(s)); XCTAssertEqual(f.displayText, s); nonEmpty += 1
                    case ("Core.Double", let d as Double):
                        XCTAssertEqual(f.value, .number(d)); nonEmpty += 1
                    case ("Core.Long", let i as Int):
                        XCTAssertEqual(f.value, .integer(i)); nonEmpty += 1
                    case ("Core.Variant", let s as String):
                        XCTAssertEqual(f.value, .variant(s)); nonEmpty += 1
                    case (_, nil):
                        if f.attribute.attributeType.isLight && f.attribute.attributeType.description != "Core.Table" {
                            XCTAssertEqual(f.value, .empty, f.attribute.name)
                        }
                    default: break
                    }
                }
                checkedElements += 1
            }
        }
        XCTAssertGreaterThan(checkedElements, 10)
        XCTAssertGreaterThan(nonEmpty, 10)

        // The name of a known element is the first field.
        let q = try XCTUnwrap(engine.qualifier(named: "Enterprise activity"))
        let first = try XCTUnwrap(engine.elements(qualifierId: q.id).first)
        let originalName = first.name
        inspector.select(element: first)
        let nameField = try XCTUnwrap(inspector.field(for: q.attributeForName))
        XCTAssertEqual(nameField.displayText, originalName)
        // Edit + undo on the real model.
        XCTAssertTrue(nameField.setText(originalName + " (edited)"))
        XCTAssertEqual(inspector.apply(confirmed: true), .applied)
        XCTAssertEqual(engine.attributeValue(element: first, attribute: nameField.attribute) as? String, originalName + " (edited)")
        undo()
        XCTAssertEqual(nameField.displayText, originalName)
    }

    func testAttributesViewListsFixtureAttributes() throws {
        try openFixture()
        let list = AttributeListModel(engine: engine, language: .en)
        defer { list.close() }
        let ids = Set(list.rows.compactMap(\.attributeId))
        XCTAssertEqual(ids, Set(engine.attributes().map(\.id)))
        for r in list.rows {
            guard let a = r.attributeId.flatMap(engine.attribute(withId:)) else { continue }
            XCTAssertEqual(r.name, a.name)
            XCTAssertEqual(r.typeKey, a.attributeType.description)
            XCTAssertFalse(r.typeName.hasPrefix("AttributeType."), "localised type of \(r.typeKey)")
        }
    }
}
