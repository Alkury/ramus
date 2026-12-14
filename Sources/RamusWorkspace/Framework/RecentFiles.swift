// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: local-client com.ramussoft.local.{Runner
// (saveFileToHistory, getLastOpenedFiles, setLastOpenedFiles), FirstSwitchFrame (startup
// launcher)}, FilePlugin (LAST_FILE).

import Foundation
import Observation

/// Recently opened files, stored like Java: `LastFileCount`, `LastFile_0..n` (most recent first),
/// `LAST_FILE` and `LAST_FILE_FIRST` (last opened path).
@Observable
public final class RecentFilesModel {
    public let store: AppPreferenceStore
    /// Java kept the new file plus up to 11 earlier ones.
    public var limit = 12
    public private(set) var paths: [String] = []

    public init(store: AppPreferenceStore) {
        self.store = store
        reload()
    }

    public func reload() {
        let count = store.integer(AppOptionKeys.lastFileCount) ?? 0
        paths = (0..<max(0, count)).compactMap { store.string(forKey: AppOptionKeys.lastFilePrefix + String($0)) }
    }

    /// Existing files only (for the File > Open Recent menu).
    public var existingURLs: [URL] {
        paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Java `saveFileToHistory(file)`.
    public func noteOpened(_ url: URL) {
        let path = url.path
        var list = [path]
        var count = 0
        for p in paths {
            if count > 10 { break }
            if !list.contains(p) { list.append(p) }
            count += 1
        }
        if list.count > limit { list = Array(list.prefix(limit)) }
        write(list)
        store.set(path, forKey: AppOptionKeys.lastFile)
        store.set(path, forKey: AppOptionKeys.lastFileFirst)
    }

    public func remove(_ url: URL) { write(paths.filter { $0 != url.path }) }

    public func clear() { write([]) }

    /// Java `LAST_FILE`: initial selection of open/save panels.
    public var lastFile: URL? { store.string(forKey: AppOptionKeys.lastFile).map { URL(fileURLWithPath: $0) } }

    private func write(_ list: [String]) {
        let old = store.integer(AppOptionKeys.lastFileCount) ?? 0
        store.setInteger(list.count, forKey: AppOptionKeys.lastFileCount)
        for (i, p) in list.enumerated() { store.set(p, forKey: AppOptionKeys.lastFilePrefix + String(i)) }
        if old > list.count { for i in list.count..<old { store.set(nil, forKey: AppOptionKeys.lastFilePrefix + String(i)) } }
        paths = list
    }
}

/// The startup launcher (`File.Launcher` "{0}" = application name): radio "Action.CreateNewFile"
/// / "Action.OpenExistsFile", "File.Location" editable combo of recent files with a
/// "Action.Browse" button, check box "UseThisAsDefault" (= `DO_NOT_ASK_AGAIN_FIRST_LOAD`), OK/Cancel.
@Observable
public final class StartupLauncherModel {
    public enum Choice: Int { case openFile = 0, createNew = 1 }

    public let store: AppPreferenceStore
    public let recent: RecentFilesModel
    public var choice: Choice
    public var location: String
    public var useAsDefault: Bool

    public init(store: AppPreferenceStore) {
        self.store = store
        recent = RecentFilesModel(store: store)
        choice = Choice(rawValue: store.integer(AppOptionKeys.firstLoadType, default: Choice.createNew.rawValue)) ?? .createNew
        location = store.string(forKey: AppOptionKeys.lastFileFirst) ?? ""
        useAsDefault = store.bool(AppOptionKeys.doNotAskAgainFirstLoad, default: false)
    }

    /// Whether the launcher is shown at start (Java: unless "do not ask again").
    public static func shouldShow(store: AppPreferenceStore) -> Bool {
        !store.bool(AppOptionKeys.doNotAskAgainFirstLoad, default: false)
    }

    public func title(applicationName: String = "Ramus", language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) -> String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string("File.Launcher", language: language), [applicationName])
    }

    /// OK. Returns the file to open (nil = create a new project); throws when the chosen file is
    /// missing (`FileNotExists`).
    public func confirm() throws -> URL? {
        store.setBool(useAsDefault, forKey: AppOptionKeys.doNotAskAgainFirstLoad)
        store.setInteger(choice.rawValue, forKey: AppOptionKeys.firstLoadType)
        guard choice == .openFile else { return nil }
        let url = URL(fileURLWithPath: location)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "Ramus", code: 1, userInfo: [NSLocalizedDescriptionKey: WorkspaceStrings.string("FileNotExists")])
        }
        store.set(url.path, forKey: AppOptionKeys.lastFileFirst)
        return url
    }
}
