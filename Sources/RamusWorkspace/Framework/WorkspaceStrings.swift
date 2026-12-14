// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.GlobalResourcesManager,
// com.ramussoft.pb.master.Factory, java.text.MessageFormat (the subset Ramus used).

import Foundation

/// UI language of the workspace (Java shipped en, ru and uk string tables).
public enum WorkspaceLanguage: String, CaseIterable, Sendable {
    case en, ru, uk

    /// Language matching `Locale.current` (falls back to English), like Java's `Locale.getDefault()`.
    public static var system: WorkspaceLanguage {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return WorkspaceLanguage(rawValue: code) ?? .en
    }

    /// Java `LANG` option values written by the File preferences page (`Lang("en","en_GB")` ...).
    public var javaLangOption: String {
        switch self {
        case .en: return "en"
        case .ru: return "ru"
        case .uk: return "uk"
        }
    }

    /// Locale used for collation (attribute type list sort) and default formats.
    public var locale: Locale {
        switch self {
        case .en: return Locale(identifier: "en_US")
        case .ru: return Locale(identifier: "ru_RU")
        case .uk: return Locale(identifier: "uk_UA")
        }
    }
}

/// The string tables converted from the Java `.properties` files. Keys are the Java keys.
public enum WorkspaceStrings {
    /// Which Java bundle a key comes from.
    public enum Table: Sendable {
        /// `com/ramussoft/gui/global*.properties` (GlobalResourcesManager).
        case global
        /// `com/ramussoft/gui/spell/languages*.properties` (dictionary display names).
        case languages
        /// `com/dsoft/pb/master/local*.properties` + used `clasificators` keys (new-project wizard).
        case wizard
    }

    /// Default language used when callers don't pass one.
    nonisolated(unsafe) public static var defaultLanguage: WorkspaceLanguage = .system

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: [String: String]] = [:]

    private static func source(_ table: Table, _ language: WorkspaceLanguage) -> String {
        switch (table, language) {
        case (.global, .en): return WorkspaceStringData.global_en
        case (.global, .ru): return WorkspaceStringData.global_ru
        case (.global, .uk): return WorkspaceStringData.global_uk
        case (.languages, .en): return WorkspaceStringData.languages_en
        case (.languages, .ru): return WorkspaceStringData.languages_ru
        case (.languages, .uk): return WorkspaceStringData.languages_uk
        case (.wizard, .en): return WorkspaceStringData.wizard_en
        case (.wizard, .ru): return WorkspaceStringData.wizard_ru
        case (.wizard, .uk): return WorkspaceStringData.wizard_uk
        }
    }

    /// All entries of one table in one language.
    public static func table(_ table: Table, language: WorkspaceLanguage) -> [String: String] {
        let key = "\(table)-\(language.rawValue)"
        lock.lock(); defer { lock.unlock() }
        if let t = cache[key] { return t }
        let t = JavaProperties.parse(source(table, language))
        cache[key] = t
        return t
    }

    /// Looks a key up (Java `ResourceBundle` semantics: language table, then the base English table).
    /// Returns nil when the key is unknown.
    public static func lookup(_ key: String, language: WorkspaceLanguage? = nil, table: Table = .global) -> String? {
        let lang = language ?? defaultLanguage
        if let s = self.table(table, language: lang)[key] { return s }
        if lang != .en, let s = self.table(table, language: .en)[key] { return s }
        return nil
    }

    /// Java `GlobalResourcesManager.getString(key)`: the localised string, or the key itself when
    /// missing (Java returned the key for unknown entries via `AbstractViewPlugin.getString` callers).
    /// Searches `table` first, then the other tables.
    public static func string(_ key: String, language: WorkspaceLanguage? = nil, table: Table = .global) -> String {
        if let s = lookup(key, language: language, table: table) { return s }
        for t in [Table.global, .wizard, .languages] where t != table {
            if let s = lookup(key, language: language, table: t) { return s }
        }
        return key
    }

    /// `MessageFormat.format(getString(key), args...)`.
    public static func format(_ key: String, _ args: Any..., language: WorkspaceLanguage? = nil) -> String {
        messageFormat(string(key, language: language), args)
    }

    /// Minimal `java.text.MessageFormat`: `{n}` placeholders, `''` and `'...'` quoting.
    public static func messageFormat(_ pattern: String, _ args: [Any]) -> String {
        var out = ""
        let chars = Array(pattern)
        var i = 0
        var quoted = false
        while i < chars.count {
            let c = chars[i]
            if c == "'" {
                if i + 1 < chars.count && chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                quoted.toggle(); i += 1; continue
            }
            if !quoted && c == "{", let close = chars[i...].firstIndex(of: "}") {
                let inner = String(chars[(i + 1)..<close])
                let indexPart = inner.split(separator: ",").first.map(String.init) ?? inner
                if let n = Int(indexPart.trimmingCharacters(in: .whitespaces)) {
                    out += n < args.count ? String(describing: args[n]) : "{\(inner)}"
                    i = close + 1
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    /// Localised attribute type name: key `AttributeType.<Plugin>.<Type>` (e.g. `AttributeType.Core.Text`).
    public static func attributeTypeName(_ typeDescription: String, language: WorkspaceLanguage? = nil) -> String {
        string("AttributeType." + typeDescription, language: language)
    }
}
