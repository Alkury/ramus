// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.journal.command.* and
// com.ramussoft.common.journal.StopUndoPointCommand.
//
// Undo/redo always re-reads commands from the journal bytes (as Java did), so the binary
// layout of every command matches Java exactly, including the "write `delete`, read back as
// `save`" trick used to restore deleted data.

import Foundation

/// Java `journal.command.Command`: one undoable journal record.
open class Command {
    /// Java `LENGTH_BYTE/LENGTH_SHORT/LENGTH_INTEGER` footer kinds.
    public static let lengthByte = 0
    public static let lengthShort = 1
    public static let lengthInteger = 2

    /// Command length in bytes without footer (Java transient `length`), -1 if unknown.
    public var length: Int = -1
    /// Java `getFullLength()`.
    public var fullLength: Int = 0
    /// Owning engine (Java transient `engine`).
    public weak var engine: JournaledEngine?

    public required init(engine: JournaledEngine?) {
        self.engine = engine
    }

    /// Java `getLenghtType()`.
    public var lengthType: Int { Command.lengthType(for: length) }

    public static func lengthType(for length: Int) -> Int {
        if length < 256 { return lengthByte }
        if length < Int(Int16.max) { return lengthShort }
        return lengthInteger
    }

    /// Java `getEngineId()`.
    open var engineId: Int { engine?.id ?? 0 }

    open func writeBody(_ output: BinaryDataOutput) throws {
        preconditionFailure("\(type(of: self)).writeBody is abstract")
    }
    open func readBody(_ input: BinaryDataInput) throws {
        preconditionFailure("\(type(of: self)).readBody is abstract")
    }
    open func redo(_ engine: IEngine) {
        preconditionFailure("\(type(of: self)).redo is abstract")
    }
    open func undo(_ engine: IEngine) {
        preconditionFailure("\(type(of: self)).undo is abstract")
    }

    /// Java `writeCommand(BinaryAccessFile, int)`: body + length footer + footer type byte.
    public func writeCommand(_ file: BinaryAccessFile, commandLength: Int) throws {
        let pos = file.filePointer - commandLength
        try writeBody(file)
        length = file.filePointer - pos
        fullLength = length
        switch lengthType {
        case Command.lengthByte: try file.writeByte(length); fullLength += 1
        case Command.lengthShort: try file.writeShort(length); fullLength += 2
        default: try file.writeInt(length); fullLength += 4
        }
        try file.writeByte(lengthType)
        fullLength += 1
    }

    /// Java `readCommand(BinaryAccessFile, int)`.
    public func readCommand(_ file: BinaryAccessFile, commandLength: Int) throws {
        let pos = file.filePointer - commandLength
        try readBody(file)
        length = file.filePointer - pos
        fullLength = length
        switch lengthType {
        case Command.lengthByte: _ = try file.read(); fullLength += 1
        case Command.lengthShort: _ = try file.readShort(); fullLength += 2
        default: _ = try file.readInt(); fullLength += 4
        }
        _ = try file.read()
        fullLength += 1
    }

    /// Java `moveCommandStart(BinaryAccessFile)`: from a command's end to its start.
    public static func moveCommandStart(_ file: BinaryAccessFile) throws {
        file.move(-1)
        let type = try file.read()
        var move = -1
        let length: Int
        switch type {
        case lengthByte:
            move -= 1; file.move(move); length = try file.read()
        case lengthShort:
            move -= 2; file.move(move); length = try file.readShort()
        default:
            move -= 4; file.move(move); length = try file.readInt()
        }
        move += 1
        move -= length
        file.move(move)
    }

    /// Journal type byte of each command class (Java `Journal.commandsTypes`, 1-based,
    /// in registration order). Persisted in journal files — never reorder.
    public static let commandTypes: [Command.Type] = [
        CreateQualifierCommand.self,      // 1
        CreateAttributeCommand.self,      // 2
        CreateElementCommand.self,        // 3
        UpdateQualifierCommand.self,      // 4
        UpdateAttributeCommand.self,      // 5
        DeleteQualifierCommand.self,      // 6
        DeleteAttributeCommand.self,      // 7
        DeleteElementCommand.self,        // 8
        TransactionStorageCommand.self,   // 9
        StartUserTransactionCommand.self, // 10
        EndUserTransactionCommand.self,   // 11
        StopUndoPointCommand.self,        // 12
        NextCommand.self,                 // 13
        FormulaCommand.self,              // 14
        SetElementQualifierCommand.self,  // 15
        SetStreamCommand.self,            // 16
        NewBranchCommand.self,            // 17
    ]

    public static func typeCode(of command: Command) -> Int? {
        commandTypes.firstIndex { $0 == type(of: command) }.map { $0 + 1 }
    }

    public static func commandType(forCode code: Int) -> Command.Type? {
        code >= 1 && code <= commandTypes.count ? commandTypes[code - 1] : nil
    }

    // MARK: persistent (de)serialization — Java TransactionStorageCommand.store/loadPersistent

    /// Java `TransactionStorageCommand.storePersistent(JournaledEngine, BinaryDataOutput, Persistent)`.
    public static func storePersistent(_ engine: JournaledEngine, _ output: BinaryDataOutput, _ p: Persistent) throws {
        guard let row = engine.persistentRow(for: type(of: p)) else {
            throw BinaryAccessFile.InvalidData(message: "No metadata for \(type(of: p))")
        }
        try output.writeByte(row.id)
        let fields = row.fields.filter { !$0.isAutoset }
        try output.writeByte(fields.count)
        for f in fields {
            try output.writeByte(f.fieldId)
            let v = p.value(forField: f.name)
            if v.isNull { try output.writeByte(0); continue }
            try output.writeByte(1)
            switch f.type {
            case .attribute, .element, .qualifier, .id, .long: try output.writeLong(v.intValue ?? 0)
            case .text: try output.writeSwimedString(v.stringValue)
            case .date: try output.writeLong(Int(((v.dateValue ?? Date()).timeIntervalSince1970 * 1000).rounded(.down)))
            case .double: try output.writeDouble(v.doubleValue ?? 0)
            case .binary: try output.writeBinary(v.dataValue)
            case .integer: try output.writeInt(v.intValue ?? 0)
            case .valueBranchId: throw BinaryAccessFile.InvalidData(message: "Unknown field type: \(f.type)")
            }
        }
        try output.writeLong(p.valueBranchId)
    }

    /// Java `TransactionStorageCommand.loadPersistent(JournaledEngine, BinaryDataInput)`.
    public static func loadPersistent(_ engine: JournaledEngine, _ input: BinaryDataInput) throws -> Persistent {
        let classId = try input.read()
        guard let (type, row) = engine.persistentType(forClassId: classId) else {
            throw BinaryAccessFile.InvalidData(message: "Persistent class for id: \(classId) not found")
        }
        let p = type.init()
        let size = try input.read()
        for _ in 0..<max(0, size) {
            let fieldId = try input.read()
            guard let f = row.field(byId: fieldId) else {
                throw BinaryAccessFile.InvalidData(message: "Field with id: \(fieldId) not found.")
            }
            if try input.read() == 1 {
                let v: PersistentValue
                switch f.type {
                case .attribute, .element, .qualifier, .id, .long: v = .int(try input.readLong())
                case .text: v = (try input.readSwimedString()).map { .text($0) } ?? .null
                case .date: v = .date(Date(timeIntervalSince1970: Double(try input.readLong()) / 1000))
                case .double: v = .double(try input.readDouble())
                case .binary: v = (try input.readBinary()).map { .binary($0) } ?? .null
                case .integer: v = .int(try input.readInt())
                case .valueBranchId: throw BinaryAccessFile.InvalidData(message: "Unknown field type: \(f.type)")
                }
                p.setValue(v, forField: f.name)
            }
        }
        p.valueBranchId = try input.readLong()
        return p
    }

    static func requireEngine(_ e: JournaledEngine?) throws -> JournaledEngine {
        guard let e = e else { throw BinaryAccessFile.InvalidData(message: "Command without engine") }
        return e
    }
}

/// Marker commands with empty bodies.
open class EmptyBodyCommand: Command {
    open override func writeBody(_ output: BinaryDataOutput) throws {}
    open override func readBody(_ input: BinaryDataInput) throws {}
    open override func redo(_ engine: IEngine) {}
    open override func undo(_ engine: IEngine) {}
}

/// Java `StartUserTransactionCommand` (engine id is always 0).
public final class StartUserTransactionCommand: EmptyBodyCommand {
    public override var engineId: Int { 0 }
}

/// Java `EndUserTransactionCommand` (engine id is always 0).
public final class EndUserTransactionCommand: EmptyBodyCommand {
    public override var engineId: Int { 0 }
}

/// Java `StopUndoPointCommand`: undo cannot go before this point.
public final class StopUndoPointCommand: EmptyBodyCommand {}

/// Base of the data commands (historical phase-A name kept for source compatibility).
open class PhaseBCommand: Command {}

/// Java `QualifierStorageCommand`.
open class QualifierStorageCommand: PhaseBCommand {
    public var qualifier = Qualifier()

    func storeQualifier(_ output: BinaryDataOutput, _ q: Qualifier) throws {
        try output.writeLong(q.id)
        try output.writeLong(q.attributeForName)
        try output.writeSwimedString(q.name)
        try output.writeBoolean(q.isSystem)
        try output.writeInt(q.attributes.count)
        for a in q.attributes { try output.writeLong(a.id) }
        try output.writeInt(q.systemAttributes.count)
        for a in q.systemAttributes { try output.writeLong(a.id) }
    }

    func loadQualifier(_ input: BinaryDataInput) throws -> Qualifier {
        let q = Qualifier(id: try input.readLong())
        q.attributeForName = try input.readLong()
        q.name = try input.readSwimedString() ?? ""
        q.isSystem = try input.readBoolean()
        q.attributes = try loadAttributes(input)
        q.systemAttributes = try loadAttributes(input)
        return q
    }

    private func loadAttributes(_ input: BinaryDataInput) throws -> [Attribute] {
        let n = try input.readInt()
        var res: [Attribute] = []
        for _ in 0..<max(0, n) {
            let id = try input.readLong()
            if let a = engine?.attribute(withId: id) { res.append(a) }
        }
        return res
    }
}

/// Java `AttributeStorageCommand`.
open class AttributeStorageCommand: PhaseBCommand {
    public var attribute = Attribute()

    func storeAttribute(_ output: BinaryDataOutput, _ a: Attribute) throws {
        try output.writeLong(a.id)
        try output.writeSwimedString(a.name)
        try output.writeSwimedString(a.attributeType.pluginName)
        try output.writeSwimedString(a.attributeType.typeName)
        try output.writeBoolean(a.attributeType.isComparable)
    }

    func loadAttribute(_ input: BinaryDataInput) throws -> Attribute {
        let a = Attribute(id: try input.readLong())
        a.name = try input.readSwimedString() ?? ""
        let plugin = try input.readSwimedString() ?? ""
        let type = try input.readSwimedString() ?? ""
        a.attributeType = AttributeType(pluginName: plugin, typeName: type, isComparable: try input.readBoolean())
        return a
    }
}

/// Java `CreateQualifierCommand`.
public final class CreateQualifierCommand: PhaseBCommand {
    public var qualifierId: Int = -1
    public var isSystem = false
    public convenience init(engine: JournaledEngine?, qualifier: Qualifier) {
        self.init(engine: engine)
        qualifierId = qualifier.id
        isSystem = qualifier.isSystem
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        qualifierId = try input.readLong()
        isSystem = try input.readBoolean()
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try output.writeLong(qualifierId)
        try output.writeBoolean(isSystem)
    }
    public override func redo(_ iEngine: IEngine) {
        let q = isSystem ? iEngine.createSystemQualifier(id: qualifierId) : iEngine.createQualifier(id: qualifierId)
        engine?.fireQualifierCreated(QualifierEvent(engine: engine, oldQualifier: nil, newQualifier: q, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        let old = iEngine.qualifier(withId: qualifierId)
        iEngine.deleteQualifier(id: qualifierId)
        engine?.fireQualifierDeleted(QualifierEvent(engine: engine, oldQualifier: old, newQualifier: nil, journaled: true))
    }
}

/// Java `CreateAttributeCommand`.
public final class CreateAttributeCommand: AttributeStorageCommand {
    public convenience init(engine: JournaledEngine?, attribute: Attribute) {
        self.init(engine: engine)
        self.attribute = attribute.copy()
    }
    public override func readBody(_ input: BinaryDataInput) throws { attribute = try loadAttribute(input) }
    public override func writeBody(_ output: BinaryDataOutput) throws { try storeAttribute(output, attribute) }
    public override func redo(_ iEngine: IEngine) {
        let a = iEngine.createAttribute(id: attribute.id, type: attribute.attributeType)
        engine?.fireAttributeCreated(AttributeEvent(engine: engine, element: nil, attribute: a, oldValue: nil, newValue: a, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        iEngine.deleteAttribute(id: attribute.id)
        engine?.fireAttributeDeleted(AttributeEvent(engine: engine, element: nil, attribute: attribute, oldValue: attribute,
                                                    newValue: nil, journaled: true))
    }
}

/// Java `CreateElementCommand`.
public final class CreateElementCommand: PhaseBCommand {
    public var qualifierId: Int = -1
    public var elementId: Int = -1
    public convenience init(engine: JournaledEngine?, qualifierId: Int, elementId: Int) {
        self.init(engine: engine)
        self.qualifierId = qualifierId
        self.elementId = elementId
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        qualifierId = try input.readLong()
        elementId = try input.readLong()
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try output.writeLong(qualifierId)
        try output.writeLong(elementId)
    }
    public override func redo(_ iEngine: IEngine) {
        let e = iEngine.createElement(qualifierId: qualifierId, elementId: elementId)
        engine?.elementCreated(ElementEvent(engine: engine, oldElement: nil, newElement: e, qualifierId: qualifierId, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        let e = iEngine.element(withId: elementId)
        let event = ElementEvent(engine: engine, oldElement: e, newElement: nil, qualifierId: qualifierId, journaled: true)
        engine?.beforeElementDeleted(event)
        iEngine.deleteElement(id: elementId)
        engine?.elementDeleted(event)
    }
}

/// Java `UpdateQualifierCommand` (also keeps the data of attributes removed from the qualifier).
public final class UpdateQualifierCommand: QualifierStorageCommand {
    public var oldQualifier = Qualifier()
    public var newQualifier = Qualifier()
    /// Attributes present in `oldQualifier` but not in `newQualifier`.
    public private(set) var deletedAttributes: [Attribute] = []
    /// attribute id -> element id -> data deleted with the attribute.
    public var deletedData: [Int: [Int: Transaction]] = [:]

    public convenience init(engine: JournaledEngine?, oldQualifier: Qualifier, newQualifier: Qualifier) {
        self.init(engine: engine)
        self.oldQualifier = oldQualifier.createSaveCopy()
        self.newQualifier = newQualifier.createSaveCopy()
        initDeletedAttributes()
        for a in deletedAttributes {
            var put: [Int: Transaction] = [:]
            for (e, t) in engine?.attributeWhatWillBeDeleted(qualifierId: oldQualifier.id, attributeId: a.id) ?? [:] { put[e.id] = t }
            deletedData[a.id] = put
        }
    }

    private func initDeletedAttributes() {
        deletedAttributes = oldQualifier.attributes.filter { !newQualifier.attributes.contains($0) }
            + oldQualifier.systemAttributes.filter { !newQualifier.systemAttributes.contains($0) }
    }

    public override func readBody(_ input: BinaryDataInput) throws {
        let e = try Command.requireEngine(engine)
        oldQualifier = try loadQualifier(input)
        newQualifier = try loadQualifier(input)
        initDeletedAttributes()
        deletedData = [:]
        for a in deletedAttributes {
            var hash: [Int: Transaction] = [:]
            let n = try input.readInt()
            for _ in 0..<max(0, n) {
                let t = Transaction()
                let key = try input.readLong()
                let m = try input.readInt()
                for _ in 0..<max(0, m) { t.save.append(try Command.loadPersistent(e, input)) }
                hash[key] = t
            }
            deletedData[a.id] = hash
        }
    }

    public override func writeBody(_ output: BinaryDataOutput) throws {
        let e = try Command.requireEngine(engine)
        try storeQualifier(output, oldQualifier)
        try storeQualifier(output, newQualifier)
        for a in deletedAttributes {
            let hash = deletedData[a.id] ?? [:]
            try output.writeInt(hash.count)
            for key in hash.keys.sorted() {
                let t = hash[key]!
                try output.writeLong(key)
                try output.writeInt(t.delete.count)
                for p in t.delete { try Command.storePersistent(e, output, p) }
            }
        }
    }

    public override func redo(_ iEngine: IEngine) {
        iEngine.updateQualifier(newQualifier)
        let event = QualifierEvent(engine: engine, oldQualifier: oldQualifier, newQualifier: newQualifier, journaled: true)
        if oldQualifier.attributeForName != newQualifier.attributeForName {
            engine?.updateElementNames(old: oldQualifier, new: newQualifier)
        }
        engine?.fireQualifierUpdated(event)
    }

    public override func undo(_ iEngine: IEngine) {
        iEngine.updateQualifier(oldQualifier)
        let event = QualifierEvent(engine: engine, oldQualifier: newQualifier, newQualifier: oldQualifier, journaled: true)
        for a in deletedAttributes {
            for (elementId, t) in deletedData[a.id] ?? [:] {
                iEngine.setBinaryAttribute(elementId: elementId, attributeId: a.id, transaction: t)
                let element = iEngine.element(withId: elementId)
                let value = engine?.attributeValue(element: element, attribute: a)
                engine?.attributeChanged(AttributeEvent(engine: engine, element: element, attribute: a, oldValue: nil,
                                                        newValue: value, journaled: true))
            }
        }
        if oldQualifier.attributeForName != newQualifier.attributeForName {
            engine?.updateElementNames(old: newQualifier, new: oldQualifier)
        }
        engine?.fireQualifierUpdated(event)
    }
}

/// Java `UpdateAttributeCommand`.
public final class UpdateAttributeCommand: AttributeStorageCommand {
    public var oldAttribute = Attribute()
    public var newAttribute = Attribute()
    public convenience init(engine: JournaledEngine?, oldAttribute: Attribute, newAttribute: Attribute) {
        self.init(engine: engine)
        self.oldAttribute = oldAttribute.copy()
        self.newAttribute = newAttribute.copy()
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        oldAttribute = try loadAttribute(input)
        newAttribute = try loadAttribute(input)
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try storeAttribute(output, oldAttribute)
        try storeAttribute(output, newAttribute)
    }
    public override func redo(_ iEngine: IEngine) {
        iEngine.updateAttribute(newAttribute)
        engine?.fireAttributeUpdated(AttributeEvent(engine: engine, element: nil, attribute: newAttribute, oldValue: oldAttribute,
                                                    newValue: newAttribute, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        iEngine.updateAttribute(oldAttribute)
        engine?.fireAttributeUpdated(AttributeEvent(engine: engine, element: nil, attribute: oldAttribute, oldValue: newAttribute,
                                                    newValue: oldAttribute, journaled: true))
    }
}

/// Java `DeleteQualifierCommand`.
public final class DeleteQualifierCommand: QualifierStorageCommand {
    public var isSystem = false
    public convenience init(engine: JournaledEngine?, qualifier: Qualifier) {
        self.init(engine: engine)
        self.qualifier = qualifier.createSaveCopy()
        isSystem = qualifier.isSystem
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        qualifier = try loadQualifier(input)
        isSystem = try input.readBoolean()
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try storeQualifier(output, qualifier)
        try output.writeBoolean(isSystem)
    }
    public override func redo(_ iEngine: IEngine) {
        iEngine.deleteQualifier(id: qualifier.id)
        engine?.fireQualifierDeleted(QualifierEvent(engine: engine, oldQualifier: qualifier, newQualifier: nil, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        let old = isSystem ? iEngine.createSystemQualifier(id: qualifier.id) : iEngine.createQualifier(id: qualifier.id)
        engine?.fireQualifierCreated(QualifierEvent(engine: engine, oldQualifier: nil, newQualifier: old, journaled: true))
        iEngine.updateQualifier(qualifier)
        engine?.fireQualifierUpdated(QualifierEvent(engine: engine, oldQualifier: old, newQualifier: qualifier, journaled: true))
    }
}

/// Java `DeleteAttributeCommand` (also captures the attribute property data).
public final class DeleteAttributeCommand: AttributeStorageCommand {
    public var propertyTransaction: Transaction?
    public convenience init(engine: JournaledEngine?, attribute: Attribute) {
        self.init(engine: engine)
        self.attribute = attribute.copy()
        propertyTransaction = engine?.attributePropertyWhatWillBeDeleted(attributeId: attribute.id)
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        let e = try Command.requireEngine(engine)
        let t = Transaction()
        let c = try input.readInt()
        for _ in 0..<max(0, c) { t.save.append(try Command.loadPersistent(e, input)) }
        propertyTransaction = t
        attribute = try loadAttribute(input)
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        let e = try Command.requireEngine(engine)
        let delete = propertyTransaction?.delete ?? []
        try output.writeInt(delete.count)
        for p in delete { try Command.storePersistent(e, output, p) }
        try storeAttribute(output, attribute)
    }
    public override func redo(_ iEngine: IEngine) {
        let event = AttributeEvent(engine: engine, element: nil, attribute: attribute, oldValue: attribute, newValue: nil, journaled: true)
        engine?.fireBeforeAttributeDeleted(event)
        iEngine.deleteAttribute(id: attribute.id)
        engine?.fireAttributeDeleted(event)
    }
    public override func undo(_ iEngine: IEngine) {
        let old = iEngine.createAttribute(id: attribute.id, type: attribute.attributeType)
        iEngine.setBinaryAttribute(elementId: -1, attributeId: attribute.id, transaction: propertyTransaction ?? Transaction())
        engine?.fireAttributeCreated(AttributeEvent(engine: engine, element: nil, attribute: attribute, oldValue: nil,
                                                    newValue: attribute, journaled: true))
        iEngine.updateAttribute(attribute)
        engine?.attributeChanged(AttributeEvent(engine: engine, element: nil, attribute: attribute, oldValue: old,
                                                newValue: attribute, journaled: true))
    }
}

/// Java `DeleteElementCommand` (captures the element's attribute data for undo).
public final class DeleteElementCommand: PhaseBCommand {
    public var qualifierId: Int = -1
    public var elementId: Int = -1
    /// Unused by the journal format (kept from phase A).
    public var name: String = ""
    public var attributeData: [Transaction] = []
    public convenience init(engine: JournaledEngine?, qualifierId: Int, elementId: Int, attributeData: [Transaction]) {
        self.init(engine: engine)
        self.qualifierId = qualifierId
        self.elementId = elementId
        self.attributeData = attributeData
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        let e = try Command.requireEngine(engine)
        qualifierId = try input.readLong()
        elementId = try input.readLong()
        let n = try input.readInt()
        attributeData = []
        for _ in 0..<max(0, n) {
            let t = Transaction()
            t.removeBranchInfo = try input.readBoolean()
            let m = try input.readInt()
            for _ in 0..<max(0, m) { t.save.append(try Command.loadPersistent(e, input)) }
            attributeData.append(t)
        }
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        let e = try Command.requireEngine(engine)
        try output.writeLong(qualifierId)
        try output.writeLong(elementId)
        try output.writeInt(attributeData.count)
        for t in attributeData {
            try output.writeBoolean(t.removeBranchInfo)
            try output.writeInt(t.delete.count)
            for p in t.delete { try Command.storePersistent(e, output, p) }
        }
    }
    public override func redo(_ iEngine: IEngine) {
        let old = iEngine.element(withId: elementId)
        let event = ElementEvent(engine: engine, oldElement: old, newElement: nil, qualifierId: qualifierId, journaled: true)
        engine?.beforeElementDeleted(event)
        iEngine.deleteElement(id: elementId)
        engine?.elementDeleted(event)
    }
    public override func undo(_ iEngine: IEngine) {
        guard let q = iEngine.qualifier(withId: qualifierId) else { return }
        let element = iEngine.createElement(qualifierId: qualifierId, elementId: elementId)
        engine?.elementCreated(ElementEvent(engine: engine, oldElement: nil, newElement: element, qualifierId: qualifierId, journaled: true))
        for (i, attr) in (q.attributes + q.systemAttributes).enumerated() {
            if i < attributeData.count {
                iEngine.setBinaryAttribute(elementId: elementId, attributeId: attr.id, transaction: attributeData[i])
            }
            let object = engine?.attributeValue(element: element, attribute: attr)
            if attr.id == q.attributeForName, let o = object { element.name = "\(o)" }
            engine?.attributeChanged(AttributeEvent(engine: engine, element: element, attribute: attr, oldValue: nil,
                                                    newValue: object, journaled: true))
        }
    }
}

/// Java `TransactionStorageCommand`: a persistent-level attribute change.
public final class TransactionStorageCommand: PhaseBCommand {
    public var save: [Persistent] = []
    public var delete: [Persistent] = []
    public var updateOld: [Persistent] = []
    public var updateNew: [Persistent] = []
    public var attributeId: Int = -1
    public var elementId: Int = -1
    public var removeBranchInfo = false
    public convenience init(engine: JournaledEngine?, elementId: Int, attributeId: Int, transaction: Transaction) {
        self.init(engine: engine)
        self.elementId = elementId
        self.attributeId = attributeId
        removeBranchInfo = transaction.removeBranchInfo
        save = transaction.save
        updateNew = transaction.update
        updateOld = transaction.oldUpdate
        delete = transaction.delete
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        let e = try Command.requireEngine(engine)
        removeBranchInfo = try input.readBoolean()
        attributeId = try input.readLong()
        elementId = try input.readLong()
        func read() throws -> [Persistent] {
            var l: [Persistent] = []
            while try input.readByte() == 1 { l.append(try Command.loadPersistent(e, input)) }
            return l
        }
        save = try read()
        delete = try read()
        updateOld = try read()
        updateNew = try read()
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        let e = try Command.requireEngine(engine)
        try output.writeBoolean(removeBranchInfo)
        try output.writeLong(attributeId)
        try output.writeLong(elementId)
        for list in [save, delete, updateOld, updateNew] {
            for p in list {
                try output.writeByte(1)
                try Command.storePersistent(e, output, p)
            }
            try output.writeByte(0)
        }
    }
    public override func redo(_ iEngine: IEngine) {
        let t = Transaction(save: save, update: updateNew, delete: delete)
        setAttribute(t, iEngine)
    }
    public override func undo(_ iEngine: IEngine) {
        let t = Transaction(save: delete, update: updateOld, delete: save)
        t.removeBranchInfo = removeBranchInfo
        setAttribute(t, iEngine)
    }
    private func setAttribute(_ t: Transaction, _ iEngine: IEngine) {
        let element = iEngine.element(withId: elementId)
        guard let attribute = iEngine.attribute(withId: attributeId) else { return }
        let oldValue = engine?.attributeValue(element: element, attribute: attribute)
        iEngine.setBinaryAttribute(elementId: elementId, attributeId: attributeId, transaction: t)
        let newValue = engine?.attributeValue(element: element, attribute: attribute)
        if let element = element, let e = engine {
            if let q = e.qualifier(withId: e.qualifierId(forElement: elementId)), q.attributeForName == attributeId {
                element.name = newValue.map { "\($0)" } ?? ""
            }
        }
        engine?.attributeChanged(AttributeEvent(engine: engine, element: element, attribute: attribute, oldValue: oldValue,
                                                newValue: newValue, journaled: true))
    }
}

/// Java `NextCommand` (sequence value; redo replays the sequence, no undo).
public final class NextCommand: PhaseBCommand {
    public var value: Int = 0
    public var sequence: String = ""
    public convenience init(engine: JournaledEngine?, value: Int, sequence: String) {
        self.init(engine: engine)
        self.value = value
        self.sequence = sequence
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        value = try input.readLong()
        sequence = try input.readSwimedString() ?? ""
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try output.writeLong(value)
        try output.writeSwimedString(sequence)
    }
    public override func redo(_ engine: IEngine) {
        while value > engine.nextValue(sequence: sequence) {}
    }
    public override func undo(_ engine: IEngine) {}
}

/// Java `FormulaCommand`.
public final class FormulaCommand: PhaseBCommand {
    public var oldInfo: CalculateInfo?
    public var newInfo: CalculateInfo?
    public convenience init(engine: JournaledEngine?, oldInfo: CalculateInfo?, newInfo: CalculateInfo?) {
        self.init(engine: engine)
        self.oldInfo = oldInfo
        self.newInfo = newInfo
    }
    private func readInfo(_ input: BinaryDataInput) throws -> CalculateInfo? {
        guard try input.readBoolean() else { return nil }
        var info = CalculateInfo()
        info.attributeId = try input.readLong()
        info.elementId = try input.readLong()
        info.autoRecalculate = try input.readBoolean()
        info.formula = try input.readSwimedString()
        return info
    }
    private func writeInfo(_ info: CalculateInfo?, _ output: BinaryDataOutput) throws {
        guard let info = info else { try output.writeBoolean(false); return }
        try output.writeBoolean(true)
        try output.writeLong(info.attributeId)
        try output.writeLong(info.elementId)
        try output.writeBoolean(info.autoRecalculate)
        try output.writeSwimedString(info.formula)
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        oldInfo = try readInfo(input)
        newInfo = try readInfo(input)
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try writeInfo(oldInfo, output)
        try writeInfo(newInfo, output)
    }
    public override func redo(_ iEngine: IEngine) {
        if let n = newInfo { iEngine.setCalculateInfo(n) }
        engine?.formulaChanged(FormulaEvent(engine: engine, journaled: true, oldFormula: oldInfo, newFormula: newInfo))
    }
    public override func undo(_ iEngine: IEngine) {
        var old = oldInfo
        if old == nil, let n = newInfo { old = CalculateInfo(elementId: n.elementId, attributeId: n.attributeId, formula: nil) }
        if let o = old { iEngine.setCalculateInfo(o) }
        engine?.formulaChanged(FormulaEvent(engine: engine, journaled: true, oldFormula: newInfo, newFormula: old))
    }
}

/// Java `SetElementQualifierCommand`.
public final class SetElementQualifierCommand: PhaseBCommand {
    public var elementId: Int = -1
    public var oldQualifierId: Int = -1
    public var newQualifierId: Int = -1
    public var removedData: [Transaction] = []

    /// Java `SetElementQualifierCommand(JournaledEngine, long old, long new, long elementId, Transaction[])`.
    public convenience init(engine: JournaledEngine?, oldQualifierId: Int, newQualifierId: Int, elementId: Int, data: [Transaction]) {
        self.init(engine: engine)
        self.oldQualifierId = oldQualifierId
        self.newQualifierId = newQualifierId
        self.elementId = elementId
        self.removedData = data
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        let e = try Command.requireEngine(engine)
        oldQualifierId = try input.readLong()
        newQualifierId = try input.readLong()
        elementId = try input.readLong()
        let n = try input.readInt()
        removedData = []
        for _ in 0..<max(0, n) {
            let t = Transaction()
            let m = try input.readInt()
            for _ in 0..<max(0, m) { t.save.append(try Command.loadPersistent(e, input)) }
            removedData.append(t)
        }
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        let e = try Command.requireEngine(engine)
        try output.writeLong(oldQualifierId)
        try output.writeLong(newQualifierId)
        try output.writeLong(elementId)
        try output.writeInt(removedData.count)
        for t in removedData {
            try output.writeInt(t.delete.count)
            for p in t.delete { try Command.storePersistent(e, output, p) }
        }
    }
    public override func redo(_ iEngine: IEngine) {
        guard let old = iEngine.element(withId: elementId) else { return }
        let newElement = Element(id: old.id, qualifierId: newQualifierId, name: old.name)
        let event = ElementEvent(engine: engine, oldElement: old, newElement: newElement, qualifierId: oldQualifierId, journaled: true)
        engine?.beforeElementDeleted(event)
        iEngine.setElementQualifier(elementId: elementId, qualifierId: newQualifierId)
        engine?.removeElementQualifierFromBuffer(elementId)
        engine?.elementDeleted(event)
        engine?.elementCreated(event)
    }
    public override func undo(_ iEngine: IEngine) {
        guard let element = iEngine.element(withId: elementId) else { return }
        let newElement = Element(id: element.id, qualifierId: oldQualifierId, name: element.name)
        var event = ElementEvent(engine: engine, oldElement: element, newElement: newElement, qualifierId: newQualifierId, journaled: true)
        engine?.beforeElementDeleted(event)
        iEngine.setElementQualifier(elementId: elementId, qualifierId: oldQualifierId)
        engine?.removeElementQualifierFromBuffer(elementId)
        engine?.elementDeleted(event)
        event = ElementEvent(engine: engine, oldElement: element, newElement: newElement, qualifierId: oldQualifierId, journaled: true)
        engine?.elementCreated(event)
        guard let oldQ = iEngine.qualifier(withId: oldQualifierId), let newQ = iEngine.qualifier(withId: newQualifierId) else { return }
        let attrs = oldQ.attributes.filter { !newQ.attributes.contains($0) } + oldQ.systemAttributes.filter { !newQ.systemAttributes.contains($0) }
        var i = 0
        for a in oldQ.attributes + oldQ.systemAttributes {
            if attrs.contains(a) {
                if i < removedData.count { iEngine.setBinaryAttribute(elementId: elementId, attributeId: a.id, transaction: removedData[i]) }
                i += 1
            }
            if let object = engine?.attributeValue(element: newElement, attribute: a) {
                engine?.attributeChanged(AttributeEvent(engine: engine, element: newElement, attribute: a, oldValue: nil,
                                                        newValue: object, journaled: true))
            }
        }
    }
}

/// Java `SetStreamCommand`.
public final class SetStreamCommand: PhaseBCommand {
    public var path: String = ""
    public var oldData: Data?
    public var newData: Data?
    public convenience init(engine: JournaledEngine?, path: String, oldData: Data?, newData: Data?) {
        self.init(engine: engine)
        self.path = path
        self.oldData = oldData
        self.newData = newData
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        path = try input.readSwimedString() ?? ""
        var n = try input.readInt()
        oldData = n >= 0 ? try input.readFully(n) : nil
        n = try input.readInt()
        newData = n >= 0 ? try input.readFully(n) : nil
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try output.writeSwimedString(path)
        for d in [oldData, newData] {
            if let d = d {
                try output.writeInt(d.count)
                try output.write(d)
            } else {
                try output.writeInt(-1)
            }
        }
    }
    public override func redo(_ iEngine: IEngine) {
        iEngine.setStream(path: path, data: newData)
        engine?.fireStreamUpdated(StreamEvent(engine: engine, path: path, data: newData, journaled: true))
    }
    public override func undo(_ iEngine: IEngine) {
        iEngine.setStream(path: path, data: oldData)
        engine?.fireStreamUpdated(StreamEvent(engine: engine, path: path, data: oldData, journaled: true))
    }
}

/// Java `NewBranchCommand` (restores branches on journal replay; no undo).
public final class NewBranchCommand: PhaseBCommand {
    public var parentBranchId: Int = 0
    public var branchId: Int = 0
    public var reason: String?
    public var type: Int = 0
    public var module: String?

    public convenience init(engine: JournaledEngine?, parentBranchId: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        self.init(engine: engine)
        self.parentBranchId = parentBranchId
        self.branchId = branchId
        self.reason = reason
        self.type = type
        self.module = module
    }
    public override func writeBody(_ output: BinaryDataOutput) throws {
        try output.writeLong(parentBranchId)
        try output.writeLong(branchId)
        try output.writeString(reason)
        try output.writeInt(type)
        try output.writeString(module)
    }
    public override func readBody(_ input: BinaryDataInput) throws {
        parentBranchId = try input.readLong()
        branchId = try input.readLong()
        reason = try input.readString()
        type = try input.readInt()
        module = try input.readString()
    }
    public override func redo(_ engine: IEngine) {
        engine.createBranch(parent: parentBranchId, branchId: branchId, reason: reason, type: type, module: module)
    }
    /// Java threw "Undo not supported for new branch command"; Swift ignores it.
    public override func undo(_ engine: IEngine) {}
}
