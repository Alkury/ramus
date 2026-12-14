// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.net.common.tcp.InvocableFactory / com.ramussoft.server.tcp.EngineInvockerImpl
// (reflective invocation of the session engine by method name). Swift dispatches explicitly.

import Foundation
import RamusCore

/// Positional argument reader for one request.
struct ArgReader {
    let args: [WireValue]
    let coder: WireCoder

    func at(_ i: Int) throws -> WireValue {
        guard i < args.count else { throw RamusNetError.invalidArgument("missing argument #\(i)") }
        return args[i]
    }
    func int(_ i: Int) throws -> Int {
        guard let v = try at(i).intValue else { throw RamusNetError.invalidArgument("argument #\(i) must be an integer") }
        return v
    }
    func bool(_ i: Int) throws -> Bool {
        guard let v = try at(i).boolValue else { throw RamusNetError.invalidArgument("argument #\(i) must be a boolean") }
        return v
    }
    func string(_ i: Int) throws -> String {
        guard let v = try at(i).stringValue else { throw RamusNetError.invalidArgument("argument #\(i) must be a string") }
        return v
    }
    func optString(_ i: Int) throws -> String? { let w = try at(i); return w.isNull ? nil : w.stringValue }
    func optData(_ i: Int) throws -> Data? { let w = try at(i); return w.isNull ? nil : w.dataValue }
    func array(_ i: Int) throws -> [WireValue] {
        guard let v = try at(i).arrayValue else { throw RamusNetError.invalidArgument("argument #\(i) must be an array") }
        return v
    }
    func ints(_ i: Int) throws -> [Int] { try array(i).map { guard let x = $0.intValue else { throw RamusNetError.invalidArgument("int expected") }; return x } }
    func strings(_ i: Int) throws -> [String] { try array(i).map { $0.stringValue ?? "" } }
    func qualifier(_ i: Int) throws -> Qualifier { try coder.decodeQualifier(at(i)) }
    func attribute(_ i: Int) throws -> Attribute { try coder.decodeAttribute(at(i)) }
    func attributes(_ i: Int) throws -> [Attribute] { try array(i).map(coder.decodeAttribute) }
    func element(_ i: Int) throws -> Element { try coder.decodeElement(at(i)) }
    func optElement(_ i: Int) throws -> Element? { let w = try at(i); return w.isNull ? nil : try coder.decodeElement(w) }
    func elements(_ i: Int) throws -> [Element] { try array(i).map(coder.decodeElement) }
    func attributeType(_ i: Int) throws -> AttributeType { try coder.decodeAttributeType(at(i)) }
    func transaction(_ i: Int) throws -> Transaction { try coder.decodeTransaction(at(i)) }
    func calculateInfo(_ i: Int) throws -> CalculateInfo { try coder.decodeCalculateInfo(at(i)) }
    func branch(_ i: Int) throws -> Branch { try coder.decodeBranch(at(i)) }
    func findObjects(_ i: Int) throws -> [FindObject] { try array(i).map(coder.decodeFindObject) }
    func user(_ i: Int) throws -> RamusUser { try coder.decodeUser(at(i)) }
    func group(_ i: Int) throws -> RamusGroup { try coder.decodeGroup(at(i)) }
}

/// Methods that change the model (mark it dirty for the autosave).
let mutatingMethods: Set<RemoteMethod> = [
    .createQualifier, .createSystemQualifier, .updateQualifier, .deleteQualifier, .createAttribute,
    .createSystemAttribute, .updateAttribute, .deleteAttribute, .createElement, .deleteElement,
    .setElementQualifier, .setBinaryAttribute, .deleteStream, .setStream, .nextValue, .setCalculateInfo,
    .createBranch, .createBranchWithId, .deleteBranch, .setActiveBranch, .updateBranch, .setAttributeValue,
    .replaceElements, .setUndoableStream, .commitUserTransaction, .rollbackUserTransaction,
    .undoUserTransaction, .redoUserTransaction, .callExtension,
]

extension RamusServer {
    /// Executes an engine/journal/rules/log/extension call on the model queue.
    func executeModelCall(_ method: RemoteMethod, _ a: ArgReader, session s: ServerSession) throws -> WireValue {
        guard let se = s.sessionEngine, let rules = s.rules else { throw RamusNetError.notAuthenticated }
        let e = se.engine
        let c = a.coder
        let factory = se.pluginFactory

        func requireType(_ attr: Attribute) throws -> AttributeConverter {
            guard let p = factory.attributePlugin(for: attr.attributeType) else {
                throw RamusNetError.unsupported("attribute type \(attr.attributeType) is not installed on the server")
            }
            return p.attributeConverter
        }
        func deny(_ ok: Bool, _ msg: String) throws { if !ok { throw RamusNetError.accessDenied(msg) } }
        func q(_ x: Qualifier?) -> WireValue { x.map(c.encodeQualifier) ?? .null }
        func at(_ x: Attribute?) -> WireValue { x.map(c.encodeAttribute) ?? .null }
        func el(_ x: Element?) -> WireValue { x.map(c.encodeElement) ?? .null }
        func qs(_ x: [Qualifier]) -> WireValue { .array(x.map(c.encodeQualifier)) }
        func ats(_ x: [Attribute]) -> WireValue { .array(x.map(c.encodeAttribute)) }
        func els(_ x: [Element]) -> WireValue { .array(x.map(c.encodeElement)) }
        func cis(_ x: [CalculateInfo]) -> WireValue { .array(x.map(c.encodeCalculateInfo)) }
        func txs(_ x: [Transaction]) -> WireValue { .array(x.map(c.encodeTransaction)) }
        func undoRedoAllowed() throws { if !configuration.canUndoRedo { throw RamusNetError.unsupported("undo/redo is disabled on this server") } }

        switch method {
        // MARK: qualifiers
        case .createQualifier:
            try deny(rules.canCreateQualifier(), "Can not create qualifier.")
            let id = try a.int(0)
            return q(id == -1 ? e.createQualifier() : e.createQualifier(id: id))
        case .createSystemQualifier:
            let id = try a.int(0)
            return q(id == -1 ? e.createSystemQualifier() : e.createSystemQualifier(id: id))
        case .getQualifier: return q(e.qualifier(withId: try a.int(0)))
        case .getQualifiers: return qs(e.qualifiers())
        case .getSystemQualifiers: return qs(e.systemQualifiers())
        case .getSystemQualifier: return q(e.systemQualifier(named: try a.string(0)))
        case .getQualifierByName: return q(e.qualifier(named: try a.string(0)))
        case .updateQualifier:
            let x = try a.qualifier(0)
            try deny(rules.canUpdateQualifier(x.id), "Can not update qualifier.")
            for attr in x.attributes + x.systemAttributes { _ = try requireType(attr) }
            e.updateQualifier(x)
            return .null
        case .deleteQualifier:
            let id = try a.int(0)
            try deny(rules.canDeleteQualifier(id), "Can not delete qualifier.")
            e.deleteQualifier(id: id)
            return .null

        // MARK: attributes
        case .createAttribute:
            try deny(rules.canCreateAttribute(), "Can not create attribute.")
            let id = try a.int(0)
            let t = try a.attributeType(1)
            guard factory.attributePlugin(for: t) != nil else { throw RamusNetError.unsupported("attribute type \(t) is not installed on the server") }
            return at(id == -1 ? e.createAttribute(t) : e.createAttribute(id: id, type: t))
        case .createSystemAttribute:
            let t = try a.attributeType(0)
            guard factory.attributePlugin(for: t) != nil else { throw RamusNetError.unsupported("attribute type \(t) is not installed on the server") }
            return at(e.createSystemAttribute(t))
        case .getAttribute: return at(e.attribute(withId: try a.int(0)))
        case .getAttributes: return ats(e.attributes())
        case .getSystemAttributes: return ats(e.systemAttributes())
        case .getAttributeByName: return at(e.attribute(named: try a.string(0)))
        case .getSystemAttribute: return at(e.systemAttribute(named: try a.string(0)))
        case .updateAttribute:
            let x = try a.attribute(0)
            try deny(rules.canUpdateAttribute(x.id), "Can not update attribute.")
            _ = try requireType(x)
            e.updateAttribute(x)
            return .null
        case .deleteAttribute:
            let id = try a.int(0)
            try deny(rules.canDeleteAttribute(id), "Can not delete attribute.")
            e.deleteAttribute(id: id)
            return .null
        case .getAttributeTypes: return .array(e.attributeTypes().map(c.encodeAttributeType))
        case .getSystemAttributeTypes: return .array(e.systemAttributeTypes().map(c.encodeAttributeType))

        // MARK: elements
        case .createElement:
            let qid = try a.int(0), eid = try a.int(1)
            try deny(rules.canCreateElement(qualifierId: qid), "Can not create element.")
            guard e.qualifier(withId: qid) != nil else { throw RamusNetError.notFound("qualifier \(qid)") }
            return el(eid == -1 ? e.createElement(qualifierId: qid) : e.createElement(qualifierId: qid, elementId: eid))
        case .getElement: return el(e.element(withId: try a.int(0)))
        case .getElementByName: return el(e.element(named: try a.string(0), qualifierId: try a.int(1)))
        case .getElements: return els(e.elements(qualifierId: try a.int(0)))
        case .getElementsByFind:
            let attr = try a.attribute(1)
            return els(e.elements(qualifierId: try a.int(0), attribute: attr, findObjects: try a.findObjects(2)))
        case .getElementCount: return .int(e.elementCount(qualifierId: try a.int(0)))
        case .getQualifierIdForElement: return .int(e.qualifierId(forElement: try a.int(0)))
        case .deleteElement:
            let id = try a.int(0)
            try deny(rules.canDeleteElements([id]), "Can not delete element.")
            e.deleteElement(id: id)
            return .null
        case .setElementQualifier:
            let eid = try a.int(0), qid = try a.int(1)
            try deny(rules.canUpdateQualifier(e.qualifierId(forElement: eid)) && rules.canUpdateQualifier(qid), "Can not move element.")
            e.setElementQualifier(elementId: eid, qualifierId: qid)
            return .null

        // MARK: raw data
        case .getBinaryElements:
            let map = e.binaryElements(qualifierId: try a.int(0), attributeIds: try a.ints(1))
            return .array(map.sorted { $0.key.id < $1.key.id }.map {
                .array([c.encodeElement($0.key), .array($0.value.map(c.encodePersistentLists))])
            })
        case .getBinaryAttribute:
            return c.encodePersistentLists(e.binaryAttribute(elementId: try a.int(0), attributeId: try a.int(1)))
        case .getBinaryBranchAttribute:
            return c.encodePersistentLists(e.binaryBranchAttribute(elementId: try a.int(0), attributeId: try a.int(1), branchId: try a.int(2)))
        case .setBinaryAttribute:
            let eid = try a.int(0), aid = try a.int(1)
            return .bool(e.setBinaryAttribute(elementId: eid, attributeId: aid, transaction: try a.transaction(2)))
        case .getAttributeWhatWillBeDeleted: return txs(e.attributeWhatWillBeDeleted(elementId: try a.int(0)))
        case .getAttributesWhatWillBeDeleted:
            return txs(e.attributesWhatWillBeDeleted(elementId: try a.int(0), attributes: try a.attributes(1)))
        case .getAttributePropertyWhatWillBeDeleted:
            return c.encodeTransaction(e.attributePropertyWhatWillBeDeleted(attributeId: try a.int(0)))
        case .getQualifierAttributeWhatWillBeDeleted:
            let m = e.attributeWhatWillBeDeleted(qualifierId: try a.int(0), attributeId: try a.int(1))
            return .array(m.sorted { $0.key.id < $1.key.id }.map { .array([c.encodeElement($0.key), c.encodeTransaction($0.value)]) })
        case .getId: return .int(e.id)

        // MARK: streams, sequences, formulas
        case .getStreamNames: return .array(e.streamNames().map { .string($0) })
        case .deleteStream: return .bool(e.deleteStream(path: try a.string(0)))
        case .getStream: return e.stream(path: try a.string(0)).map { .data($0) } ?? .null
        case .setStream:
            e.setStream(path: try a.string(0), data: try a.optData(1))
            return .null
        case .setUndoableStream:
            e.setUndoableStream(path: try a.string(0), data: try a.optData(1))
            return .null
        case .nextValue: return .int(e.nextValue(sequence: try a.string(0)))
        case .setCalculateInfo:
            let ci = try a.calculateInfo(0)
            try deny(rules.canUpdateElement(ci.elementId, attributeId: ci.attributeId), "Can not update element.")
            e.setCalculateInfo(ci)
            return .null
        case .getCalculateInfo:
            return e.calculateInfo(elementId: try a.int(0), attributeId: try a.int(1)).map(c.encodeCalculateInfo) ?? .null
        case .getDependences:
            return cis(e.dependences(elementId: try a.int(0), attributeId: try a.int(1), autoRecalculate: try a.bool(2)))
        case .findCalculateInfos: return cis(e.findCalculateInfos(like: try a.string(0), autoRecalculate: try a.bool(1)))

        // MARK: branches
        case .createBranch:
            return .int(e.createBranch(parent: try a.int(0), reason: try a.optString(1), type: try a.int(2), module: try a.optString(3)))
        case .createBranchWithId:
            e.createBranch(parent: try a.int(0), branchId: try a.int(1), reason: try a.optString(2), type: try a.int(3), module: try a.optString(4))
            return .null
        case .deleteBranch:
            let b = try a.int(0)
            guard b != 0 else { throw RamusNetError.invalidArgument("Branch 0 can not be deleted") }
            e.deleteBranch(b)
            return .null
        case .getActiveBranch: return .int(e.activeBranch)
        case .setActiveBranch: e.setActiveBranch(try a.int(0)); return .null
        case .getRootBranch: return c.encodeBranch(e.rootBranch())
        case .updateBranch: e.updateBranch(try a.branch(0)); return .null

        // MARK: typed values
        case .getElementsValues:
            let qual = try a.qualifier(0)
            let attrs = try a.attributes(1)
            // Attributes of types not installed on the server come back as null (Java would
            // have failed the whole call).
            let convs = attrs.map { factory.attributePlugin(for: $0.attributeType)?.attributeConverter }
            let known = attrs.enumerated().filter { convs[$0.offset] != nil }.map(\.element)
            let knownMap = e.elements(qualifier: qual, attributes: known)
            let map: [Element: [Any?]] = knownMap.mapValues { vals in
                var it = vals.makeIterator()
                return convs.map { $0 == nil ? nil : (it.next() ?? nil) }
            }
            return .array(map.sorted { $0.key.id < $1.key.id }.map { entry in
                let vals: [WireValue] = entry.value.enumerated().map { i, v in
                    i < attrs.count && convs[i] != nil
                        ? c.encodeAttributeValueLossy(v, attribute: attrs[i], elementId: entry.key.id, engine: e, converter: convs[i])
                        : .null
                }
                return .array([c.encodeElement(entry.key), .array(vals)])
            })
        case .getAttributeValue:
            let element = try a.optElement(0)
            let attr = try a.attribute(1)
            let conv = try requireType(attr)
            let v = e.attributeValue(element: element, attribute: attr)
            return try c.encodeAttributeValue(v, attribute: attr, elementId: element?.id ?? -1, engine: e, converter: conv)
        case .setAttributeValue:
            let element = try a.optElement(0)
            let attr = try a.attribute(1)
            let conv = try requireType(attr)
            if let el = element {
                try deny(rules.canUpdateElement(el.id, attributeId: attr.id), "Can not update element.")
            } else if attr.attributeType.description != "Core.Variant" {
                try deny(rules.canUpdateElement(-1, attributeId: attr.id), "Can not update attribute property.")
            }
            let v = try c.decodeAttributeValue(try a.at(2), attribute: attr, elementId: element?.id ?? -1, engine: e, converter: conv)
            e.setAttributeValue(element: element, attribute: attr, value: v)
            return .null
        case .toUserValue:
            let attr = try a.attribute(0)
            let conv = try requireType(attr)
            let element = try a.optElement(1)
            let v = try c.decodeAttributeValue(try a.at(2), attribute: attr, elementId: element?.id ?? -1, engine: e, converter: conv)
            let u = e.toUserValue(attribute: attr, element: element, value: v)
            return (try? c.encodeAttributeValue(u, attribute: attr, elementId: element?.id ?? -1, engine: e, converter: conv))
                ?? u.map { .string(String(describing: $0)) } ?? .null
        case .findElements:
            let attr = try a.attribute(1)
            let conv = try requireType(attr)
            let v = try c.decodeAttributeValue(try a.at(2), attribute: attr, elementId: -1, engine: e, converter: conv)
            return els(e.findElements(qualifierId: try a.int(0), attribute: attr, value: v))
        case .replaceElements:
            e.replaceElements(try a.elements(0), with: try a.element(1))
            return .null

        // MARK: journal
        case .canUndo: return .bool(configuration.canUndoRedo && se.journal.canUndo())
        case .canRedo: return .bool(configuration.canUndoRedo && se.journal.canRedo())
        case .startUserTransaction: se.journal.startUserTransaction(); return .null
        case .commitUserTransaction:
            guard se.journal.isUserTransactionStarted() else { throw RamusNetError.invalidArgument("Trying to end user transaction, but it is not started.") }
            se.journal.commitUserTransaction()
            return .null
        case .rollbackUserTransaction: se.journal.rollbackUserTransaction(); return .null
        case .undoUserTransaction:
            try undoRedoAllowed()
            guard se.journal.canUndo() else { return .null }
            se.journal.undoUserTransaction()
            return .null
        case .redoUserTransaction:
            try undoRedoAllowed()
            guard se.journal.canRedo() else { return .null }
            se.journal.redoUserTransaction()
            return .null
        case .isUserTransactionStarted: return .bool(se.journal.isUserTransactionStarted())
        case .setNoUndoPoint: se.journal.setNoUndoPoint(); return .null
        case .getJournalBranch: return .int(se.journal.branch)
        case .isJournalEnabled: return .bool(se.journal.isEnabled)

        // MARK: access rules
        case .canReadQualifier: return .bool(rules.canReadQualifier(try a.int(0)))
        case .canReadElement: return .bool(rules.canReadElement(try a.int(0)))
        case .canReadElementAttribute: return .bool(rules.canReadElement(try a.int(0), attributeId: try a.int(1)))
        case .canReadAttribute: return .bool(rules.canReadAttribute(qualifierId: try a.int(0), attributeId: try a.int(1)))
        case .canUpdateQualifier: return .bool(rules.canUpdateQualifier(try a.int(0)))
        case .canUpdateElement: return .bool(rules.canUpdateElement(try a.int(0), attributeId: try a.int(1)))
        case .canUpdateAttribute: return .bool(rules.canUpdateAttribute(try a.int(0)))
        case .canUpdateQualifierAttribute: return .bool(rules.canUpdateAttribute(qualifierId: try a.int(0), attributeId: try a.int(1)))
        case .canDeleteQualifier: return .bool(rules.canDeleteQualifier(try a.int(0)))
        case .canDeleteElements: return .bool(rules.canDeleteElements(try a.ints(0)))
        case .canDeleteAttribute: return .bool(rules.canDeleteAttribute(try a.int(0)))
        case .canCreateQualifier: return .bool(rules.canCreateQualifier())
        case .canCreateElement: return .bool(rules.canCreateElement(qualifierId: try a.int(0)))
        case .canCreateAttribute: return .bool(rules.canCreateAttribute())
        case .elementsDeleteStatusList: return c.encodeDeleteStatusList(rules.elementsDeleteStatusList(try a.ints(0)))
        case .canUpdateStream:
            let p = try a.string(0)
            return .bool(rules.canUpdateStream(path: s.guarded?.transformStreamPath(p) ?? p))
        case .canCreateScript: return .bool(rules.canCreateScript())

        // MARK: log
        case .getLogEvents:
            s.log?.applyEventAnyway()
            return .array(changeLog.events(limit: min(try a.int(0), 100_000)).map(c.encodeLogEvent))
        case .getLogEventsWithParams:
            s.log?.applyEventAnyway()
            let keys = try a.strings(0)
            let values = try a.array(1).map { $0.intValue }
            return .array(changeLog.events(keys: keys, values: values, limit: min(try a.int(2), 100_000)).map(c.encodeLogEvent))

        // MARK: extensions
        case .callExtension:
            let name = try a.string(0)
            guard let handler = extensionHandler(named: name), let user = s.user else {
                throw RamusNetError.unsupported("server function \(name)")
            }
            let ctx = ServerCallContext(sessionId: s.id, user: user, engine: e, journal: se.journal, accessRules: rules, coder: c)
            return try handler(ctx, try a.array(1))

        default:
            throw RamusNetError.unsupported(method.rawValue)
        }
    }

    /// Session/admin calls that don't touch the model (run off the model queue; the user store
    /// is thread-safe and password hashing is slow).
    func executeAccountCall(_ method: RemoteMethod, _ a: ArgReader, session s: ServerSession) throws -> WireValue {
        let c = a.coder
        guard let login = s.login, let me = userStore.user(login: login) else { throw RamusNetError.notAuthenticated }
        if method.level == .admin && !me.isAdmin { throw RamusNetError.adminRequired }
        switch method {
        case .isAdmin: return .bool(me.isAdmin)
        case .me: return c.encodeUser(me)
        case .changePassword:
            try userStore.changePassword(login: login, oldPassword: try a.string(0), newPassword: try a.string(1))
            return .null
        case .getUsers: return .array(userStore.allUsers().map(c.encodeUser))
        case .getUser: return userStore.user(login: try a.string(0)).map(c.encodeUser) ?? .null
        case .createUser: try userStore.createUser(try a.user(0), password: try a.string(1)); return .null
        case .updateUser: try userStore.updateUser(try a.user(0), password: try a.optString(1)); return .null
        case .deleteUser:
            let l = try a.string(0)
            guard l != login else { throw RamusNetError.invalidArgument("You can not delete yourself") }
            try userStore.deleteUser(login: l)
            return .null
        case .getGroups: return .array(userStore.allGroups().map(c.encodeGroup))
        case .getGroup: return userStore.group(named: try a.string(0)).map(c.encodeGroup) ?? .null
        case .createGroup: try userStore.createGroup(try a.group(0)); return .null
        case .updateGroup: try userStore.updateGroup(try a.group(0)); return .null
        case .deleteGroup: try userStore.deleteGroup(named: try a.string(0)); return .null
        case .getSessions: return .array(sessionInfos().map(c.encodeSessionInfo))
        default: throw RamusNetError.unsupported(method.rawValue)
        }
    }
}

let accountMethods: Set<RemoteMethod> = [
    .isAdmin, .me, .changePassword, .getUsers, .getUser, .createUser, .updateUser, .deleteUser,
    .getGroups, .getGroup, .createGroup, .updateGroup, .deleteGroup, .getSessions,
]
