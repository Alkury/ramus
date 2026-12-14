// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.journal.{AbstractJournaledEngine,
// JournaledEngine}.

import Foundation

/// Java `AbstractJournaledEngine`: the typed-value layer on top of an `IEngine`
/// (persistents <-> objects via `AttributeConverter`s, change detection, attribute events).
/// Fully implemented; storage methods stay abstract (inherited from `AbstractEngine`).
open class AbstractJournaledEngine: AbstractEngine {
    public let pluginFactory: PluginFactory
    private var missAttributes = Set<Int>()

    public init(pluginFactory: PluginFactory) {
        self.pluginFactory = pluginFactory
        super.init()
    }

    /// Java `getPersistentMetadata(Class)` — in Swift the schema carries the metadata.
    open func persistentSchema(for type: Persistent.Type) -> PersistentSchema { type.schema }

    /// Java `getWrapper(Class)`.
    open func wrapper(for type: Persistent.Type) -> PersistentWrapper { PersistentWrapper(type) }

    /// Java `setAttribute(long elementId, long attributeId, Transaction)`: stores a computed
    /// transaction (JournaledEngine overrides it to also journal the change).
    @discardableResult
    open func setAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }

    open override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        let binary = binaryElements(qualifierId: qualifier.id, attributeIds: attributes.map { $0.id })
        let converters = attributes.map { pluginFactory.attributePlugin(for: $0.attributeType)?.attributeConverter }
        var result: [Element: [Any?]] = [:]
        for (element, data) in binary {
            var values: [Any?] = []
            values.reserveCapacity(converters.count)
            for i in 0..<converters.count {
                values.append(converters[i]?.toObject(i < data.count ? data[i] : [], elementId: element.id,
                                                      attributeId: attributes[i].id, engine: self))
            }
            result[element] = values
        }
        return result
    }

    open override func attributeValue(element: Element?, attribute: Attribute) -> Any? {
        let elementId = element?.id ?? -1
        guard let plugin = pluginFactory.attributePlugin(for: attribute.attributeType) else { return nil }
        return plugin.attributeConverter
            .toObject(binaryAttribute(elementId: elementId, attributeId: attribute.id),
                      elementId: elementId, attributeId: attribute.id, engine: self)
    }

    open override func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        if element != nil {
            // Java `missAttributes`: ignore re-entrant sets of the same attribute.
            if missAttributes.contains(attribute.id) { return }
            missAttributes.insert(attribute.id)
        }
        defer { if element != nil { missAttributes.remove(attribute.id) } }

        // Java caught every exception here; an unknown attribute type is ignored.
        guard let converter = pluginFactory.attributePlugin(for: attribute.attributeType)?.attributeConverter else { return }
        let old = attributeValue(element: element, attribute: attribute)
        setPersistentAttribute(element: element, attribute: attribute, newObject: value, converter: converter)
        let typeName = attribute.attributeType.description
        if let element = element, typeName == "Core.Text" || typeName == "IDEF0.DFDSName" {
            if let q = qualifier(withId: element.qualifierId), q.attributeForName == attribute.id {
                element.name = value.map { "\($0)" } ?? ""
            }
        }
        attributeChanged(AttributeEvent(engine: self, element: element, attribute: attribute, oldValue: old, newValue: value))
    }

    open override func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any? {
        guard let value = value else { return nil }
        if let plugin = pluginFactory.attributePlugin(for: attribute.attributeType) {
            return plugin.toUserValue(engine: self, attribute: attribute, element: element, value: value)
        }
        return value
    }

    open override func functionalInterface(ofType type: Any.Type) -> Any? {
        for p in pluginFactory.plugins where p.functionalInterface == type {
            return p.createFunctionalInterfaceObject(engine: self, iEngine: delegate ?? self)
        }
        return nil
    }

    // MARK: change detection (Java private helpers)

    private func setPersistentAttribute(element: Element?, attribute: Attribute, newObject: Any?,
                                        converter: AttributeConverter) {
        let elementId = element?.id ?? -1
        let attributeId = attribute.id
        let lists = converter.toPersistents(newObject, elementId: elementId, attributeId: attributeId, engine: self)
        for list in lists {
            for p in list {
                for f in p.schema.allFields where f.isAutoset {
                    if f.type == .attribute { f.set(p, .int(attributeId)) }
                    else if f.type == .element { f.set(p, .int(elementId)) }
                }
            }
        }
        let branch = activeBranch
        let old = binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branch)
        let transaction = Transaction()
        for (oldP, newP) in AbstractJournaledEngine.findChanges(old: old, new: lists) {
            if let o = oldP, let n = newP {
                transaction.update.append(n)
                transaction.oldUpdate.append(o)
            } else if let o = oldP {
                transaction.delete.append(o)
            } else if let n = newP {
                n.valueBranchId = branch
                transaction.save.append(n)
            }
        }
        setAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }

    /// Java `findChanges`: pairs old/new persistents by primary key; unchanged pairs are dropped.
    public static func findChanges(old: [[Persistent]], new: [[Persistent]]) -> [(Persistent?, Persistent?)] {
        var result: [(Persistent?, Persistent?)] = []
        for i in 0..<max(old.count, new.count) {
            let oldList = i < old.count ? old[i] : []
            var newList = i < new.count ? new[i] : []
            for p in oldList {
                if let j = newList.firstIndex(where: { p.hasSamePrimaryKey(as: $0) }) {
                    let n = newList.remove(at: j)
                    if !p.hasSameFieldValues(as: n) { result.append((p, n)) }
                } else {
                    result.append((p, nil))
                }
            }
            for p in newList { result.append((nil, p)) }
        }
        return result
    }
}

/// Java `JournaledEngine`: the standard `Engine` over an `IEngine` storage. Every change is
/// journaled (undo/redo, session recovery) and fires the matching events.
open class JournaledEngine: AbstractJournaledEngine {
    /// Java `deligate` (sic).
    public let deligate: IEngine
    public let journalFactory: JournalFactory
    public let accessRules: AccessRules
    public let persistentRows: [PersistentRow]
    private var currentJournal: Journal!
    private var byClass: [ObjectIdentifier: PersistentRow] = [:]
    private var byClassId: [Int: (Persistent.Type, PersistentRow)] = [:]
    /// Java `qualifirsForElements` (sic): element id -> qualifier id cache.
    private var qualifiersForElements: [Int: Int] = [:]

    /// Java `JournaledEngine(PluginFactory, IEngine, List<PersistentRow>, JournalFactory, AccessRules)`.
    /// Calls `initializePlugins` (Java `initPlugins`) with the journal disabled, like Java.
    public init(pluginFactory: PluginFactory, delegate: IEngine, rows: [PersistentRow],
                journalFactory: JournalFactory, accessRules: AccessRules) {
        self.deligate = delegate
        self.journalFactory = journalFactory
        self.accessRules = accessRules
        self.persistentRows = rows
        super.init(pluginFactory: pluginFactory)
        for row in rows {
            guard let type = row.persistentType ?? pluginFactory.persistentRegistry.type(forJavaClass: row.className) else { continue }
            byClass[ObjectIdentifier(type)] = row
            byClassId[row.id] = (type, row)
        }
        currentJournal = journalFactory.journal(engine: self, branchId: activeBranch)
        let enabled = currentJournal.isEnabled
        currentJournal.isEnabled = false
        initializePlugins(pluginFactory, accessRules: accessRules)
        currentJournal.isEnabled = enabled
    }

    /// Java `initPlugins` — override with an empty body when another engine (e.g. CachedEngine)
    /// initializes the plugins instead.
    open func initializePlugins(_ factory: PluginFactory, accessRules: AccessRules) {
        for p in factory.plugins { p.initialize(engine: self, accessRules: accessRules) }
    }

    /// Java `getJournal()`.
    open var journal: Journal { currentJournal }

    open override var delegate: IEngine? { deligate }
    open override var id: Int { deligate.id }

    /// Java `getPersistentMetadata(Class)`.
    public func persistentRow(for type: Persistent.Type) -> PersistentRow? { byClass[ObjectIdentifier(type)] }
    /// Java `getPersistentClassById(int)`.
    public func persistentType(forClassId id: Int) -> (Persistent.Type, PersistentRow)? { byClassId[id] }
    /// Java `getPersistentClassId(Class)`.
    public func persistentClassId(_ type: Persistent.Type) -> Int? { byClass[ObjectIdentifier(type)]?.id }

    private func store(_ c: Command) { currentJournal.store(c) }

    @discardableResult
    open override func setAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        let updated = deligate.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
        transaction.removeBranchInfo = updated
        store(TransactionStorageCommand(engine: self, elementId: elementId, attributeId: attributeId, transaction: transaction))
        return updated
    }

    // MARK: qualifiers

    private func registerCreation(_ q: Qualifier) -> Qualifier {
        store(CreateQualifierCommand(engine: self, qualifier: q))
        fireQualifierCreated(QualifierEvent(engine: self, oldQualifier: nil, newQualifier: q))
        return q
    }

    open override func createQualifier() -> Qualifier { registerCreation(deligate.createQualifier()) }
    open override func createQualifier(id: Int) -> Qualifier { registerCreation(deligate.createQualifier(id: id)) }
    open override func createSystemQualifier() -> Qualifier { registerCreation(deligate.createSystemQualifier()) }
    open override func createSystemQualifier(id: Int) -> Qualifier { registerCreation(deligate.createSystemQualifier(id: id)) }
    open override func qualifier(withId id: Int) -> Qualifier? { deligate.qualifier(withId: id) }
    open override func qualifiers() -> [Qualifier] { deligate.qualifiers() }
    open override func systemQualifiers() -> [Qualifier] { deligate.systemQualifiers() }
    open override func systemQualifier(named name: String) -> Qualifier? { deligate.systemQualifier(named: name) }
    open override func qualifier(named name: String) -> Qualifier? { deligate.qualifier(named: name) }

    open override func updateQualifier(_ qualifier: Qualifier) {
        guard accessRules.canUpdateQualifier(qualifier.id) else { return }
        let old = deligate.qualifier(withId: qualifier.id)
        let event = QualifierEvent(engine: self, oldQualifier: old, newQualifier: qualifier)
        fireBeforeQualifierUpdated(event)
        let command = UpdateQualifierCommand(engine: self, oldQualifier: old ?? Qualifier(id: qualifier.id), newQualifier: qualifier)
        deligate.updateQualifier(qualifier)
        store(command)
        updateElementNames(old: old, new: qualifier)
        fireQualifierUpdated(QualifierEvent(engine: self, oldQualifier: old, newQualifier: qualifier))
    }

    open override func deleteQualifier(id: Int) {
        guard accessRules.canDeleteQualifier(id) else { return }
        let q = deligate.qualifier(withId: id)
        deligate.deleteQualifier(id: id)
        if let q = q { store(DeleteQualifierCommand(engine: self, qualifier: q)) }
        fireQualifierDeleted(QualifierEvent(engine: self, oldQualifier: q, newQualifier: nil))
    }

    /// Java `updateElementNames(Qualifier, Qualifier)`.
    open func updateElementNames(old: Qualifier?, new qualifier: Qualifier?) {
        guard let qualifier = qualifier else { return }
        guard old == nil || old!.attributeForName != qualifier.attributeForName else { return }
        if let attr = attribute(withId: qualifier.attributeForName) {
            for (element, values) in elements(qualifier: qualifier, attributes: [attr]) {
                element.name = values.first.flatMap { $0 }.map { "\($0)" } ?? ""
            }
        } else {
            for e in elements(qualifierId: qualifier.id) { e.name = "" }
        }
    }

    // MARK: attributes

    private func registerCreation(_ a: Attribute) -> Attribute {
        store(CreateAttributeCommand(engine: self, attribute: a))
        fireAttributeCreated(AttributeEvent(engine: self, element: nil, attribute: a, oldValue: nil, newValue: a))
        return a
    }

    open override func createAttribute(_ type: AttributeType) -> Attribute { registerCreation(deligate.createAttribute(type)) }
    open override func createAttribute(id: Int, type: AttributeType) -> Attribute {
        registerCreation(deligate.createAttribute(id: id, type: type))
    }
    /// Not journaled (as in Java).
    open override func createSystemAttribute(_ type: AttributeType) -> Attribute { deligate.createSystemAttribute(type) }
    open override func attribute(withId id: Int) -> Attribute? { deligate.attribute(withId: id) }
    open override func attributes() -> [Attribute] { deligate.attributes() }
    open override func systemAttributes() -> [Attribute] { deligate.systemAttributes() }
    open override func attribute(named name: String) -> Attribute? { deligate.attribute(named: name) }
    open override func systemAttribute(named name: String) -> Attribute? { deligate.systemAttribute(named: name) }

    open override func updateAttribute(_ attribute: Attribute) {
        guard accessRules.canUpdateAttribute(attribute.id) else { return }
        let old = deligate.attribute(withId: attribute.id)
        deligate.updateAttribute(attribute)
        store(UpdateAttributeCommand(engine: self, oldAttribute: old ?? attribute, newAttribute: attribute))
        fireAttributeUpdated(AttributeEvent(engine: self, element: nil, attribute: attribute, oldValue: old, newValue: attribute))
    }

    open override func deleteAttribute(id: Int) {
        guard accessRules.canDeleteAttribute(id), let attribute = deligate.attribute(withId: id) else { return }
        let command = DeleteAttributeCommand(engine: self, attribute: attribute)
        let event = AttributeEvent(engine: self, element: nil, attribute: attribute, oldValue: attribute, newValue: nil)
        fireBeforeAttributeDeleted(event)
        deligate.deleteAttribute(id: id)
        store(command)
        fireAttributeDeleted(event)
    }

    open override func attributeTypes() -> [AttributeType] { deligate.attributeTypes() }
    open override func systemAttributeTypes() -> [AttributeType] { deligate.systemAttributeTypes() }

    // MARK: elements

    private func registerCreation(_ qualifierId: Int, _ e: Element) -> Element {
        store(CreateElementCommand(engine: self, qualifierId: qualifierId, elementId: e.id))
        elementCreated(ElementEvent(engine: self, oldElement: nil, newElement: e, qualifierId: qualifierId))
        return e
    }

    open override func createElement(qualifierId: Int) -> Element {
        registerCreation(qualifierId, deligate.createElement(qualifierId: qualifierId))
    }
    open override func createElement(qualifierId: Int, elementId: Int) -> Element {
        registerCreation(qualifierId, deligate.createElement(qualifierId: qualifierId, elementId: elementId))
    }
    open override func element(withId id: Int) -> Element? { deligate.element(withId: id) }
    open override func element(named name: String, qualifierId: Int) -> Element? {
        deligate.element(named: name, qualifierId: qualifierId)
    }

    open override func elements(qualifierId: Int) -> [Element] {
        let list = deligate.elements(qualifierId: qualifierId)
        for e in list { qualifiersForElements[e.id] = qualifierId }
        return list
    }

    /// Also fills the element -> qualifier cache (Java override).
    open override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        let res = super.elements(qualifier: qualifier, attributes: attributes)
        for e in res.keys { qualifiersForElements[e.id] = qualifier.id }
        return res
    }

    open override func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        deligate.elements(qualifierId: qualifierId, attribute: attribute, findObjects: findObjects)
    }
    open override func elementCount(qualifierId: Int) -> Int { deligate.elementCount(qualifierId: qualifierId) }

    /// Cached (Java `qualifirsForElements`).
    open override func qualifierId(forElement elementId: Int) -> Int {
        if let q = qualifiersForElements[elementId] { return q }
        let q = deligate.qualifierId(forElement: elementId)
        qualifiersForElements[elementId] = q
        return q
    }

    /// Java `removeElementQualifierFromBuffer(long)`.
    public func removeElementQualifierFromBuffer(_ elementId: Int) { qualifiersForElements[elementId] = nil }

    open override func deleteElement(id: Int) {
        guard accessRules.canDeleteElements([id]) else { return }
        qualifiersForElements[id] = nil
        let element = deligate.element(withId: id)
        let qualifierId = deligate.qualifierId(forElement: id)
        let data = deligate.attributeWhatWillBeDeleted(elementId: id)
        let event = ElementEvent(engine: self, oldElement: element, newElement: nil, qualifierId: qualifierId)
        beforeElementDeleted(event)
        deligate.deleteElement(id: id)
        store(DeleteElementCommand(engine: self, qualifierId: qualifierId, elementId: id, attributeData: data))
        elementDeleted(event)
    }

    open override func setElementQualifier(elementId: Int, qualifierId: Int) {
        qualifiersForElements[elementId] = nil
        guard let element = deligate.element(withId: elementId),
              let current = deligate.qualifier(withId: element.qualifierId),
              let newQualifier = deligate.qualifier(withId: qualifierId) else { return }
        let attrs = current.attributes.filter { !newQualifier.attributes.contains($0) }
            + current.systemAttributes.filter { !newQualifier.systemAttributes.contains($0) }
        let data = deligate.attributesWhatWillBeDeleted(elementId: elementId, attributes: attrs)
        var event = ElementEvent(engine: self, oldElement: element,
                                 newElement: Element(id: element.id, qualifierId: qualifierId, name: element.name),
                                 qualifierId: element.qualifierId)
        beforeElementDeleted(event)
        deligate.setElementQualifier(elementId: elementId, qualifierId: qualifierId)
        store(SetElementQualifierCommand(engine: self, oldQualifierId: element.qualifierId, newQualifierId: qualifierId,
                                         elementId: elementId, data: data))
        elementDeleted(event)
        event = ElementEvent(engine: self, oldElement: element,
                             newElement: Element(id: element.id, qualifierId: qualifierId, name: element.name), qualifierId: qualifierId)
        qualifiersForElements[element.id] = nil
        elementCreated(event)
    }

    // MARK: raw data

    open override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        deligate.binaryElements(qualifierId: qualifierId, attributeIds: attributeIds)
    }
    open override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        deligate.binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    open override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        deligate.binaryBranchAttribute(elementId: elementId, attributeId: attributeId, branchId: branchId)
    }
    /// Journaled (Java threw "not supported" here).
    @discardableResult
    open override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        setAttribute(elementId: elementId, attributeId: attributeId, transaction: transaction)
    }
    open override func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] {
        deligate.attributeWhatWillBeDeleted(elementId: elementId)
    }
    open override func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        deligate.attributesWhatWillBeDeleted(elementId: elementId, attributes: attributes)
    }
    open override func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        deligate.attributePropertyWhatWillBeDeleted(attributeId: attributeId)
    }
    open override func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        deligate.attributeWhatWillBeDeleted(qualifierId: qualifierId, attributeId: attributeId)
    }

    // MARK: streams

    open override func streamNames() -> [String] { deligate.streamNames() }

    @discardableResult
    open override func deleteStream(path: String) -> Bool {
        let res = deligate.deleteStream(path: path)
        fireStreamDeleted(StreamEvent(engine: self, path: path, data: nil, journaled: false))
        return res
    }

    open override func stream(path: String) -> Data? { deligate.stream(path: path) }

    open override func setStream(path: String, data: Data?) {
        if deligate.stream(path: path) != data { deligate.setStream(path: path, data: data) }
        fireStreamUpdated(StreamEvent(engine: self, path: path, data: data, journaled: false))
    }

    open override func setUndoableStream(path: String, data: Data?) {
        let old = stream(path: path)
        setStream(path: path, data: data)
        store(SetStreamCommand(engine: self, path: path, oldData: old, newData: data))
    }

    // MARK: sequences, formulas

    open override func nextValue(sequence: String) -> Int {
        let v = deligate.nextValue(sequence: sequence)
        store(NextCommand(engine: self, value: v, sequence: sequence))
        return v
    }

    open override func setCalculateInfo(_ info: CalculateInfo) {
        let old = deligate.calculateInfo(elementId: info.elementId, attributeId: info.attributeId)
        deligate.setCalculateInfo(info)
        store(FormulaCommand(engine: self, oldInfo: old, newInfo: info))
        formulaChanged(FormulaEvent(engine: self, journaled: false, oldFormula: old, newFormula: info))
    }
    open override func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        deligate.calculateInfo(elementId: elementId, attributeId: attributeId)
    }
    open override func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        deligate.dependences(elementId: elementId, attributeId: attributeId, autoRecalculate: autoRecalculate)
    }
    open override func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        deligate.findCalculateInfos(like: pattern, autoRecalculate: autoRecalculate)
    }

    // MARK: branches

    @discardableResult
    open override func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        let parent = parent == -1 ? activeBranch : parent
        let branchId = deligate.createBranch(parent: parent, reason: reason, type: type, module: module)
        let parentJournal = journalFactory.journal(engine: self, branchId: parent)
        let wrap = !parentJournal.isUserTransactionStarted()
        if wrap { parentJournal.startUserTransaction() }
        parentJournal.store(NewBranchCommand(engine: self, parentBranchId: parent, branchId: branchId, reason: reason,
                                             type: type, module: module))
        if wrap { parentJournal.commitUserTransaction() }
        currentJournal = journalFactory.journal(engine: self, branchId: branchId)
        let event = BranchEvent(engine: self, journaled: false, branchId: branchId, parentBranchId: parent)
        fireBranchCreated(event)
        fireBranchActivated(event)
        return branchId
    }

    open override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        let parent = parent == -1 ? activeBranch : parent
        deligate.createBranch(parent: parent, branchId: branchId, reason: reason, type: type, module: module)
        journalFactory.journal(engine: self, branchId: parent)
            .store(NewBranchCommand(engine: self, parentBranchId: parent, branchId: branchId, reason: reason, type: type, module: module))
        currentJournal = journalFactory.journal(engine: self, branchId: branchId)
        let event = BranchEvent(engine: self, journaled: false, branchId: branchId, parentBranchId: parent)
        fireBranchCreated(event)
        fireBranchActivated(event)
    }

    open override var activeBranch: Int { deligate.activeBranch }

    open override func setActiveBranch(_ branchId: Int) {
        deligate.setActiveBranch(branchId)
        let b = deligate.activeBranch
        currentJournal = journalFactory.journal(engine: self, branchId: b)
        fireBranchActivated(BranchEvent(engine: self, journaled: false, branchId: b, parentBranchId: -1))
    }

    open override func deleteBranch(_ branchId: Int) {
        let event = BranchEvent(engine: self, journaled: false, branchId: branchId, parentBranchId: -1)
        let active = activeBranch
        deligate.deleteBranch(branchId)
        fireBranchDeleted(event)
        if active == branchId {
            fireBranchActivated(BranchEvent(engine: self, journaled: false, branchId: activeBranch, parentBranchId: -1))
        }
    }

    open override func rootBranch() -> Branch { deligate.rootBranch() }
    open override func updateBranch(_ branch: Branch) { deligate.updateBranch(branch) }

    // MARK: Engine

    /// Java `findElements`: uses the converter's find objects when available, otherwise
    /// compares values and sorts by element id.
    open override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        if let finds = pluginFactory.attributePlugin(for: attribute.attributeType)?.attributeConverter.findObjects(for: value) {
            return deligate.elements(qualifierId: qualifierId, attribute: attribute, findObjects: finds)
        }
        guard let q = qualifier(withId: qualifierId) else { return [] }
        return elements(qualifier: q, attributes: [attribute])
            .filter { JournaledEngine.objectEquals(value, $0.value.first.flatMap { $0 }) }
            .map { $0.key }
            .sorted { $0.id < $1.id }
    }

    /// Java `objectEquals`: `null == null`, otherwise `equals`.
    public static func objectEquals(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (nil, _), (_, nil): return false
        case let (x?, y?):
            if let hx = x as? AnyHashable, let hy = y as? AnyHashable { return hx == hy }
            if let ox = x as AnyObject?, let oy = y as AnyObject?, ox === oy { return true }
            return "\(x)" == "\(y)"
        }
    }

    /// Java `replaceElements`: plugins re-point references, then the old elements are deleted.
    open override func replaceElements(_ oldElements: [Element], with newElement: Element) {
        for p in pluginFactory.plugins { p.replaceElements(engine: self, oldElements: oldElements, newElement: newElement) }
        for e in oldElements { deleteElement(id: e.id) }
    }
}
