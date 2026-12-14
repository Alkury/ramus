// Part of Ramus for macOS, GPL-3.0.
// Multi-user mode: connect to a Ramus server, administer users, groups and catalog rights, read the
// change log, change one's password, and share a model from this Mac (embedded light server).

import AppKit
import RamusAgent
import RamusCore
import RamusDesign
import RamusNet
import SwiftUI

// MARK: - Connect

struct ConnectSheet: View {
    let onConnected: (RamusClient) -> Void
    @AppStorage("Ramus.server.host") private var host = "localhost"
    @AppStorage("Ramus.server.port") private var port = Int(RamusProtocol.defaultPort)
    @AppStorage("Ramus.server.login") private var login = "admin"
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RamusTheme.Space.m) {
                Image(systemName: "network").font(.title).foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text("Connect to Server").font(.headline)
                    Text("Work on a shared model together with your team.").foregroundStyle(.secondary)
                }
            }
            .padding(RamusTheme.Space.xl)
            Form {
                TextField("Server", text: $host)
                TextField("Port", value: $port, format: .number.grouping(.never))
                TextField("Login", text: $login)
                SecureField("Password", text: $password)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .disabled(busy)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect") { connect() }.keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
                    .disabled(busy || host.isEmpty || login.isEmpty)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 440)
    }

    func connect() {
        busy = true
        error = nil
        let options = RamusClient.Options(host: host, port: UInt16(clamping: port))
        let (l, p) = (login, password)
        Task.detached {
            do {
                RamusRuntime.registerAll()
                let client = try RamusClient.connect(options, login: l, password: p,
                                                     pluginFactory: PluginFactory(providers: PluginRegistry.providers))
                await MainActor.run { busy = false; onConnected(client); dismiss() }
            } catch {
                let text = (error as? RamusNetError).map { String(describing: $0) } ?? error.localizedDescription
                await MainActor.run { busy = false; self.error = text }
            }
        }
    }
}

// MARK: - Users and rights

struct UsersSheet: View {
    let client: RamusClient
    let catalogs: [Qualifier]
    @State private var users: [RamusUser] = []
    @State private var groups: [RamusGroup] = []
    @State private var changes = UserAdminChanges()
    @State private var selectedUser: String?
    @State private var selectedGroup: String?
    @State private var editingUser: EditUser?
    @State private var newGroupName = ""
    @State private var askGroup = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    struct EditUser: Identifiable {
        var user: RamusUser
        var password = ""
        let isNew: Bool
        var id: String { user.login + (isNew ? "+" : "") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                VStack(alignment: .leading, spacing: 0) {
                    header("Users") {
                        Button { editingUser = EditUser(user: RamusUser(login: "", name: ""), isNew: true) } label: { Label("Add User", ramus: .addUser) }
                        Button { if let u = users.first(where: { $0.login == selectedUser }) { editingUser = EditUser(user: u, isNew: false) } } label: {
                            Label("Edit User", ramus: .editUser)
                        }
                        .disabled(selectedUser == nil)
                        Button(role: .destructive) { deleteUser() } label: { Label("Delete User", ramus: .deleteUser) }
                            .disabled(selectedUser == nil || selectedUser == "admin")
                    }
                    List(users, id: \.login, selection: $selectedUser) { u in
                        VStack(alignment: .leading) {
                            Text(u.name.isEmpty ? u.login : u.name)
                            Text(u.login).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minWidth: 220)

                VStack(alignment: .leading, spacing: 0) {
                    header("Groups") {
                        Button { askGroup = true } label: { Label("Add Group", ramus: .addGroup) }
                        Button(role: .destructive) { deleteGroup() } label: { Label("Delete Group", ramus: .deleteGroup) }
                            .disabled(selectedGroup == nil || selectedGroup == RamusGroup.adminGroupName)
                    }
                    List(groups, id: \.name, selection: $selectedGroup) { g in
                        HStack {
                            if let u = selectedUserBinding {
                                Toggle("", isOn: Binding(get: { u.wrappedValue.groups.contains(g.name) },
                                                         set: { on in toggleMembership(g.name, on) })).labelsHidden()
                            }
                            Text(g.name)
                        }
                    }
                }
                .frame(minWidth: 200)

                VStack(alignment: .leading, spacing: 0) {
                    header("Catalog rights") {}
                    if let gi = groups.firstIndex(where: { $0.name == selectedGroup }) {
                        List(catalogs, id: \.id) { q in
                            Toggle(q.name, isOn: Binding(get: { groups[gi].qualifierIds.contains(q.id) },
                                                         set: { on in setRight(gi, q.id, on) }))
                        }
                    } else {
                        ContentUnavailableView("Select a Group", systemImage: "person.2",
                                               description: Text("Members of a group may edit the catalogs checked here."))
                    }
                }
                .frame(minWidth: 240)
            }
            if let error { Text(error).foregroundStyle(.red).padding(.horizontal) }
            HStack {
                Text("Changes are applied when you click Save.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 820, height: 520)
        .task { load() }
        .sheet(item: $editingUser) { e in UserEditSheet(edit: e) { saved in apply(saved) } }
        .alert("New Group", isPresented: $askGroup) {
            TextField("Name", text: $newGroupName)
            Button("Add") {
                let g = RamusGroup(name: newGroupName)
                if !newGroupName.isEmpty, !groups.contains(where: { $0.name == g.name }) {
                    groups.append(g); changes.groupsToSave.append(g)
                }
                newGroupName = ""
            }
            Button("Cancel", role: .cancel) { newGroupName = "" }
        }
    }

    var selectedUserBinding: Binding<RamusUser>? {
        guard let i = users.firstIndex(where: { $0.login == selectedUser }) else { return nil }
        return $users[i]
    }

    func header(_ title: LocalizedStringKey, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            buttons().labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(RamusTheme.Space.m)
    }

    func load() {
        do { users = try client.admin.users(); groups = try client.admin.groups() } catch { self.error = String(describing: error) }
    }

    func apply(_ e: EditUser) {
        if let i = users.firstIndex(where: { $0.login == e.user.login }) { users[i] = e.user } else { users.append(e.user) }
        changes.usersToSave.removeAll { $0.0.login == e.user.login }
        changes.usersToSave.append((e.user, e.password.isEmpty ? nil : e.password))
        selectedUser = e.user.login
    }

    func toggleMembership(_ group: String, _ on: Bool) {
        guard let i = users.firstIndex(where: { $0.login == selectedUser }) else { return }
        if on { if !users[i].groups.contains(group) { users[i].groups.append(group) } } else { users[i].groups.removeAll { $0 == group } }
        changes.usersToSave.removeAll { $0.0.login == users[i].login }
        changes.usersToSave.append((users[i], nil))
    }

    func setRight(_ gi: Int, _ qid: Int, _ on: Bool) {
        if on { if !groups[gi].qualifierIds.contains(qid) { groups[gi].qualifierIds.append(qid) } } else { groups[gi].qualifierIds.removeAll { $0 == qid } }
        changes.groupsToSave.removeAll { $0.name == groups[gi].name }
        changes.groupsToSave.append(groups[gi])
    }

    func deleteUser() {
        guard let l = selectedUser else { return }
        users.removeAll { $0.login == l }
        changes.usersToSave.removeAll { $0.0.login == l }
        changes.usersToDelete.append(l)
        selectedUser = nil
    }

    func deleteGroup() {
        guard let g = selectedGroup else { return }
        groups.removeAll { $0.name == g }
        changes.groupsToSave.removeAll { $0.name == g }
        changes.groupsToDelete.append(g)
        selectedGroup = nil
    }

    func save() {
        do { try client.admin.apply(changes); dismiss() } catch { self.error = String(describing: error) }
    }
}

struct UserEditSheet: View {
    @State var edit: UsersSheet.EditUser
    let onSave: (UsersSheet.EditUser) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Login", text: $edit.user.login).disabled(!edit.isNew)
                TextField("Name", text: $edit.user.name)
                SecureField(edit.isNew ? "Password" : "New password (leave empty to keep)", text: $edit.password)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("OK") { onSave(edit); dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
                    .disabled(edit.user.login.isEmpty || (edit.isNew && edit.password.isEmpty))
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 400)
    }
}

// MARK: - Change log and password

extension ServerLogEvent: Identifiable {}

struct ChangeLogSheet: View {
    let client: RamusClient
    @State private var events: [ServerLogEvent] = []
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Table(events) {
                TableColumn("Time") { e in Text(e.time.formatted(date: .abbreviated, time: .standard)) }.width(170)
                TableColumn("User") { e in Text(e.user ?? "") }.width(100)
                TableColumn("Change") { e in
                    Text(e.changeType == ServerLogEvent.dataCreated ? "Created" : e.changeType == ServerLogEvent.dataRemoved ? "Removed" : "Changed")
                }
                .width(80)
                TableColumn("Old value") { e in Text(e.oldValue ?? "").foregroundStyle(.secondary) }
                TableColumn("New value") { e in Text(e.newValue ?? "") }
            }
            if let error { Text(error).foregroundStyle(.red).padding() }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }.padding(RamusTheme.Space.l)
        }
        .frame(width: 820, height: 480)
        .task {
            do { events = try client.admin.logEvents(limit: 750) } catch { self.error = String(describing: error) }
        }
    }
}

struct ChangePasswordSheet: View {
    let client: RamusClient
    @State private var old = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                SecureField("Current password", text: $old)
                SecureField("New password", text: $new)
                SecureField("Confirm new password", text: $confirm)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Change") {
                    guard new == confirm else { error = String(localized: "The new passwords do not match."); return }
                    do { try client.admin.changePassword(old: old, new: new); dismiss() } catch { self.error = String(describing: error) }
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent).disabled(new.isEmpty)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 400)
    }
}

// MARK: - Share from this Mac (light server)

@MainActor
@Observable
final class LocalServerController {
    static let shared = LocalServerController()
    var preferences = LightServerPreferences.load() ?? LightServerPreferences(baseDirectory: LightServerPreferences.defaultBaseDirectory.path)
    private(set) var status: RamusLightServer.Status = .stopped
    private(set) var adminPassword: String?
    @ObservationIgnored private var server: RamusLightServer?

    func start() {
        try? preferences.save()
        RamusRuntime.registerAll()
        let s = RamusLightServer(preferences: preferences)
        s.onStatusChange = { [weak self] st in DispatchQueue.main.async { MainActor.assumeIsolated { self?.status = st } } }
        do {
            try s.start()
            server = s
            adminPassword = s.generatedAdminPassword
            status = s.status
        } catch {
            status = .failed(String(describing: error))
        }
    }

    func stop() {
        server?.stop()
        server = nil
        status = .stopped
    }
}

struct ShareModelSheet: View {
    @Bindable var controller = LocalServerController.shared
    @Environment(\.dismiss) private var dismiss

    var running: Bool { if case .running = controller.status { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RamusTheme.Space.m) {
                Image(systemName: running ? "dot.radiowaves.left.and.right" : "server.rack").font(.title).foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text("Share a Model from This Mac").font(.headline)
                    Text(statusText).foregroundStyle(.secondary)
                }
            }
            .padding(RamusTheme.Space.xl)
            Form {
                Section("Model") {
                    LabeledContent("Folder") {
                        HStack {
                            Text(controller.preferences.baseDirectory).lineLimit(1).truncationMode(.middle)
                            Button("Choose…") {
                                let p = NSOpenPanel()
                                p.canChooseDirectories = true; p.canChooseFiles = false
                                if p.runModal() == .OK, let u = p.url { controller.preferences.baseDirectory = u.path }
                            }
                        }
                    }
                    TextField("Model file", text: $controller.preferences.modelFileName)
                }
                Section("Network") {
                    TextField("Port", value: $controller.preferences.port, format: .number.grouping(.never))
                    Toggle("Allow undo and redo", isOn: $controller.preferences.canUndoRedo)
                    Toggle("Start when Ramus opens", isOn: $controller.preferences.autostart)
                }
                if let pw = controller.adminPassword {
                    Section("First sign-in") {
                        LabeledContent("Login", value: "admin")
                        LabeledContent("Password") { Text(pw).font(RamusTheme.Typography.code).textSelection(.enabled) }
                        Text("Shown once. Sign in and change it in Server ▸ Change Password.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(running)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                if running {
                    Button("Stop Sharing", role: .destructive) { controller.stop() }
                } else {
                    Button("Start Sharing") { controller.start() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                }
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 500)
    }

    var statusText: String {
        switch controller.status {
        case .stopped: String(localized: "Not shared")
        case .running(let p, _): String(localized: "Shared on port \(Int(p)) — others connect with Server ▸ Connect")
        case .failed(let m): m
        }
    }
}

/// End-to-end check of the multi-user path without a window (used from the command line).
public enum ServerSmoke {
    @MainActor public static func run(model: URL) throws -> [String] {
        RamusRuntime.registerAll()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-server-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.copyItem(at: model, to: dir.appendingPathComponent("model.rsf"))
        var prefs = LightServerPreferences(baseDirectory: dir.path)
        prefs.port = 0
        prefs.host = "127.0.0.1"
        let server = RamusLightServer(preferences: prefs)
        server.passwordIterations = 1000
        try server.start()
        defer { server.stop() }
        guard case .running(let port, _) = server.status, let pw = server.generatedAdminPassword else {
            throw AgentError("server did not start: \(server.status)")
        }
        var options = RamusClient.Options(host: "127.0.0.1", port: port)
        let client = try RamusClient.connect(options, login: "admin", password: pw, pluginFactory: PluginFactory(providers: PluginRegistry.providers))
        let s = DocumentSession()
        s.connect(client)
        var out = ["connected to port \(port) as admin; window title: \(s.model.documentTitle)"]
        out.append("models: \(s.model.tree[.models]?.map(\.title) ?? [])")
        out.append("classifiers: \(s.model.tree[.classifiers]?.count ?? 0), reports: \(s.model.tree[.reports]?.count ?? 0)")
        out.append("active diagram: \(s.model.activeDiagram?.sheet.node ?? "-") editor boxes: \(s.editorHost.editor?.renderModel.boxes.count ?? -1)")
        out.append("users: \(try client.admin.users().map(\.login))")
        s.closeDocument()
        return out
    }
}

/// Headless check of sidebar → "Decompose" navigation on a real model.
public enum NavigationSmoke {
    @MainActor public static func run(model url: URL, node code: String) throws -> [String] {
        RamusRuntime.registerAll()
        let s = DocumentSession()
        try s.open(url)
        defer { s.closeDocument() }
        func find(_ nodes: [TreeNode]) -> TreeNode? {
            for n in nodes { if n.number == code { return n }; if let c = find(n.children ?? []) { return c } }
            return nil
        }
        guard let n = find(s.model.tree[.models] ?? []) else { return ["no node \(code)"] }
        var out: [String] = []
        s.model.selectedNode = n.id
        s.model.onOpenNode(n.id)
        let e = s.editorHost.editor
        out.append("after sidebar pick: diagram \(e.map { $0.function.name } ?? "-"), selected boxes \(e?.selection.functionIds ?? [])")
        s.model.onGoToChild()
        let e2 = s.editorHost.editor
        out.append("after Decompose: diagram \(e2.map { $0.function.name } ?? "-"), active tab \(s.model.activeDiagramID ?? "-"), decompose sheet for \(s.editorHost.decomposeFunctionId.map(String.init) ?? "none"), hint: \(s.editorHost.message ?? "-")")
        return out
    }
}
