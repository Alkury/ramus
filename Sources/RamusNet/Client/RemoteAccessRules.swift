// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: the `AccessRules` proxy of com.ramussoft.client.TcpLightClient (`createDeligate`)
// and com.ramussoft.client.RMIClientAccessRules (every check is a server call).

import Foundation
import RamusCore

/// `AccessRules` evaluated by the server for the logged-in user. Answers are cached briefly
/// (the UI asks the same question per table cell); the cache is cleared whenever engine
/// events arrive and after `ttl` seconds. On failure the answer is `false` (deny).
public final class RemoteAccessRules: AccessRules {
    public let engine: RemoteEngine
    public var ttl: TimeInterval = 5
    private let lock = NSLock()
    private var cache: [String: (value: WireValue, time: Date)] = [:]

    public init(engine: RemoteEngine) {
        self.engine = engine
    }

    public func invalidate() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }

    private func ask(_ m: RemoteMethod, _ args: [WireValue]) -> WireValue? {
        let key = m.rawValue + "|" + args.map(\.description).joined(separator: ",")
        lock.lock()
        if let c = cache[key], Date().timeIntervalSince(c.time) < ttl { lock.unlock(); return c.value }
        lock.unlock()
        do {
            let v = try engine.invoke(m, args)
            lock.lock(); cache[key] = (v, Date()); lock.unlock()
            return v
        } catch {
            engine.report(error, m.rawValue)
            return nil
        }
    }

    private func check(_ m: RemoteMethod, _ args: [WireValue] = []) -> Bool { ask(m, args)?.boolValue ?? false }

    public func canReadQualifier(_ qualifierId: Int) -> Bool { check(.canReadQualifier, [.int(qualifierId)]) }
    public func canReadElement(_ elementId: Int) -> Bool { check(.canReadElement, [.int(elementId)]) }
    public func canReadElement(_ elementId: Int, attributeId: Int) -> Bool {
        check(.canReadElementAttribute, [.int(elementId), .int(attributeId)])
    }
    public func canReadAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        check(.canReadAttribute, [.int(qualifierId), .int(attributeId)])
    }
    public func canUpdateQualifier(_ qualifierId: Int) -> Bool { check(.canUpdateQualifier, [.int(qualifierId)]) }
    public func canUpdateElement(_ elementId: Int, attributeId: Int) -> Bool {
        check(.canUpdateElement, [.int(elementId), .int(attributeId)])
    }
    public func canUpdateAttribute(_ attributeId: Int) -> Bool { check(.canUpdateAttribute, [.int(attributeId)]) }
    public func canUpdateAttribute(qualifierId: Int, attributeId: Int) -> Bool {
        check(.canUpdateQualifierAttribute, [.int(qualifierId), .int(attributeId)])
    }
    public func canDeleteQualifier(_ qualifierId: Int) -> Bool { check(.canDeleteQualifier, [.int(qualifierId)]) }
    public func canDeleteElements(_ elementIds: [Int]) -> Bool { check(.canDeleteElements, [.array(elementIds.map { .int($0) })]) }
    public func canDeleteAttribute(_ attributeId: Int) -> Bool { check(.canDeleteAttribute, [.int(attributeId)]) }
    public func canCreateQualifier() -> Bool { check(.canCreateQualifier) }
    public func canCreateElement(qualifierId: Int) -> Bool { check(.canCreateElement, [.int(qualifierId)]) }
    public func canCreateAttribute() -> Bool { check(.canCreateAttribute) }
    public func elementsDeleteStatusList(_ elementIds: [Int]) -> DeleteStatusList {
        guard let w = ask(.elementsDeleteStatusList, [.array(elementIds.map { .int($0) })]),
              let l = try? engine.coder.decodeDeleteStatusList(w) else { return DeleteStatusList(alwaysDenied: true) }
        return l
    }
    public func canUpdateStream(path: String) -> Bool { check(.canUpdateStream, [.string(path)]) }
    public func canCreateScript() -> Bool { check(.canCreateScript) }
}
