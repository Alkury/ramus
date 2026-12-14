// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.prefrence.{Options,
// OptionsDirectoryGetter} (application-level options in `<prefs>/options.conf` and
// `<prefs>/visuals/<name>.conf`).

import Foundation

/// Storage of application-level options (Java `Options`). Values are strings, exactly as Java
/// stored them (booleans as "1"/"0", colours as `KEY.RED`... integers, fonts as
/// `KEY.font.name/style/size`). Implementations: `UserDefaultsPreferenceStore` (the app),
/// `InMemoryPreferenceStore` (tests), `JavaOptionsFileStore` (read/write the Java `options.conf`).
public protocol AppPreferenceStore: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    /// All keys (for migration/inspection).
    func allKeys() -> [String]
}

/// Typed helpers with Java `Options` semantics (a getter with default *stores* the default when
/// the key is missing, like Java did).
public extension AppPreferenceStore {
    func string(_ key: String, default def: String) -> String {
        if let v = string(forKey: key) { return v }
        set(def, forKey: key)
        return def
    }

    func integer(_ key: String) -> Int? { string(forKey: key).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } }

    func integer(_ key: String, default def: Int) -> Int {
        if let v = integer(key) { return v }
        set(String(def), forKey: key)
        return def
    }

    func setInteger(_ value: Int, forKey key: String) { set(String(value), forKey: key) }

    func double(_ key: String, default def: Double) -> Double {
        if let s = string(forKey: key), let v = Double(s) { return v }
        set(javaDoubleString(def), forKey: key)
        return def
    }

    func setDouble(_ value: Double, forKey key: String) { set(javaDoubleString(value), forKey: key) }

    /// Java `Options.getBoolean`: stored as integer, non-zero = true.
    func bool(_ key: String, default def: Bool) -> Bool { integer(key, default: def ? 1 : 0) != 0 }

    func setBool(_ value: Bool, forKey key: String) { setInteger(value ? 1 : 0, forKey: key) }

    /// Java `Options.getColor` (`.ALFA/.RED/.GREEN/.BLUE`).
    func color(_ key: String, default def: RGBAColor) -> RGBAColor {
        RGBAColor(red: integer(key + ".RED", default: def.red), green: integer(key + ".GREEN", default: def.green),
                  blue: integer(key + ".BLUE", default: def.blue), alpha: integer(key + ".ALFA", default: def.alpha))
    }

    func setColor(_ c: RGBAColor, forKey key: String) {
        setInteger(c.alpha, forKey: key + ".ALFA"); setInteger(c.red, forKey: key + ".RED")
        setInteger(c.green, forKey: key + ".GREEN"); setInteger(c.blue, forKey: key + ".BLUE")
    }

    /// Java `Options.getFont` (`.font.name/.font.style/.font.size`).
    func font(_ key: String, default def: FontSpec) -> FontSpec {
        FontSpec(name: string(key + ".font.name", default: def.name), style: integer(key + ".font.style", default: def.style),
                 size: integer(key + ".font.size", default: def.size))
    }

    func setFont(_ f: FontSpec, forKey key: String) {
        set(f.name, forKey: key + ".font.name"); setInteger(f.style, forKey: key + ".font.style"); setInteger(f.size, forKey: key + ".font.size")
    }
}

/// Java `Double.toString` for the values Ramus stored (zoom factors, paper sizes).
func javaDoubleString(_ d: Double) -> String {
    if d == d.rounded() && abs(d) < 1e7 { return String(format: "%.1f", d) }
    return String(d)
}

/// An sRGB colour as Java `Color` stored it (0...255).
public struct RGBAColor: Equatable, Hashable, Sendable {
    public var red, green, blue, alpha: Int
    public init(red: Int, green: Int, blue: Int, alpha: Int = 255) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
    public static let white = RGBAColor(red: 255, green: 255, blue: 255)
    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
}

/// A Java AWT font spec (style: 0 plain, 1 bold, 2 italic, 3 bold+italic).
public struct FontSpec: Equatable, Hashable, Sendable {
    public var name: String
    public var style: Int
    public var size: Int
    public init(name: String, style: Int, size: Int) {
        self.name = name; self.style = style; self.size = size
    }
}

/// `UserDefaults`-backed store; keys are prefixed (default `"Ramus."`).
public final class UserDefaultsPreferenceStore: AppPreferenceStore {
    public let defaults: UserDefaults
    public let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "Ramus.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func string(forKey key: String) -> String? { defaults.string(forKey: prefix + key) }

    public func set(_ value: String?, forKey key: String) {
        if let v = value { defaults.set(v, forKey: prefix + key) } else { defaults.removeObject(forKey: prefix + key) }
    }

    public func allKeys() -> [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.sorted()
    }

    /// Imports a legacy Java `options.conf` (keys not yet present only).
    public func importJavaOptions(from url: URL) {
        for (k, v) in JavaProperties.load(contentsOf: url) where string(forKey: k) == nil { set(v, forKey: k) }
    }
}

/// In-memory store (tests, previews).
public final class InMemoryPreferenceStore: AppPreferenceStore {
    public private(set) var values: [String: String]
    public init(_ values: [String: String] = [:]) { self.values = values }
    public func string(forKey key: String) -> String? { values[key] }
    public func set(_ value: String?, forKey key: String) { values[key] = value }
    public func allKeys() -> [String] { values.keys.sorted() }
}

/// The Java options file itself (`options.conf`, Java properties format). `save()` writes it.
public final class JavaOptionsFileStore: AppPreferenceStore {
    public let url: URL
    private var values: [String: String]

    public init(url: URL) {
        self.url = url
        values = JavaProperties.load(contentsOf: url)
    }

    /// Java `OptionsDirectoryGetter` on macOS: `~/Library/Application Support/<ApplicationName>/`.
    public static func javaPreferencesDirectory(applicationName: String = "Ramus") -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(applicationName)", isDirectory: true)
    }

    public func string(forKey key: String) -> String? { values[key] }
    public func set(_ value: String?, forKey key: String) { values[key] = value }
    public func allKeys() -> [String] { values.keys.sorted() }

    /// Java `Options.save()` ("Main options configuration file").
    public func save() throws {
        try JavaProperties.store(values, to: url, comment: "Main options configuration file")
    }
}

/// A key-prefixed view of a store, standing in for Java's `visuals/<name>.conf` property sets
/// (`Options.getProperties(name)`): keys become `"<name>/<key>"`.
public final class ScopedPreferenceStore: AppPreferenceStore {
    public let base: AppPreferenceStore
    public let scope: String
    public init(base: AppPreferenceStore, scope: String) {
        self.base = base
        self.scope = scope
    }
    public func string(forKey key: String) -> String? { base.string(forKey: scope + "/" + key) }
    public func set(_ value: String?, forKey key: String) { base.set(value, forKey: scope + "/" + key) }
    public func allKeys() -> [String] {
        base.allKeys().filter { $0.hasPrefix(scope + "/") }.map { String($0.dropFirst(scope.count + 1)) }
    }
}
