// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Tests of the catalogs tree, catalog preferences, projections and
// branches view-models.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class OtherModelsTests: QualifierTestCase {
    func testCatalogTreeCreateRenameDeleteUndo() {
        let tree = QualifierTreeModel(engine: engine, accessRules: rules, language: .english)
        defer { tree.close() }
        let q = tree.createCatalog(name: "Cat A")
        XCTAssertNotNil(q)
        XCTAssertEqual(engine.qualifier(withId: q!.id)?.name, "Cat A")
        XCTAssertEqual(tree.rows.map(\.title), ["Cat A"])
        undo() // rename
        undo() // creation
        XCTAssertEqual(tree.rows.count, 0)
        XCTAssertNil(engine.qualifier(withId: q!.id))
        redo(); redo()
        XCTAssertEqual(tree.rows.map(\.title), ["Cat A"])
        let id = tree.rows[0].elementId!
        tree.table.select(elementIds: [id])
        XCTAssertTrue(tree.isEnabled(.deleteElement))
        XCTAssertTrue(tree.confirmDelete(tree.delete()))
        XCTAssertEqual(tree.rows.count, 0)
        XCTAssertTrue(engine.qualifiers().isEmpty)
        undo()
        XCTAssertEqual(tree.rows.map(\.title), ["Cat A"])
        XCTAssertEqual(engine.qualifiers().map(\.name), ["Cat A"])
    }

    func testCatalogCanAddChildRuleAndCloseNotification() {
        let tree = QualifierTreeModel(engine: engine, accessRules: rules, language: .english)
        defer { tree.close() }
        let a = tree.createCatalog(name: "A")!
        tree.table.selection = []
        tree.table.leadSelection = nil
        let b = tree.createCatalog(name: "B")!
        let aId = tree.elementId(forQualifier: a.id)!
        let bId = tree.elementId(forQualifier: b.id)!
        // A has items -> can't become a folder
        let m = ElementTableModel(engine: engine, accessRules: rules, qualifier: engine.qualifier(withId: a.id)!)
        m.addElement()
        m.close()
        XCTAssertFalse(tree.table.canDrop(ids: [bId], target: .on(elementId: aId)))
        var closed: [Int] = []
        tree.onCloseQualifier = { closed.append($0) }
        XCTAssertTrue(tree.table.canDrop(ids: [aId], target: .on(elementId: bId)))
        XCTAssertTrue(tree.table.drop(ids: [aId], target: .on(elementId: bId)))
        XCTAssertEqual(closed, [b.id])
        XCTAssertEqual(tree.rows.map { "\($0.code) \($0.title)" }, ["1 B", "1.1 A"])
        tree.table.select(elementIds: [bId])
        XCTAssertTrue(tree.isEnabled(.convertQualifierToElements))
        XCTAssertEqual(tree.groupConversionPreview(elementId: bId).map(\.name), ["A"])
    }

    func testConvertGroupToCatalogAndBack() {
        let tree = QualifierTreeModel(engine: engine, accessRules: rules, language: .english)
        defer { tree.close() }
        let folder = tree.createCatalog(name: "Folder")!
        let folderId = tree.elementId(forQualifier: folder.id)!
        tree.table.select(elementIds: [folderId])
        let childId = tree.table.addChildElement()!
        tree.table.rename(elementId: childId, to: "Child", allowDuplicateName: true)
        let child = tree.qualifier(forElement: childId)!
        let name = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        engine.startUserTransaction()
        name.name = "N"
        engine.updateAttribute(name)
        child.attributes = [name]
        child.attributeForName = name.id
        engine.updateQualifier(child)
        engine.commitUserTransaction()
        let cm = ElementTableModel(engine: engine, accessRules: rules, qualifier: engine.qualifier(withId: child.id)!)
        addElements(cm, ["x", "y"])
        cm.close()
        tree.table.select(elementIds: [folderId])
        XCTAssertTrue(tree.isEnabled(.convertQualifierToElements))
        tree.convertGroupToCatalog(elementId: folderId)
        let dest = engine.qualifier(withId: folder.id)!
        XCTAssertEqual(dest.attributes.map(\.name), ["N"])
        XCTAssertEqual(freshOutline(dest), ["1 Child", "1.1 x", "1.2 y"])
        undo()
        XCTAssertEqual(freshOutline(engine.qualifier(withId: child.id)!), ["1 x", "2 y"])
        XCTAssertEqual(freshOutline(engine.qualifier(withId: folder.id)!), [])
        // first level -> catalogs (TableTabView action)
        redo()
        let dm = ElementTableModel(engine: engine, accessRules: rules, qualifier: engine.qualifier(withId: folder.id)!)
        defer { dm.close() }
        XCTAssertTrue(dm.isEnabled(.elementsToQualifier))
        XCTAssertEqual(dm.firstLevelConversionPreview().map(\.name), ["Child"])
        dm.convertFirstLevelToQualifiers()
        tree.table.expandAll()
        XCTAssertTrue(tree.rows.contains { $0.title == "Child" && $0.depth == 1 })
        undo()
        XCTAssertEqual(freshOutline(engine.qualifier(withId: folder.id)!), ["1 Child", "1.1 x", "1.2 y"])
    }

    func testQualifierPreferences() {
        let q = makeQualifier("Q")
        let num = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Double", isComparable: true))
        engine.startUserTransaction(); num.name = "Num"; engine.updateAttribute(num); engine.commitUserTransaction()
        let p = QualifierPreferencesModel(engine: engine, accessRules: rules, qualifier: q, language: .english)
        XCTAssertEqual(p.title, "Catalog preferences")
        XCTAssertEqual(p.order, [q.attributes[0].id])
        XCTAssertEqual(p.attributeForName, q.attributeForName)
        p.setChecked(num.id, true)
        XCTAssertEqual(p.order, [q.attributes[0].id, num.id])
        XCTAssertEqual(p.nameCandidates.map(\.id), [q.attributes[0].id])
        p.moveOrderUp([1])
        p.setHistory(num.id, true)
        XCTAssertTrue(p.save())
        let saved = engine.qualifier(withId: q.id)!
        XCTAssertEqual(saved.attributes.map(\.id), [num.id, q.attributes[0].id])
        XCTAssertEqual(StandardAttributesPlugin.historyQualifiers(engine)[q.id], [num.id])
        undo()
        XCTAssertEqual(engine.qualifier(withId: q.id)!.attributes.map(\.id), [q.attributes[0].id])
        p.attributeForName = nil
        XCTAssertEqual(p.validate(), ["Set attribute for name"])
        XCTAssertFalse(p.save())
        let created = p.createAttribute(name: "New", type: AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        XCTAssertNotNil(created)
        XCTAssertTrue(p.order.contains(created!.id))
        p.deleteAttributes([created!.id])
        XCTAssertNil(engine.attribute(withId: created!.id))
    }

    func testTableViewPreferencesAndHierarchyEditor() {
        let q = makeQualifier("Q", extra: [AttributeType(pluginName: "Core", typeName: "Text", isComparable: true)])
        let m = ElementTableModel(engine: engine, accessRules: rules, qualifier: q)
        defer { m.close() }
        let prefs = TableViewPreferencesModel(table: m)
        XCTAssertEqual(prefs.columns.map(\.isLocked), [true, false])
        XCTAssertEqual(prefs.hierarchyTitles.first, QualifierStrings.string("BaseHierarchy", language: .current))
        let ed = prefs.makeNewHierarchyEditor()
        ed.moveAllRight()
        ed.moveLeft([q.attributes[0].id])
        XCTAssertEqual(ed.result.attributeIds, [q.attributes[1].id])
        prefs.applyEditor(ed.result, editingExisting: false)
        XCTAssertEqual(prefs.activeHierarchy, 0)
        XCTAssertTrue(prefs.canEditHierarchy)
        prefs.visible.remove(q.attributes[1].id)
        prefs.save()
        XCTAssertEqual(m.columns.count, 1)
        XCTAssertEqual(m.settings.currentHierarchy?.attributeIds, [q.attributes[1].id])
        XCTAssertEqual(engine.properties(path: m.settingsPath!)["hierarchyCount"], "1")
    }

    func testProjectionListDialogAndMatrix() {
        let q1 = makeQualifier("Left")
        let q2 = makeQualifier("Right")
        let lm = ElementTableModel(engine: engine, accessRules: rules, qualifier: q1)
        let rm = ElementTableModel(engine: engine, accessRules: rules, qualifier: q2)
        let l = addElements(lm, ["a", "b"])
        let r = addElements(rm, ["x", "y", "z"])
        lm.close(); rm.close()
        let list = ElementListsModel(engine: engine, accessRules: rules, language: .english)
        defer { list.close() }
        XCTAssertTrue(list.isEnabled(.createElementList))
        let dlg = list.preferences()
        dlg.name = "P"
        XCTAssertEqual(dlg.validate(), "Some needed preferences are not set")
        dlg.qualifier1Id = q1.id
        dlg.qualifier2Id = q1.id
        XCTAssertNotNil(dlg.validate())
        dlg.qualifier2Id = q2.id
        let attr = dlg.save()!
        XCTAssertEqual(list.items.map(\.name), ["P"])
        XCTAssertTrue(engine.qualifier(withId: q1.id)!.attributes.contains(attr))
        let edit = list.preferences(for: attr.id)
        XCTAssertTrue(edit.catalogsLocked)
        XCTAssertEqual(edit.qualifier2Id, q2.id)

        let mx = ElementListModel(engine: engine, accessRules: rules, attribute: attr, language: .english)
        defer { mx.close() }
        XCTAssertEqual(mx.rowItems.map(\.name), ["a", "b"])
        XCTAssertEqual(mx.columnItems.map(\.name), ["x", "y", "z"])
        XCTAssertTrue(mx.showsCheckboxes)
        mx.setLinked(rowElementId: l[0], columnElementId: r[1], true)
        XCTAssertTrue(mx.cell(rowElementId: l[0], columnElementId: r[1]).isLinked)
        XCTAssertEqual(mx.linkedIds(of: r[1]), [l[0]])
        mx.isReverted = true
        XCTAssertEqual(mx.rowItems.map(\.name), ["x", "y", "z"])
        XCTAssertTrue(mx.cell(rowElementId: r[1], columnElementId: l[0]).isLinked)
        undo()
        XCTAssertFalse(mx.cell(rowElementId: r[1], columnElementId: l[0]).isLinked)
        mx.isReverted = false
        // variants
        edit.variantsText = "A\nB\n"
        edit.save()
        XCTAssertEqual(mx.pickerItems, ["", "A", "B"])
        XCTAssertFalse(mx.showsCheckboxes)
        mx.setVariant(rowElementId: l[1], columnElementId: r[2], "A")
        mx.setVariant(rowElementId: l[1], columnElementId: r[2], "B")
        XCTAssertEqual(mx.cell(rowElementId: l[1], columnElementId: r[2]).connectionType, "B")
        XCTAssertEqual(mx.linkedIds(of: l[1]), [r[2]], "variant change replaces, no duplicate link")
        mx.setVariant(rowElementId: l[1], columnElementId: r[2], "")
        XCTAssertFalse(mx.cell(rowElementId: l[1], columnElementId: r[2]).isLinked)

        // two-tree view
        let tv = ElementListLinkModel(engine: engine, accessRules: rules, attribute: attr, language: .english)
        defer { tv.close() }
        XCTAssertEqual(tv.left.columns.count, 1, "projection column hidden by default")
        tv.selectMaster(.left, elementId: l[0])
        XCTAssertEqual(tv.right.selectType, .check)
        tv.toggleLink(elementId: r[0])
        XCTAssertEqual(Set(tv.right.checkedElementIds), [r[0]])
        XCTAssertEqual(tv.lines, [ElementListLinkModel.Line(leftElementId: l[0], rightElementId: r[0], color: .black)])
        tv.isReverted = true
        XCTAssertEqual(engine.properties(path: ElementListLinkModel.settingsPathPrefix + "\(attr.id).xml")["REVERT"], "true")

        // delete
        list.selection = [attr.id]
        XCTAssertTrue(list.canDeleteSelection)
        list.deleteSelected()
        XCTAssertTrue(list.items.isEmpty)
        XCTAssertFalse(engine.qualifier(withId: q1.id)!.attributes.contains { $0.id == attr.id })
        undo()
        XCTAssertEqual(list.items.map(\.name), ["P"])
    }

    func testBranches() {
        let b = BranchesModel(engine: engine, language: .english)
        defer { b.close() }
        XCTAssertEqual(b.rows.count, 1)
        XCTAssertEqual(b.rows[0].title, "Root version")
        XCTAssertTrue(b.rows[0].isActive)
        b.selectedBranchId = b.rows[0].id
        XCTAssertFalse(b.isEnabled(.activateBranch))
        XCTAssertTrue(b.isEnabled(.addBranchChild))
        XCTAssertFalse(b.isEnabled(.editBranchComment))
        let id = b.createChildBranch(reason: "First")
        XCTAssertNotNil(id)
        XCTAssertEqual(b.rows.count, 2)
        XCTAssertEqual(b.selectedBranchId, id)
        XCTAssertEqual(b.rows[1].title, "First (editable)")
        XCTAssertTrue(b.rows[1].isActive)
        XCTAssertTrue(b.isEnabled(.editBranchComment))
        b.editSelectedReason("Changed")
        XCTAssertEqual(b.rows[1].reason, "Changed")
        b.selectedBranchId = 0
        XCTAssertTrue(b.isEnabled(.activateBranch))
        XCTAssertFalse(b.isEnabled(.addBranchChild))
        b.activateSelected()
        XCTAssertEqual(b.activeBranchId, 0)
    }

    func testStringsActionsAndSelectors() {
        XCTAssertEqual(QualifierStrings.string("CreateElement", language: .english), "Create new item")
        XCTAssertNotEqual(QualifierStrings.string("CreateElement", language: .russian), "Create new item")
        XCTAssertEqual(QualifierStrings.string("Swift.Action.MoveUp", language: .ukrainian), "Перемістити вгору")
        for d in QualifierActions.all {
            XCTAssertTrue(QualifierStrings.has(d.titleKey), "missing string \(d.titleKey)")
        }
        for key in ["HistoryDialog.title", "Attribute.HistoryTime", "Attribute.HistoryValue", "CheckQualifierFirst",
                    "SelectElementDialog.Title", "SelectElementDialog.NoSelection", "BaseHierarchy", "NewHierarchyType",
                    "EmptyGroupNodeValue", "QialifierPreferenciesDialog.Title", "Error.SetAttributeForName"] {
            XCTAssertTrue(QualifierStrings.has(key), key)
        }
        let tree = QualifierTreeModel(engine: engine, accessRules: rules, language: .english)
        let q = tree.createCatalog(name: "Q")!
        tree.close()
        let sel = QualifierSelectModel(engine: engine, uniqueSelect: true, allowGroups: false)
        XCTAssertEqual(sel.items.map(\.name), ["Q"])
        XCTAssertNotNil(sel.validate())
        sel.toggle(sel.items[0].id)
        XCTAssertEqual(sel.selectedQualifiers.map(\.id), [q.id])
        let dlg = ElementSelectDialogModel(engine: engine, accessRules: rules, qualifier: q, selectType: .radio)
        defer { dlg.close() }
        XCTAssertNotNil(dlg.validate())
    }
}
