// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.standard.StandardAttributesPlugin.

import Foundation
import RamusCore

/// Java `StandardAttributesPlugin` (plugin name "Core"): maintains the system qualifiers that
/// mirror the model's metadata and keeps them in sync through engine listeners:
///
/// * `QualifiersQualifier` — one element per user qualifier (`QualifierId`, `AttributeName`,
///   `QualifierAttributes` element list -> `AttributesQualifier`, hierarchy);
/// * `AttributesQualifier` — one element per user attribute (`AttributeId`, `AttributeName`,
///   `AttributeTypeName`, hierarchy);
/// * `IconsQualifier` (icons + per-qualifier leaf/open/closed folder icon settings);
/// * `HistoryQualifier` (attribute value history, configured in `/properties/standard.xml`);
/// * the `TableQualifier_<attributeId>` system qualifiers holding the rows of Core.Table
///   attributes (linked to their owner element via `TableElementIdAttribute`).
///
/// Other modules mostly use the static helpers (`qualifiersQualifier(engine)`,
/// `tableElements(engine, attribute:element:)`, `hierarchicalAttribute(engine)`, ...), which find
/// the plugin instance through the engine's plugin property `"Core"/"StandardAttributesPlugin"`.
open class StandardAttributesPlugin: AbstractPlugin {
    private static let TABLE_QUALIFIER = "TableQualifier_"

    public static let STANDARD_ATTRIBUTES_PLUGIN = "StandardAttributesPlugin"
    /// Name attribute for qualifiers and attributes.
    public static let ATTRIBUTE_NAME = "AttributeName"
    /// Text attribute holding an attribute's type (`"Core.Text"`...).
    public static let ATTRIBUTE_TYPE_NAME = "AttributeTypeName"
    /// Long attribute: id of the real attribute.
    public static let ATTRIBUTE_ID = "AttributeId"
    /// Long attribute: id of the real qualifier.
    public static let QUALIFIER_ID = "QualifierId"
    /// ElementList attribute: qualifier -> its attributes.
    public static let QUALIFIER_ATTRIBUTES = "QualifierAttributes"
    /// Qualifier whose elements mirror the non-system qualifiers.
    public static let QUALIFIERS_QUALIFIER = "QualifiersQualifier"
    /// Qualifier whose elements mirror the non-system attributes.
    public static let ATTRIBUTES_QUALIFIER = "AttributesQualifier"
    /// Qualifier with all saved icons.
    public static let ICONS_QUALIFIER = "IconsQualifier"
    /// Attribute holding an icon.
    public static let ICONS_ATTRIBUTE = "IconsAttribute"
    public static let TABLE_ELEMENT_ID_ATTRIBUTE = "TableElementIdAttribute"
    public static let ICONS_QUALIFIER_LEAFS = "IconsQualifierLeafs"
    public static let ICONS_QUALIFIER_OPEN_FOLDERS = "IconsQualifierOpenFolders"
    public static let ICONS_QUALIFIER_CLOSED_FOLDERS = "IconsQualifierClosedFolders"
    public static let QUALIFIER_HISTORY = "HistoryQualifier"
    public static let ATTRIBUTE_HISTORY_ELEMENT = "HistoryElementAttribute"
    public static let ATTRIBUTE_HISTORY_ATTRIBUTE = "HistoryAttributeAttribute"
    public static let ATTRIBUTE_HISTORY_TIME = "HistoryTimeAttribute"
    /// Java `PROPERTIES`: stream with the history configuration.
    public static let PROPERTIES = "/properties/standard.xml"
    /// Java `HISTORY_QUALIFIER_KEY`: property key prefix, `HISTORY_QUALIFIER_<qualifierId>` =
    /// space separated attribute ids.
    public static let HISTORY_QUALIFIER_KEY = "HISTORY_QUALIFIER_"

    private static let staticLock = NSLock()
    nonisolated(unsafe) private static var _autocreateFromQualifiers = false
    nonisolated(unsafe) private static var _defaultDisableAutoupdate = false

    private var disableAutoupdate = false
    private var attributes: Qualifier!
    private var qualifiers: Qualifier!
    private var aList: Attribute!
    private var aQualifierId: Attribute!
    private var aAttributeId: Attribute!
    private var nameAttribute: Attribute!
    private var attributeTypeName: Attribute!
    private var iconsQualifier: Qualifier?
    private var iconsAttribute: Attribute?
    private var iconsQualifierLeafs: Attribute?
    private var iconsQualifierOpenFolders: Attribute?
    private var iconsQualifierClosedFolders: Attribute?
    private var tableElementIdAttribute: Attribute!
    private var historyTime: Attribute!
    private var historyElement: Attribute!
    private var historyAttribute: Attribute!
    private var historyQualifier: Qualifier!
    private var historyQualifiersMap: [Int: [Int]] = [:]
    /// Java `tableQualifierIds` (a `Vector<Long>`; may contain duplicates, as in Java).
    private var tableQualifierIds: [Int] = []

    /// Java `currentThread`/`threadLocker`: re-entrancy guard of the listeners.
    private let threadLocker = NSLock()
    private var currentThread: Thread?

    /// Listeners registered on the engine (kept to make ownership explicit).
    private var listeners: [AnyObject] = []

    /// Java constructor: consumes the one-shot `setDefaultDisableAutoupdate(true)` flag.
    public override init() {
        super.init()
        StandardAttributesPlugin.staticLock.lock()
        if StandardAttributesPlugin._defaultDisableAutoupdate {
            StandardAttributesPlugin._defaultDisableAutoupdate = false
            disableAutoupdate = true
        }
        StandardAttributesPlugin.staticLock.unlock()
    }

    open override var name: String { "Core" }

    // MARK: - Delete rules

    /// Java `canDeleteElements`: an element of the qualifiers-qualifier can be deleted only if
    /// its qualifier can.
    open override func canDeleteElements(_ elementIds: [Int], engine: IEngine) -> Bool {
        var vector: [Int] = []
        for elementId in elementIds {
            let qualifierId = engine.qualifierId(forElement: elementId)
            if !vector.contains(qualifierId) {
                vector.append(qualifierId)
                if qualifierId == qualifiers.id {
                    let lists = engine.binaryAttribute(elementId: elementId, attributeId: aQualifierId.id)
                    guard let long1 = (lists.first?.first as? LongPersistent)?.value else { continue }
                    if !rules.canDeleteQualifier(long1) { return false }
                    continue
                }
            }
        }
        return true
    }

    // MARK: - Re-entrancy guard

    private func isCurrentThread() -> Bool {
        threadLocker.lock(); defer { threadLocker.unlock() }
        return currentThread === Thread.current
    }

    private func setCurrentThread(_ t: Thread?) {
        threadLocker.lock(); currentThread = t; threadLocker.unlock()
    }

    /// Java `try { currentThread = Thread.currentThread(); body } finally { currentThread = null; }`.
    private func guarded(_ body: () -> Void) {
        setCurrentThread(Thread.current)
        defer { setCurrentThread(nil) }
        body()
    }

    // MARK: - Initialization

    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        let core = name
        engine.setPluginProperty(pluginName: core, key: Self.STANDARD_ATTRIBUTES_PLUGIN, value: self)
        precondition(attributes == nil && qualifiers == nil, "Plugin has already been inted")
        qualifiers = engine.systemQualifier(named: Self.QUALIFIERS_QUALIFIER)
        attributes = engine.systemQualifier(named: Self.ATTRIBUTES_QUALIFIER)
        iconsQualifier = engine.systemQualifier(named: Self.ICONS_QUALIFIER)
        historyQualifier = engine.systemQualifier(named: Self.QUALIFIER_HISTORY)
        if historyQualifier == nil {
            let hq = engine.createSystemQualifier()
            hq.name = Self.QUALIFIER_HISTORY
            historyQualifier = hq
            historyElement = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
            historyElement.name = Self.ATTRIBUTE_HISTORY_ELEMENT
            engine.updateAttribute(historyElement)
            historyAttribute = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
            historyAttribute.name = Self.ATTRIBUTE_HISTORY_ATTRIBUTE
            engine.updateAttribute(historyAttribute)
            historyTime = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Date", isComparable: true))
            historyTime.name = Self.ATTRIBUTE_HISTORY_TIME
            engine.updateAttribute(historyTime)
            hq.systemAttributes.append(historyElement)
            hq.systemAttributes.append(historyAttribute)
            hq.systemAttributes.append(historyTime)
            engine.updateQualifier(hq)
        } else {
            historyElement = engine.systemAttribute(named: Self.ATTRIBUTE_HISTORY_ELEMENT)
            historyAttribute = engine.systemAttribute(named: Self.ATTRIBUTE_HISTORY_ATTRIBUTE)
            historyTime = engine.systemAttribute(named: Self.ATTRIBUTE_HISTORY_TIME)
        }

        for qualifier in engine.systemQualifiers() where qualifier.name.hasPrefix(Self.TABLE_QUALIFIER) {
            tableQualifierIds.append(qualifier.id)
        }

        precondition((qualifiers == nil) == (attributes == nil),
                     "Attributes and qualifiers must inited both in the same time.")
        if qualifiers == nil {
            initQualifiers(engine)
        } else {
            loadAttributes()
        }

        iconsAttribute = engine.systemAttribute(named: Self.ICONS_ATTRIBUTE)
        iconsQualifierLeafs = engine.systemAttribute(named: Self.ICONS_QUALIFIER_LEAFS)
        iconsQualifierOpenFolders = engine.systemAttribute(named: Self.ICONS_QUALIFIER_OPEN_FOLDERS)
        iconsQualifierClosedFolders = engine.systemAttribute(named: Self.ICONS_QUALIFIER_CLOSED_FOLDERS)
        tableElementIdAttribute = engine.systemAttribute(named: Self.TABLE_ELEMENT_ID_ATTRIBUTE)
        if iconsQualifier == nil {
            createIconsQualifier(engine)
        }
        if tableElementIdAttribute == nil {
            createTableElementIdAttribute(engine)
        }

        engine.setPluginProperty(pluginName: core, key: Self.ATTRIBUTES_QUALIFIER, value: attributes)
        engine.setPluginProperty(pluginName: core, key: Self.QUALIFIERS_QUALIFIER, value: qualifiers)
        engine.setPluginProperty(pluginName: core, key: Self.ATTRIBUTE_NAME, value: nameAttribute)
        engine.setPluginProperty(pluginName: core, key: Self.QUALIFIER_ID, value: aQualifierId)
        engine.setPluginProperty(pluginName: core, key: Self.ATTRIBUTE_TYPE_NAME, value: attributeTypeName)
        engine.setPluginProperty(pluginName: core, key: Self.ATTRIBUTE_ID, value: aAttributeId)
        engine.setPluginProperty(pluginName: core, key: Self.QUALIFIER_ATTRIBUTES, value: aList)
        engine.setPluginProperty(pluginName: core, key: Self.ICONS_QUALIFIER, value: iconsQualifier)
        engine.setPluginProperty(pluginName: core, key: Self.ICONS_ATTRIBUTE, value: iconsAttribute)
        engine.setPluginProperty(pluginName: core, key: Self.ICONS_QUALIFIER_LEAFS, value: iconsQualifierLeafs)
        engine.setPluginProperty(pluginName: core, key: Self.ICONS_QUALIFIER_OPEN_FOLDERS, value: iconsQualifierOpenFolders)
        engine.setPluginProperty(pluginName: core, key: Self.ICONS_QUALIFIER_CLOSED_FOLDERS, value: iconsQualifierClosedFolders)

        installQualifierListener(engine)
        installAttributeListener(engine)
        installQualifiersElementAttributeListener(engine)
        installAttributesElementAttributeListener(engine)
        installGlobalElementAttributeListener(engine)
        installQualifiersElementListener(engine)
        installGlobalElementListener(engine)
        let streamListener = StreamAdapter(streamUpdated: { [weak self] event in
            guard let self = self, !event.isJournaled else { return }
            if event.path == Self.PROPERTIES {
                self.loadHistoryQualifiers(!self.disableAutoupdate && !event.isJournaled)
            }
        })
        listeners.append(streamListener)
        engine.addStreamListener(streamListener)
        loadHistoryQualifiers(false)
    }

    // MARK: Qualifier listener

    private func installQualifierListener(_ engine: Engine) {
        unowned let engine = engine
        let l = QualifierAdapter(
            qualifierCreated: { [weak self] event in
                guard let self = self else { return }
                if !StandardAttributesPlugin.isAutocreateFromQualifiers { return }
                if self.disableAutoupdate || event.isJournaled { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let e = event.engine ?? engine
                    guard let q = event.newQualifier else { return }
                    let element = e.createElement(qualifierId: self.qualifiers.id)
                    e.setAttributeValue(element: element, attribute: self.aQualifierId, value: q.id)
                    e.setAttributeValue(element: element, attribute: self.nameAttribute, value: "")
                }
            },
            qualifierDeleted: { [weak self] event in
                guard let self = self, let qualifier = event.oldQualifier else { return }
                if qualifier.isSystem && qualifier.name.hasPrefix(Self.TABLE_QUALIFIER) {
                    if let i = self.tableQualifierIds.firstIndex(of: qualifier.id) {
                        self.tableQualifierIds.remove(at: i)
                    }
                }
                if event.isJournaled || self.disableAutoupdate { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let e = event.engine ?? engine
                    let elements = e.findElements(qualifierId: self.qualifiers.id, attribute: self.aQualifierId,
                                                  value: qualifier.id)
                    if elements.count != 1 { return }
                    e.deleteElement(id: elements[0].id)
                }
            },
            qualifierUpdated: { [weak self] event in
                guard let self = self, let newQualifier = event.newQualifier else { return }
                if newQualifier.isSystem && newQualifier.name.hasPrefix(Self.TABLE_QUALIFIER) {
                    self.tableQualifierIds.append(newQualifier.id)
                }
                if event.isJournaled || self.disableAutoupdate { return }
                let attributesToRemove = Self.attributesToRemove(event)
                var allElements: [Element]?
                for attribute in attributesToRemove where attribute.attributeType.description == "Core.Table" {
                    if allElements == nil {
                        allElements = engine.elements(qualifierId: newQualifier.id)
                    }
                    for element in allElements ?? [] {
                        for element2 in Self.tableElements(engine, attribute: attribute, element: element) {
                            engine.deleteElement(id: element2.id)
                        }
                    }
                }
                if newQualifier.isSystem { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let e = event.engine ?? engine
                    let elements = e.findElements(qualifierId: self.qualifiers.id, attribute: self.aQualifierId,
                                                  value: newQualifier.id)
                    if elements.count != 1 {
                        // Java: "Not registered qualifier was updated, or data integrity wrong." (ignored)
                        return
                    }
                    e.setAttributeValue(element: elements[0], attribute: self.nameAttribute, value: newQualifier.name)
                    var pList: [ElementListPersistent] = []
                    for a in newQualifier.attributes {
                        if self.isSystem(a.attributeType) { continue }
                        let ems = e.findElements(qualifierId: self.attributes.id, attribute: self.aAttributeId, value: a.id)
                        if ems.count != 1 {
                            // Java threw RuntimeException; the update of the mirror is abandoned.
                            javaWarning("Fatal error, not registered attribute was removed, or data integrity wrong.")
                            return
                        }
                        pList.append(ElementListPersistent(element1Id: elements[0].id, element2Id: ems[0].id))
                    }
                    e.setAttributeValue(element: elements[0], attribute: self.aList, value: pList)
                }
            })
        listeners.append(l)
        engine.addQualifierListener(l)
    }

    /// Java anonymous `getAttributesToRemove` + `diff`.
    private static func attributesToRemove(_ event: QualifierEvent) -> [Attribute] {
        var res: [Attribute] = []
        guard let old = event.oldQualifier, let new = event.newQualifier else { return res }
        for a in old.attributes where !new.attributes.contains(where: { $0 == a }) { res.append(a) }
        for a in old.systemAttributes where !new.systemAttributes.contains(where: { $0 == a }) { res.append(a) }
        return res
    }

    // MARK: Attribute listener

    private func installAttributeListener(_ engine: Engine) {
        unowned let engine = engine
        let l = AttributeAdapter(
            attributeUpdated: { [weak self] event in
                guard let self = self, let attribute = event.attribute else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                if self.isSystem(attribute.attributeType) { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let e = event.engine ?? engine
                    let elements = e.findElements(qualifierId: self.attributes.id, attribute: self.aAttributeId,
                                                  value: attribute.id)
                    if elements.count != 1 { return }
                    e.setAttributeValue(element: elements[0], attribute: self.nameAttribute, value: attribute.name)
                }
            },
            attributeCreated: { [weak self] event in
                guard let self = self, let attribute = event.attribute else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                if self.isSystem(attribute.attributeType) { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let lastId = self.lastAttributeElementId(engine)
                    let hp = HierarchicalPersistent()
                    hp.iconId = -1
                    hp.parentElementId = -1
                    hp.previousElementId = lastId
                    let e = event.engine ?? engine
                    let element = e.createElement(qualifierId: self.attributes.id)
                    e.setAttributeValue(element: element, attribute: self.aAttributeId, value: attribute.id)
                    e.setAttributeValue(element: element, attribute: Self.hierarchicalAttribute(engine), value: hp)
                    e.setAttributeValue(element: element, attribute: self.nameAttribute, value: "")
                    e.setAttributeValue(element: element, attribute: self.attributeTypeName,
                                        value: attribute.attributeType.description)
                }
            },
            attributeDeleted: { [weak self] event in
                guard let self = self else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                guard let old = (event.oldValue as? Attribute) ?? event.attribute else { return }
                if old.attributeType.description == "Core.Table" {
                    if let qualifier = Self.tableQualifier(engine, forAttribute: old) {
                        engine.deleteQualifier(id: qualifier.id)
                    }
                }
                if self.isSystem(old.attributeType) { return }
                if self.isCurrentThread() { return }
                self.guarded {
                    let e = event.engine ?? engine
                    let elements = e.findElements(qualifierId: self.attributes.id, attribute: self.aAttributeId,
                                                  value: (event.attribute ?? old).id)
                    if elements.count != 1 {
                        // Java threw RuntimeException.
                        javaWarning("Fatal error, not registered qualifier was removed, or data integrity wrong.")
                        return
                    }
                    e.deleteElement(id: elements[0].id)
                }
            },
            beforeAttributeDeleted: { [weak self] event in
                guard let self = self else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                guard let attribute = event.attribute else { return }
                let e = event.engine ?? engine
                if attribute.attributeType.description == "Core.Table" {
                    if let qualifier = Self.tableQualifier(e, forAttribute: attribute) {
                        for element in e.elements(qualifierId: qualifier.id) {
                            e.deleteElement(id: element.id)
                        }
                    }
                }
            })
        listeners.append(l)
        engine.addAttributeListener(l)
    }

    /// Java anonymous `getLastId()`: the last element (in hierarchy order) of the attributes
    /// qualifier. Java asked H2 for the first element whose id is not anybody's
    /// `previous_element_id` (primary-key order) and fell back to scanning the hierarchy values;
    /// both are done here on the engine data (lowest id wins when the chain is broken).
    private func lastAttributeElementId(_ engine: Engine) -> Int {
        let h = Self.hierarchicalAttribute(engine)
        let hash = engine.elements(qualifier: attributes, attributes: [h])
        var previous = Set<Int>()
        for (_, objects) in hash {
            if let hp = objects.first as? HierarchicalPersistent { previous.insert(hp.previousElementId) }
        }
        let candidates = hash.keys.map { $0.id }.filter { !previous.contains($0) }
        return candidates.min() ?? -1
    }

    // MARK: Element-attribute listeners

    private func installQualifiersElementAttributeListener(_ engine: Engine) {
        unowned let engine = engine
        let l = ElementAttributeAdapter { [weak self] event in
            guard let self = self else { return }
            if event.isJournaled || self.disableAutoupdate { return }
            guard let eventAttribute = event.attribute else { return }
            let e = event.engine ?? engine
            if eventAttribute == self.aQualifierId {
                guard let qid = JavaValue.long(event.newValue), let q = e.qualifier(withId: qid) else { return }
                let elements = e.findElements(qualifierId: self.qualifiers.id, attribute: self.aQualifierId, value: q.id)
                if elements.count != 1 { return }
                var pList: [ElementListPersistent] = []
                for a in q.attributes {
                    let ems = e.findElements(qualifierId: self.attributes.id, attribute: self.aAttributeId, value: a.id)
                    if ems.count != 1 {
                        javaWarning("Fatal error, not registered attribute was removed, or data integrity wrong.")
                        return
                    }
                    pList.append(ElementListPersistent(element1Id: elements[0].id, element2Id: ems[0].id))
                }
                let element = elements[0]
                element.qualifierId = self.qualifiers.id
                e.setAttributeValue(element: element, attribute: self.aList, value: pList)
            }
            if self.isCurrentThread() { return }
            self.guarded {
                guard let element = event.element else { return }
                if eventAttribute == self.nameAttribute {
                    guard let qid = JavaValue.long(e.attributeValue(element: element, attribute: self.aQualifierId)),
                          let qualifier = e.qualifier(withId: qid) else { return }
                    qualifier.name = (event.newValue as? String) ?? ""
                    e.updateQualifier(qualifier)
                } else if eventAttribute == self.aList {
                    guard let qid = JavaValue.long(e.attributeValue(element: element, attribute: self.aQualifierId)),
                          let qualifier = e.qualifier(withId: qid) else { return }
                    let list = (e.attributeValue(element: element, attribute: self.aList) as? [ElementListPersistent]) ?? []
                    var attrs: [Attribute] = []
                    for p in list {
                        guard let attr = e.element(withId: p.element2Id),
                              let aid = JavaValue.long(e.attributeValue(element: attr, attribute: self.aAttributeId)),
                              let a = e.attribute(withId: aid) else { continue }
                        attrs.append(a)
                    }
                    var al = qualifier.attributes
                    for i in stride(from: al.count - 1, through: 0, by: -1) where !attrs.contains(where: { $0 == al[i] }) {
                        al.remove(at: i)
                    }
                    for a in attrs where !al.contains(where: { $0 == a }) {
                        al.append(a)
                    }
                    qualifier.attributes = al
                    e.updateQualifier(qualifier)
                }
            }
        }
        listeners.append(l)
        engine.addElementAttributeListener(l, qualifier: qualifiers)
    }

    private func installAttributesElementAttributeListener(_ engine: Engine) {
        unowned let engine = engine
        let l = ElementAttributeAdapter { [weak self] event in
            guard let self = self else { return }
            if event.isJournaled || self.disableAutoupdate { return }
            if self.isCurrentThread() { return }
            let e = event.engine ?? engine
            self.guarded {
                guard event.attribute == self.nameAttribute, let element = event.element else { return }
                guard let aid = JavaValue.long(e.attributeValue(element: element, attribute: self.aAttributeId)),
                      let attribute = e.attribute(withId: aid) else { return }
                attribute.name = (event.newValue as? String) ?? ""
                e.updateAttribute(attribute)
            }
        }
        listeners.append(l)
        engine.addElementAttributeListener(l, qualifier: attributes)
    }

    /// Java's `addElementAttributeListener(null, ...)`: forwards changes of table rows to their
    /// owner element (as an event on the Table attribute) and records attribute history.
    private func installGlobalElementAttributeListener(_ engine: Engine) {
        unowned let engine = engine
        let l = ElementAttributeAdapter { [weak self] event in
            guard let self = self else { return }
            if self.disableAutoupdate { return }
            guard let element = event.element, let eventAttribute = event.attribute else { return }
            if self.tableQualifierIds.contains(element.qualifierId) {
                let parentElementId: Any?
                if eventAttribute == self.tableElementIdAttribute {
                    parentElementId = event.newValue
                } else {
                    parentElementId = engine.attributeValue(element: element, attribute: self.tableElementIdAttribute)
                }
                self.fireTableOwnerChanged(engine, tableElement: element, parentElementId: parentElementId,
                                           journaled: event.isJournaled)
            }
            if event.isJournaled { return }
            if let attrs = self.historyQualifiersMap[element.qualifierId], attrs.contains(eventAttribute.id) {
                let data = engine.createElement(qualifierId: self.historyQualifier.id)
                engine.setAttributeValue(element: data, attribute: eventAttribute, value: event.newValue)
                engine.setAttributeValue(element: data, attribute: self.historyElement, value: element.id)
                engine.setAttributeValue(element: data, attribute: self.historyAttribute, value: eventAttribute.id)
                engine.setAttributeValue(element: data, attribute: self.historyTime, value: Date())
            }
        }
        listeners.append(l)
        engine.addElementAttributeListener(l, qualifier: nil)
    }

    /// Fires an `AttributeEvent(parent, tableAttribute, nil, nil)` to the "all" listeners and then
    /// to the parent's qualifier listeners (Java's inline loops; errors were printed and ignored).
    private func fireTableOwnerChanged(_ engine: Engine, tableElement: Element, parentElementId: Any?, journaled: Bool) {
        guard let pid = JavaValue.long(parentElementId) else { return }
        guard let table = engine.qualifier(withId: tableElement.qualifierId),
              let attribute = Self.attribute(engine, forTable: table),
              let parent = engine.element(withId: pid) else { return }
        let event2 = AttributeEvent(engine: engine, element: parent, attribute: attribute, oldValue: nil, newValue: nil,
                                    journaled: journaled)
        for listener in engine.elementAttributeListeners(qualifierId: -1) { listener.attributeChanged(event2) }
        for listener in engine.elementAttributeListeners(qualifierId: parent.qualifierId) { listener.attributeChanged(event2) }
    }

    // MARK: Element listeners

    private func installQualifiersElementListener(_ engine: Engine) {
        unowned let engine = engine
        let l = ElementAdapter(
            elementCreated: { [weak self] event in
                guard let self = self else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                if self.isCurrentThread() { return }
                let e = event.engine ?? engine
                self.guarded {
                    let qualifier = e.createQualifier()
                    e.setAttributeValue(element: event.newElement, attribute: self.aQualifierId, value: qualifier.id)
                }
            },
            beforeElementDeleted: { [weak self] event in
                guard let self = self, let old = event.oldElement else { return }
                if event.isJournaled || self.disableAutoupdate { return }
                if self.isCurrentThread() { return }
                let e = event.engine ?? engine
                let qualifierId = old.qualifierId
                if qualifierId != self.qualifiers.id && qualifierId != self.attributes.id { return }
                self.guarded {
                    if qualifierId == self.qualifiers.id {
                        if let qid = JavaValue.long(e.attributeValue(element: old, attribute: self.aQualifierId)) {
                            e.deleteQualifier(id: qid)
                        }
                    } else {
                        // Java threw RuntimeException("Element for attribute can not be deleted").
                        javaWarning("Element for attribute can not be deleted")
                    }
                }
            })
        listeners.append(l)
        engine.addElementListener(l, qualifier: qualifiers)
    }

    private func installGlobalElementListener(_ engine: Engine) {
        unowned let engine = engine
        let l = ElementAdapter(beforeElementDeleted: { [weak self] event in
            guard let self = self else { return }
            if self.disableAutoupdate { return }
            guard let element = event.oldElement else { return }
            if self.tableQualifierIds.contains(element.qualifierId) {
                let parentElementId = engine.attributeValue(element: element, attribute: self.tableElementIdAttribute)
                self.fireTableOwnerChanged(engine, tableElement: element, parentElementId: parentElementId,
                                           journaled: event.isJournaled)
            } else if let qualifier = engine.qualifier(withId: element.qualifierId) {
                for attribute in qualifier.attributes where attribute.attributeType.description == "Core.Table" {
                    for element2 in Self.tableElements(engine, attribute: attribute, element: element) {
                        engine.deleteElement(id: element2.id)
                    }
                }
            }
            if self.historyQualifiersMap[element.qualifierId] != nil {
                let list = engine.findElements(qualifierId: self.historyQualifier.id, attribute: self.historyElement,
                                               value: element.id)
                for element2 in list { engine.deleteElement(id: element2.id) }
            }
        })
        listeners.append(l)
        engine.addElementListener(l, qualifier: nil)
    }

    // MARK: History configuration

    /// Java `loadHistoryQualifiers(boolean updateQualifier)`.
    private func loadHistoryQualifiers(_ updateQualifier: Bool) {
        let ps = engine.properties(path: Self.PROPERTIES)
        // Java reused (and cleared) historyQualifier.getAttributes() when updating.
        var attributesList: [Attribute] = []
        let old = historyQualifiersMap
        var newMap: [Int: [Int]] = [:]
        // Java enumerated a `Properties` (Hashtable) — emulate its key order.
        var table = JavaHashtable<String, String>(hash: JavaString.hashCode)
        for key in ps.keys.sorted() { table.put(key, ps[key]!) }
        for (key, value) in table.entries where key.hasPrefix(Self.HISTORY_QUALIFIER_KEY) {
            var list: [Int] = []
            for token in value.split(whereSeparator: { " \t\n\r\u{000C}".contains($0) }) {
                guard var id = Int(token) else { continue }
                var add = true
                for a in attributesList where a.id == id { add = false }
                var keep = true
                if add {
                    if let attribute = engine.attribute(withId: id) {
                        attributesList.append(attribute)
                    } else {
                        keep = false
                        id = -1
                    }
                }
                if keep { list.append(id) }
            }
            if !list.isEmpty, let qid = Int(key.dropFirst(Self.HISTORY_QUALIFIER_KEY.count)) {
                newMap[qid] = list
            }
        }
        historyQualifiersMap = newMap
        if updateQualifier {
            historyQualifier.attributes = attributesList
            engine.updateQualifier(historyQualifier)
            var oldLists = old
            for key in old.keys {
                if let attrs = newMap[key] {
                    var oldList = oldLists[key] ?? []
                    for ol in attrs {
                        if let i = oldList.firstIndex(of: ol) { oldList.remove(at: i) }
                    }
                    oldLists[key] = oldList
                }
            }
            for (key, attrs) in oldLists {
                for attr in attrs {
                    let elements = engine.findElements(qualifierId: historyQualifier.id, attribute: historyAttribute, value: attr)
                    for element in elements {
                        guard let id = JavaValue.long(engine.attributeValue(element: element, attribute: historyElement)),
                              let element2 = engine.element(withId: id) else { continue }
                        if element2.qualifierId == key {
                            engine.deleteElement(id: element.id)
                        }
                    }
                }
            }
        }
    }

    /// Java `isSystem(AttributeType)`: asks the plugin factory stored as plugin property
    /// `"Core"/"PluginFactory"` (set by `MemoryDatabase`); falls back to the factory of an
    /// `AbstractJournaledEngine`. Unknown -> false.
    open func isSystem(_ attributeType: AttributeType) -> Bool {
        let factory = (engine.pluginProperty(pluginName: "Core", key: "PluginFactory") as? PluginFactory)
            ?? (engine as? AbstractJournaledEngine)?.pluginFactory
        guard let f = factory else { return false }
        guard let plugin = f.attributePlugin(for: attributeType) else {
            javaWarning("WARNING: Attribute plugin for attribute type \(attributeType) not found")
            return false
        }
        return plugin.isSystem
    }

    // MARK: Creation of system data

    private func createTableElementIdAttribute(_ engine: Engine) {
        let a = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
        a.name = Self.TABLE_ELEMENT_ID_ATTRIBUTE
        engine.updateAttribute(a)
        tableElementIdAttribute = a
    }

    private func createIconsQualifier(_ engine: Engine) {
        let q = engine.createSystemQualifier()
        iconsQualifier = q
        let icons = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Icon", isComparable: false))
        icons.name = Self.ICONS_ATTRIBUTE
        engine.updateAttribute(icons)
        iconsAttribute = icons
        let open = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        open.name = Self.ICONS_QUALIFIER_OPEN_FOLDERS
        engine.updateAttribute(open)
        iconsQualifierOpenFolders = open
        let closed = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        closed.name = Self.ICONS_QUALIFIER_CLOSED_FOLDERS
        engine.updateAttribute(closed)
        iconsQualifierClosedFolders = closed
        let leafs = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        leafs.name = Self.ICONS_QUALIFIER_LEAFS
        engine.updateAttribute(leafs)
        iconsQualifierLeafs = leafs
        q.systemAttributes.append(icons)
        q.systemAttributes.append(open)
        q.systemAttributes.append(closed)
        q.systemAttributes.append(leafs)
        q.name = Self.ICONS_QUALIFIER
        engine.updateQualifier(q)
    }

    private func loadAttributes() {
        for attribute in qualifiers.systemAttributes {
            if attribute.name == Self.QUALIFIER_ATTRIBUTES { aList = attribute }
            else if attribute.name == Self.QUALIFIER_ID { aQualifierId = attribute }
            else if attribute.name == Self.ATTRIBUTE_NAME { nameAttribute = attribute }
        }
        for attribute in attributes.systemAttributes {
            if attribute.name == Self.ATTRIBUTE_ID { aAttributeId = attribute }
            else if attribute.name == Self.ATTRIBUTE_TYPE_NAME { attributeTypeName = attribute }
        }
    }

    private func initQualifiers(_ engine: Engine) {
        qualifiers = engine.createSystemQualifier()
        attributes = engine.createSystemQualifier()
        qualifiers.name = Self.QUALIFIERS_QUALIFIER
        attributes.name = Self.ATTRIBUTES_QUALIFIER
        aList = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "ElementList", isComparable: false))
        aList.name = Self.QUALIFIER_ATTRIBUTES
        aQualifierId = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
        aQualifierId.name = Self.QUALIFIER_ID
        engine.updateAttribute(aQualifierId)
        aAttributeId = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
        aAttributeId.name = Self.ATTRIBUTE_ID
        engine.updateAttribute(aAttributeId)
        nameAttribute = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        nameAttribute.name = Self.ATTRIBUTE_NAME
        engine.updateAttribute(nameAttribute)
        attributeTypeName = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
        attributeTypeName.name = Self.ATTRIBUTE_TYPE_NAME
        engine.updateAttribute(attributeTypeName)

        let property = ElementListPropertyPersistent()
        property.qualifier1 = qualifiers.id
        property.qualifier2 = attributes.id
        engine.setAttributeValue(element: nil, attribute: aList, value: property)

        qualifiers.systemAttributes.append(aList)
        qualifiers.systemAttributes.append(aQualifierId)
        qualifiers.systemAttributes.append(nameAttribute)
        qualifiers.attributeForName = nameAttribute.id
        let h = engine.pluginProperty(pluginName: "Core", key: HierarchicalPlugin.HIERARHICAL_ATTRIBUTE) as? Attribute
        if let h = h { qualifiers.systemAttributes.append(h) }
        attributes.systemAttributes.append(aList)
        if let h = h { attributes.systemAttributes.append(h) }
        attributes.systemAttributes.append(aAttributeId)
        attributes.systemAttributes.append(nameAttribute)
        attributes.systemAttributes.append(attributeTypeName)
        attributes.attributeForName = nameAttribute.id
        engine.updateQualifier(qualifiers)
        engine.updateQualifier(attributes)
        engine.updateAttribute(aList)
    }

    // MARK: - Static API

    /// The plugin instance of `engine` (Java private `getStandardPlugin`). Traps if the plugin
    /// isn't installed (Java NPE).
    public static func standardPlugin(_ engine: Engine) -> StandardAttributesPlugin {
        guard let p = engine.pluginProperty(pluginName: "Core", key: STANDARD_ATTRIBUTES_PLUGIN) as? StandardAttributesPlugin else {
            preconditionFailure("StandardAttributesPlugin is not initialized for this engine")
        }
        return p
    }

    /// The plugin instance if installed.
    public static func standardPluginIfPresent(_ engine: Engine) -> StandardAttributesPlugin? {
        engine.pluginProperty(pluginName: "Core", key: STANDARD_ATTRIBUTES_PLUGIN) as? StandardAttributesPlugin
    }

    /// Java `getAttributeForTable(Engine, Qualifier)`: the Core.Table attribute owning a
    /// `TableQualifier_<id>` qualifier.
    public static func attribute(_ engine: Engine, forTable table: Qualifier) -> Attribute? {
        guard let id = Int(table.name.dropFirst(TABLE_QUALIFIER.count)) else { return nil }
        return engine.attribute(withId: id)
    }

    /// Java `getQualifierId(Engine, long elementId)`.
    public static func qualifierId(_ engine: Engine, elementId: Int) -> Int? {
        guard let element = engine.element(withId: elementId) else { return nil }
        return qualifierId(engine, element: element)
    }

    /// Java `getQualifierId(Engine, Element)`: the qualifier an element of the
    /// qualifiers-qualifier stands for.
    public static func qualifierId(_ engine: Engine, element: Element) -> Int? {
        guard let qId = engine.pluginProperty(pluginName: "Core", key: QUALIFIER_ID) as? Attribute else { return nil }
        return JavaValue.long(engine.attributeValue(element: element, attribute: qId))
    }

    /// Java `getQualifier(Engine, Element)`.
    public static func qualifier(_ engine: Engine, element: Element) -> Qualifier? {
        guard let id = qualifierId(engine, element: element) else { return nil }
        return engine.qualifier(withId: id)
    }

    /// Java `getAttributesQualifier(Engine)`.
    public static func attributesQualifier(_ engine: Engine) -> Qualifier { standardPlugin(engine).attributes }

    /// Java `getAttributeId(Engine, Element)`.
    public static func attributeId(_ engine: Engine, element: Element) -> Int? {
        JavaValue.long(engine.attributeValue(element: element, attribute: standardPlugin(engine).aAttributeId))
    }

    /// Java `getElementForAttribute(Engine, Attribute)`.
    public static func element(_ engine: Engine, forAttribute attribute: Attribute) -> Element? {
        let plugin = standardPlugin(engine)
        return engine.findElements(qualifierId: plugin.attributes.id, attribute: plugin.aAttributeId, value: attribute.id).first
    }

    /// Java `getAttributeTypeNameAttribute(Engine)`.
    public static func attributeTypeNameAttribute(_ engine: Engine) -> Attribute { standardPlugin(engine).attributeTypeName }
    /// Java `getAttributeNameAttribute(Engine)`.
    public static func attributeNameAttribute(_ engine: Engine) -> Attribute { standardPlugin(engine).nameAttribute }
    /// Java `getQualifiersQualifier(Engine)`.
    public static func qualifiersQualifier(_ engine: Engine) -> Qualifier { standardPlugin(engine).qualifiers }
    /// Java `getAttributeQualifierId(Engine)`.
    public static func attributeQualifierId(_ engine: Engine) -> Attribute { standardPlugin(engine).aQualifierId }
    /// Java `getAttributeAttributeId(Engine)`.
    public static func attributeAttributeId(_ engine: Engine) -> Attribute { standardPlugin(engine).aAttributeId }
    /// Java `getQualifierAttributesAttribute(Engine)`.
    public static func qualifierAttributesAttribute(_ engine: Engine) -> Attribute { standardPlugin(engine).aList }

    /// Java `getIconsAttribute(Engine)`.
    public static func iconsAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: ICONS_ATTRIBUTE) as? Attribute
    }
    /// Java `getOpenIconsAttribute(Engine)`.
    public static func openIconsAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: ICONS_QUALIFIER_OPEN_FOLDERS) as? Attribute
    }
    /// Java `getClosedIconsAttribute(Engine)`.
    public static func closedIconsAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: ICONS_QUALIFIER_CLOSED_FOLDERS) as? Attribute
    }
    /// Java `getLeafIconsAttribute(Engine)`.
    public static func leafIconsAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: ICONS_QUALIFIER_LEAFS) as? Attribute
    }
    /// Java `getIconsQualifier(Engine)`.
    public static func iconsQualifier(_ engine: Engine) -> Qualifier? {
        engine.pluginProperty(pluginName: "Core", key: ICONS_QUALIFIER) as? Qualifier
    }

    /// Java `setAutocreateFromQualifiers` / `isAutocreateFromQualifiers` (process-wide).
    public static var isAutocreateFromQualifiers: Bool {
        get { staticLock.lock(); defer { staticLock.unlock() }; return _autocreateFromQualifiers }
        set { staticLock.lock(); _autocreateFromQualifiers = newValue; staticLock.unlock() }
    }

    /// Java `setDisableAutoupdate(Engine, boolean)`.
    public static func setDisableAutoupdate(_ engine: Engine, _ disable: Bool) {
        standardPlugin(engine).disableAutoupdate = disable
    }

    /// Java `isDisableAutoupdate(Engine)` (false when the plugin isn't installed; Java NPE).
    public static func isDisableAutoupdate(_ engine: Engine) -> Bool {
        standardPluginIfPresent(engine)?.disableAutoupdate ?? false
    }

    /// Java `getAttribute(Engine, Element)`: the attribute an element of the attributes-qualifier
    /// stands for.
    public static func attribute(_ engine: Engine, element: Element) -> Attribute? {
        guard let id = attributeId(engine, element: element) else { return nil }
        return engine.attribute(withId: id)
    }

    /// Java `getTableQualifeirName(Attribute)` (sic): `"TableQualifier_<id>"`.
    public static func tableQualifierName(_ attribute: Attribute) -> String { TABLE_QUALIFIER + String(attribute.id) }
    /// Java `getTableQualifeirName(long)`.
    public static func tableQualifierName(attributeId: Int) -> String { TABLE_QUALIFIER + String(attributeId) }

    /// Java `getTableElementIdAttribute(Engine)`: Long attribute of table rows -> owner element id.
    public static func tableElementIdAttribute(_ engine: Engine) -> Attribute { standardPlugin(engine).tableElementIdAttribute }

    /// Java `getTableQualifierForAttribute(Engine, Attribute)`.
    public static func tableQualifier(_ engine: Engine, forAttribute attribute: Attribute) -> Qualifier? {
        engine.systemQualifier(named: tableQualifierName(attribute))
    }
    /// Java `getTableQualifierForAttribute(Engine, long)`.
    public static func tableQualifier(_ engine: Engine, forAttributeId attributeId: Int) -> Qualifier? {
        engine.systemQualifier(named: tableQualifierName(attributeId: attributeId))
    }

    /// Java `getTableElements(Engine, Attribute, Element)`: the rows of a table attribute of `element`.
    public static func tableElements(_ engine: Engine, attribute: Attribute, element: Element) -> [Element] {
        guard let qualifier = engine.systemQualifier(named: tableQualifierName(attribute)) else { return [] }
        return engine.findElements(qualifierId: qualifier.id, attribute: tableElementIdAttribute(engine), value: element.id)
    }

    /// Java `createTableElement(Engine, Attribute, Element)`: appends a row to a table attribute.
    @discardableResult
    public static func createTableElement(_ engine: Engine, attribute: Attribute, element: Element) -> Element {
        guard let qualifier = engine.systemQualifier(named: tableQualifierName(attribute)) else {
            preconditionFailure("No table qualifier for attribute \(attribute.id)")
        }
        let res = engine.createElement(qualifierId: qualifier.id)
        engine.setAttributeValue(element: res, attribute: tableElementIdAttribute(engine), value: element.id)
        return res
    }

    /// Java `getAttributeElement(Engine, Attribute)`.
    public static func attributeElement(_ engine: Engine, attribute: Attribute) -> Element? {
        element(engine, forAttribute: attribute)
    }

    /// Java `getHierarchicalAttribute(Engine)`. Traps if HierarchicalPlugin isn't installed.
    public static func hierarchicalAttribute(_ engine: Engine) -> Attribute {
        guard let a = engine.pluginProperty(pluginName: "Core", key: HierarchicalPlugin.HIERARHICAL_ATTRIBUTE) as? Attribute else {
            preconditionFailure("HierarchicalPlugin is not initialized for this engine")
        }
        return a
    }

    /// Java `getElement(Engine, long qualifierId)`: the qualifiers-qualifier element of a qualifier.
    public static func element(_ engine: Engine, qualifierId: Int) -> Element? {
        let plugin = standardPlugin(engine)
        return engine.findElements(qualifierId: plugin.qualifiers.id, attribute: plugin.aQualifierId, value: qualifierId).first
    }

    /// Java `isTableQualifier(Qualifier)`.
    public static func isTableQualifier(_ qualifier: Qualifier) -> Bool {
        qualifier.isSystem && qualifier.name.hasPrefix(TABLE_QUALIFIER)
    }

    /// Java `getElementForTableElement(Engine, Element)`: the owner of a table row.
    public static func element(_ engine: Engine, forTableElement element: Element) -> Element? {
        let plugin = standardPlugin(engine)
        guard let id = JavaValue.long(engine.attributeValue(element: element, attribute: plugin.tableElementIdAttribute)) else {
            return nil
        }
        return engine.element(withId: id)
    }

    /// Java `setDefaultDisableAutoupdate(boolean)`: the next constructed plugin starts with all
    /// automatic updates (triggers) disabled.
    public static func setDefaultDisableAutoupdate(_ b: Bool) {
        staticLock.lock(); _defaultDisableAutoupdate = b; staticLock.unlock()
    }

    /// Java `getElementLists(Engine)`: all non-system Core.ElementList attributes.
    public static func elementLists(_ engine: Engine) -> [Attribute] {
        engine.attributes().filter { $0.attributeType.description == "Core.ElementList" }
    }

    /// Java `updateTableElementsElement(Engine, List<Element>, Element)`: moves table rows to another owner.
    public static func updateTableElementsElement(_ engine: Engine, _ listToMove: [Element], _ element: Element) {
        let attribute = tableElementIdAttribute(engine)
        for e in listToMove {
            engine.setAttributeValue(element: e, attribute: attribute, value: element.id)
        }
    }

    /// Java `getHistoryQualifier(Engine)`.
    public static func historyQualifier(_ engine: Engine) -> Qualifier { standardPlugin(engine).historyQualifier }

    /// Java `getHistoryQualifiers(Engine)`: qualifier id -> attribute ids whose history is kept.
    public static func historyQualifiers(_ engine: Engine) -> [Int: [Int]] { standardPlugin(engine).historyQualifiersMap }

    /// Java `getHistory(Engine, Element, Attribute)`: recorded values, oldest first.
    public static func history(_ engine: Engine, element: Element, attribute: Attribute) -> [Record] {
        let plugin = standardPlugin(engine)
        let elements = engine.findElements(qualifierId: plugin.historyQualifier.id, attribute: plugin.historyElement,
                                           value: element.id)
        var res: [Record] = []
        for element2 in elements {
            let id = JavaValue.long(engine.attributeValue(element: element2, attribute: plugin.historyAttribute))
            if id == attribute.id {
                res.append(Record(date: engine.attributeValue(element: element2, attribute: plugin.historyTime) as? Date,
                                  value: engine.attributeValue(element: element2, attribute: attribute),
                                  element: element2))
            }
        }
        res.javaStableSort { $0 < $1 }
        return res
    }

    /// Java `hasHistory(Engine, Element, Attribute)`.
    public static func hasHistory(_ engine: Engine, element: Element, attribute: Attribute) -> Bool {
        let plugin = standardPlugin(engine)
        let elements = engine.findElements(qualifierId: plugin.historyQualifier.id, attribute: plugin.historyElement,
                                           value: element.id)
        for element2 in elements
            where JavaValue.long(engine.attributeValue(element: element2, attribute: plugin.historyAttribute)) == attribute.id {
            return true
        }
        return false
    }

    /// Java `saveTableAttributeOrder(Engine, Element, Attribute, List<Element>)`: stores the row
    /// order as `"id id id "` (UTF-8) in `tablePath(...)`.
    public static func saveTableAttributeOrder(_ engine: Engine, tableElement: Element, tableAttribute: Attribute,
                                               elements: [Element]) {
        let path = tablePath(elementId: tableElement.id, attributeId: tableAttribute.id)
        let os = engine.outputStream(path: path)
        var sb = ""
        for e in elements {
            sb += String(e.id)
            sb += " "
        }
        os.write(Data(sb.utf8))
        os.close()
    }

    /// Java `getOrderedTableElements(Engine, Attribute, Element)`: rows in saved order, unknown
    /// rows appended.
    public static func orderedTableElements(_ engine: Engine, attribute: Attribute, element: Element) -> [Element] {
        var elements = tableElements(engine, attribute: attribute, element: element)
        let path = tablePath(elementId: element.id, attributeId: attribute.id)
        guard let bs = engine.stream(path: path) else { return elements }
        var res: [Element] = []
        res.reserveCapacity(elements.count)
        let text = String(decoding: bs, as: UTF8.self)
        for s in text.split(whereSeparator: { " \t\n\r\u{000C}".contains($0) }) {
            guard let id = Int(s) else { continue }
            if let i = elements.firstIndex(where: { $0.id == id }) {
                res.append(elements.remove(at: i))
            }
        }
        res.append(contentsOf: elements)
        return res
    }

    /// Java `getTablePath(long, long)`.
    public static func tablePath(elementId: Int, attributeId: Int) -> String {
        "/elements/\(elementId)/\(attributeId)/Core/table-order.txt"
    }

    /// Java `getParentElement(Engine, long)`: parent in the hierarchy (nil for top level).
    public static func parentElement(_ engine: Engine, elementId: Int) -> Element? {
        let h = hierarchicalAttribute(engine)
        guard let element = engine.element(withId: elementId) else { return nil }
        if let hp = engine.attributeValue(element: element, attribute: h) as? HierarchicalPersistent {
            return engine.element(withId: hp.parentElementId)
        }
        return nil
    }

    /// Java `createElement(Engine, long qualifierId, long parentElementId)`: creates an element as
    /// the first child of `parentElementId` (previous = -1).
    @discardableResult
    public static func createElement(_ engine: Engine, qualifierId: Int, parentElementId: Int) -> Element {
        let element = engine.createElement(qualifierId: qualifierId)
        let h = hierarchicalAttribute(engine)
        let hp = HierarchicalPersistent()
        hp.previousElementId = -1
        hp.parentElementId = parentElementId
        engine.setAttributeValue(element: element, attribute: h, value: hp)
        return element
    }

    /// Java `isNameType(AttributeType)`: Text or DFDSName types can be a qualifier's name attribute.
    public static func isNameType(_ attributeType: AttributeType) -> Bool {
        attributeType.typeName == "Text" || attributeType.typeName == "DFDSName"
    }
}
