// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.{Metadata, *Exception}.

import Foundation

/// Java `Metadata`: application constants. Java read overrides from system properties
/// (`user.ramus.application.name`, ...); Swift reads the same keys from `UserDefaults`
/// (so `-user.ramus.application.name Foo` on the command line works) or the environment.
public enum Metadata {
    private static let applicationNameDefault = "Ramus"
    private static let applicationVersionDefault = "2.0.2"
    private static let filePreferredMinimumVersionDefault = "2.0"
    private static let fileOpenMinimumVersionDefault = "2.0"

    public static let debug = true
    public static let corporate = true
    public static let educational = false
    public static let demo = !educational && !corporate
    public static let client = false
    public static let localVersionDisable = false
    public static var demoRegistered = !demo
    public static var registeredFor: String?
    public static var hideSplash = false

    static func override(_ key: String) -> String? {
        UserDefaults.standard.string(forKey: key) ?? ProcessInfo.processInfo.environment[key]
    }

    /// Java `getApplicationName()`.
    public static var applicationName: String {
        var n = override("user.ramus.application.name") ?? applicationNameDefault
        if educational { n += " Educational" }
        return n
    }

    /// Java `getApplicationVersion()`.
    public static var applicationVersion: String {
        override("user.ramus.application.version") ?? applicationVersionDefault
    }

    /// Java `getFileOpenMinimumVersion()`.
    public static var fileOpenMinimumVersion: String {
        override("user.ramus.file.version") ?? fileOpenMinimumVersionDefault
    }

    /// Java `getFilePreferedMinimumVersion()`.
    public static var filePreferredMinimumVersion: String { filePreferredMinimumVersionDefault }
}

// MARK: - Errors (Java exceptions)

/// Java `QualifierNotExistsException` (a RuntimeException).
public struct QualifierNotExistsError: LocalizedError, Hashable {
    public let id: Int
    public init(id: Int) { self.id = id }
    public var errorDescription: String? { "Qualifier with \(id) id not exists" }
}

/// Java `ElementNotExistsException` (a RuntimeException).
public struct ElementNotExistsError: LocalizedError, Hashable {
    public let id: Int
    public init(id: Int) { self.id = id }
    public var errorDescription: String? { "Element with \(id) id not exists" }
}

/// Java `FileVersionException` (checked) — thrown when a file needs a plugin/version we lack.
public struct FileVersionError: LocalizedError, Hashable {
    public let message: String
    public init(_ message: String) { self.message = message }
    /// Java `FileVersionException(String[] names, String[] filePlugins, String plugin)`.
    public init(missingPlugin plugin: String) {
        self.message = "File plugin not registered: \"\(plugin)\" Please use other version of the application."
    }
    public var errorDescription: String? { message }
}

/// Java `core.impl.FileMinimumVersionException`.
public struct FileMinimumVersionError: LocalizedError, Hashable {
    public let requiredVersion: String
    public init(requiredVersion: String) { self.requiredVersion = requiredVersion }
    public var errorDescription: String? { "File requires application version \(requiredVersion) or newer" }
}

/// Generic wrapper for Java `RuntimeException`s that cross API boundaries
/// (e.g. "Listener not found", "Branch 0 can not be deleted").
public struct RamusRuntimeError: LocalizedError, Hashable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
