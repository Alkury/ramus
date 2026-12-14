// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.idef0.NDataPluginFactory (the dynamic proxy
// becomes the explicit class `ModelDataPlugin`).

import Foundation
import RamusCore

/// Java `NDataPluginFactory`'s proxy: the `DataPlugin` of one IDEF0 model (one qualifier). Forwards
/// to the shared `NDataPlugin`, overriding the model-specific calls exactly like the Java proxy.
public final class ModelDataPlugin: DataPlugin {
    public private(set) var nDataPlugin: NDataPlugin
    /// Java `baseFunction` (the model qualifier).
    public private(set) var baseFunctionQualifierStorage: Qualifier
    private var rowBaseFunction: NFunction?
    private var qualifierListener: QualifierAdapter?

    init(engine: Engine, baseFunction: Qualifier, dataPlugin: NDataPlugin) {
        self.nDataPlugin = dataPlugin
        self.baseFunctionQualifierStorage = baseFunction
        let l = QualifierAdapter(qualifierUpdated: { [weak self] e in
            guard let self = self, let q = e.newQualifier, q == self.baseFunctionQualifierStorage else { return }
            self.baseFunctionQualifierStorage = q
        })
        qualifierListener = l
        engine.addQualifierListener(l)
    }

    public var engine: Engine { nDataPlugin.engine }
    public var accessRules: AccessRules { nDataPlugin.accessRules }
    public var baseStream: NStream { nDataPlugin.baseStream }

    /// Java proxy `getBaseFunction()`: the model root function (context diagram "A-0").
    public var baseFunction: NFunction? {
        if rowBaseFunction == nil { rowBaseFunction = nDataPlugin.baseFunction(ofModel: baseFunctionQualifierStorage.id) }
        return rowBaseFunction
    }

    /// Java proxy `getBaseFunctionQualifier()`: the model qualifier.
    public var baseFunctionQualifier: Qualifier? { baseFunctionQualifierStorage }

    /// Java proxy `isReadOnly()`.
    public var isReadOnly: Bool { !accessRules.canUpdateQualifier(baseFunctionQualifierStorage.id) }

    /// Java proxy `createRow(Row, boolean)`: under a function creates a child function (with
    /// default look and the parent's decomposition type), otherwise delegates.
    public func createRow(parent: AbstractRow?, element: Bool) -> AbstractRow? {
        if let parent = parent as? NFunction {
            guard let set = nDataPlugin.rowSet(baseFunctionQualifierStorage.id),
                  let row = set.createRow(parent: parent) as? NFunction else { return nil }
            row.setDefaultValues()
            row.decompositionType = parent.decompositionType
            return row
        }
        return nDataPlugin.createRow(parent: parent, element: element)
    }

    /// Java proxy `createFunction(Function, int type)`: new child box of `parent`'s diagram.
    public func createFunction(parent: NFunction, type: Int) -> NFunction? {
        guard let set = nDataPlugin.rowSet(baseFunctionQualifierStorage.id) else { return nil }
        let engine = self.engine
        let row = set.createRow(parent: parent, created: { element in
            if let a = IDEF0Plugin.functionTypeAttribute(engine) {
                engine.setAttributeValue(element: element, attribute: a, value: type)
            }
        }) as? NFunction
        row?.setDefaultValues()
        row?.decompositionType = parent.decompositionType
        return row
    }

    /// Java proxy `getChilds(null, false)` / `getRecChilds(null, false)`: prepend the model root and
    /// the base stream.
    public func childs(of parent: AbstractRow?, element: Bool) -> [AbstractRow] {
        var v = nDataPlugin.childs(of: parent, element: element)
        if parent == nil && !element {
            v.insert(baseStream, at: 0)
            if let b = baseFunction { v.insert(b, at: 0) }
        }
        return v
    }

    public func recChilds(of parent: AbstractRow?, element: Bool) -> [AbstractRow] {
        var v = nDataPlugin.recChilds(of: parent, element: element)
        if parent == nil && !element {
            v.insert(baseStream, at: 0)
            if let b = baseFunction { v.insert(b, at: 0) }
        }
        return v
    }

    /// Java proxy `getProjectOptions()/setProjectOptions()` (stored on the model root).
    public var projectOptions: ProjectOptions? {
        get {
            guard let a = IDEF0Plugin.projectPreferencesAttribute(engine) else { return nil }
            return baseFunction?.attributeValue(a) as? ProjectOptions
        }
        set {
            guard let a = IDEF0Plugin.projectPreferencesAttribute(engine) else { return }
            baseFunction?.setAttributeValue(a, newValue)
        }
    }

    /// Java `fullRefrash`: re-point to a fresh shared data plugin.
    func replace(_ dp: NDataPlugin) {
        nDataPlugin = dp
        rowBaseFunction = nil
    }
}

/// Java `NDataPluginFactory`: obtains the shared `NDataPlugin` and the per-model `ModelDataPlugin`s
/// of an engine (cached in engine plugin properties, like Java).
public enum NDataPluginFactory {
    /// Java `getDataPlugin(Qualifier, Engine, AccessRules)`: `baseFunction == nil` returns the
    /// shared `NDataPlugin`.
    public static func dataPlugin(baseFunction: Qualifier?, engine: Engine, accessRules: AccessRules?) -> DataPlugin {
        var dataPlugin = existingDataPlugin(engine)
        if dataPlugin == nil {
            let dp = NDataPlugin(engine: engine, accessRules: accessRules)
            engine.setPluginProperty(pluginName: "IDEF0", key: "DataPlugin", value: dp)
            dataPlugin = dp
        }
        guard let baseFunction = baseFunction else { return dataPlugin! }
        let key = "BaseFunction_\(baseFunction.id)"
        if let dp = engine.pluginProperty(pluginName: "IDEF0", key: key) as? ModelDataPlugin { return dp }
        let dp = ModelDataPlugin(engine: engine, baseFunction: baseFunction, dataPlugin: dataPlugin!)
        var list = (engine.pluginProperty(pluginName: "IDEF0", key: "NDataPluginFactoryList") as? [ModelDataPlugin]) ?? []
        list.append(dp)
        engine.setPluginProperty(pluginName: "IDEF0", key: "NDataPluginFactoryList", value: list)
        engine.setPluginProperty(pluginName: "IDEF0", key: key, value: dp)
        _ = dp.baseFunction
        return dp
    }

    /// Convenience: the `ModelDataPlugin` of a model qualifier.
    public static func modelDataPlugin(_ model: Qualifier, engine: Engine, accessRules: AccessRules? = nil) -> ModelDataPlugin {
        dataPlugin(baseFunction: model, engine: engine, accessRules: accessRules) as! ModelDataPlugin
    }

    /// Java `getExistingDataPlugin(Engine)`.
    public static func existingDataPlugin(_ engine: Engine) -> NDataPlugin? {
        engine.pluginProperty(pluginName: "IDEF0", key: "DataPlugin") as? NDataPlugin
    }

    /// Java `fullRefrash(GUIFramework)` without the GUI action-id check: rebuilds the shared data
    /// plugin from the engine (after undo/redo or external changes) and re-points all model plugins.
    public static func fullRefresh(_ engine: Engine) {
        guard let old = existingDataPlugin(engine) else { return }
        old.close()
        let dp = NDataPlugin(engine: engine, accessRules: old.accessRules)
        for m in (engine.pluginProperty(pluginName: "IDEF0", key: "NDataPluginFactoryList") as? [ModelDataPlugin]) ?? [] {
            m.replace(dp)
        }
        engine.setPluginProperty(pluginName: "IDEF0", key: "DataPlugin", value: dp)
    }
}
