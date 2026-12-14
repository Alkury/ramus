// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Replaces the ServiceLoader / hard-coded suit registration of
// core-simple-attributes and data-framework-common (MemoryDatabase.loadSuits).

import Foundation
import RamusCore

/// Module entry point of RamusAttributes.
public enum RamusAttributes {
    /// Registers `SimpleAttributePluginSuit` with `PluginRegistry`. Call it once at start-up
    /// **before** any other module registers its providers: Java always put this suit first
    /// (`MemoryDatabase.loadSuits`), and plugin initialization order follows registration order.
    /// RamusEval should set `SimpleAttributePluginSuit.functionPluginFactory` /
    /// `evalPluginFactory` before engines are created. Idempotent.
    public static func registerPlugins() {
        PluginRegistry.register(SimpleAttributePluginSuit())
    }
}
