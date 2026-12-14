// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.standard.AutochangePlugin.

import Foundation
import RamusCore

/// Java `AutochangePlugin` ("Autochange"): adds the attributes configured in
/// `/user/qualifier/auto-add-attributes.xml` to every newly created user qualifier.
open class AutochangePlugin: AbstractPlugin {
    public static let AUTO_ADD_ATTRIBUTES = "/user/qualifier/auto-add-attributes.xml"
    public static let AUTO_ADD_ATTRIBUTE_IDS = "AUTO_ADD_ATTRIBUTE_IDS"
    public static let ATTRIBUTE_FOR_NAME = "ATTRIBUTE_FOR_NAME"

    private var listener: QualifierAdapter?

    open override var name: String { "Autochange" }

    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        let l = QualifierAdapter(qualifierCreated: { [unowned engine] event in
            if event.isJournaled { return }
            if StandardAttributesPlugin.isDisableAutoupdate(engine) { return }
            guard let qualifier = event.newQualifier, !qualifier.isSystem else { return }
            let ps = engine.properties(path: AutochangePlugin.AUTO_ADD_ATTRIBUTES)
            let ids = ps[AutochangePlugin.AUTO_ADD_ATTRIBUTE_IDS] ?? ""
            let attributeForName = ps[AutochangePlugin.ATTRIBUTE_FOR_NAME]
            var added = false
            // Java StringTokenizer(ids, " ,").
            for s in ids.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init) {
                guard let id = Int(s) else { continue } // Java: NumberFormatException
                if let attr = engine.attribute(withId: id) {
                    added = true
                    qualifier.attributes.append(attr)
                    if s == attributeForName {
                        qualifier.attributeForName = attr.id
                    }
                }
            }
            if added {
                engine.updateQualifier(qualifier)
            }
        })
        listener = l
        engine.addQualifierListener(l)
    }
}
