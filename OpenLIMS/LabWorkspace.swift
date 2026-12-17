import SwiftUI
import Foundation
import Observation

// The live workspace never uses the on-device demo store.
struct LabServer: Hashable, Identifiable {
    let url: URL
    var id: String { url.absoluteString }
    var label: String { url.host ?? url.absoluteString }

    init(_ input: String) throws {
        guard var parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath.isEmpty || parts.percentEncodedPath == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true else {
            throw LabError.invalidServer
        }
        parts.scheme = "https"
        parts.host = host.lowercased()
        if parts.port == 443 { parts.port = nil }
        parts.path = ""
        guard let url = parts.url else { throw LabError.invalidServer }
        self.url = url
    }

    func endpoint(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw LabError.invalidServer
        }
        parts.path = path
        parts.queryItems = query.isEmpty ? nil : query
        guard let endpoint = parts.url else { throw LabError.invalidServer }
        return endpoint
    }
}

enum LabError: LocalizedError {
    case invalidServer, invalidResponse, invalidCredentials, sessionExpired, forbidden
    case unavailable(Int), incompatible

    var errorDescription: String? {
        switch self {
        case .invalidServer: "Enter an HTTPS server address, including its port if needed, without an API path."
        case .invalidResponse: "The server did not return an expected response."
        case .invalidCredentials: "Sign-in failed. Check your username and password."
        case .sessionExpired: "Your session expired. Sign in again."
        case .forbidden: "Your account does not have permission to access this resource."
        case .unavailable(let code): "The server returned HTTP \(code). Check the address or contact your administrator."
        case .incompatible: "This server does not support the expected OpenLIMS API."
        }
    }
}

// Do not forward credentials or bearer tokens through redirects, including
// redirects between different installations. Use the canonical HTTPS URL.
final class LabRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct LabTokens: Decodable {
    let access: String
    let refresh: String?
}

struct LabUser: Decodable {
    let id: Int?
    let username: String
}

struct LabProject: Decodable, Identifiable, Equatable {
    let id: Int
    let code: String
    let name: String

    var title: String { name == code ? name : "\(name) (\(code))" }
}

enum LiveSampleStatus: String, CaseIterable {
    case received = "RECEIVED"
    case inProgress = "IN_PROGRESS"
    case qualityControl = "QC"
    case reported = "REPORTED"
    case cancelled = "CANCELLED"
    case archived = "ARCHIVED"

    var title: String {
        switch self {
        case .received: "Received"
        case .inProgress: "In progress"
        case .qualityControl: "QC"
        case .reported: "Reported"
        case .cancelled: "Cancelled"
        case .archived: "Archived"
        }
    }
}

struct LiveSampleQuery: Equatable {
    var search = ""
    var project: LabProject?
    var status: LiveSampleStatus?
    var assigneeID: Int?

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if !search.isEmpty { items.append(URLQueryItem(name: "search", value: search)) }
        if let project { items.append(URLQueryItem(name: "project", value: String(project.id))) }
        if let status { items.append(URLQueryItem(name: "status", value: status.rawValue)) }
        if let assigneeID { items.append(URLQueryItem(name: "assigned_to", value: String(assigneeID))) }
        return items
    }
}

struct LiveSample: Decodable, Identifiable {
    let id: Int
    let sampleID: String
    let sampleType: String?
    let status: String
    let projectName: String?
    let containerCode: String?
    let locationName: String?
    let assignedToUsername: String?
    let createdAt: String?

    var statusTitle: String { LiveSampleStatus(rawValue: status)?.title ?? status }

    enum CodingKeys: String, CodingKey {
        case id, status
        case sampleID = "sample_id"
        case sampleType = "sample_type"
        case projectName = "project_name"
        case containerCode = "container_code"
        case locationName = "location_name"
        case assignedToUsername = "assigned_to_username"
        case createdAt = "created_at"
    }
}

struct LabPage<Record: Decodable>: Decodable {
    let results: [Record]
    let next: String?
    let count: Int
}

@MainActor
final class LabAPI {
    let server: LabServer
    private let session: URLSession
    private var access: String?
    private var refresh: String?

    init(server: LabServer) {
        self.server = server
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        session = URLSession(configuration: config, delegate: LabRedirectPolicy(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func close() {
        access = nil
        refresh = nil
        session.invalidateAndCancel()
    }

    private func request(_ path: String, query: [URLQueryItem] = [],
                         body: [String: String]? = nil, token: String? = nil) async throws -> (Data, Int) {
        var request = URLRequest(url: try server.endpoint(path, query: query))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LabError.invalidResponse }
        return (data, http.statusCode)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw LabError.incompatible }
    }

    func login(username: String, password: String) async throws -> LabUser {
        let (data, code) = try await request("/api/auth/token/",
                                             body: ["username": username, "password": password])
        if code == 400 || code == 401 { throw LabError.invalidCredentials }
        guard (200..<300).contains(code) else { throw LabError.unavailable(code) }
        let tokens = try decode(LabTokens.self, from: data)
        guard !tokens.access.isEmpty, let refreshToken = tokens.refresh, !refreshToken.isEmpty else {
            throw LabError.incompatible
        }
        access = tokens.access
        refresh = refreshToken
        return try decode(LabUser.self, from: await authorized("/api/me/"))
    }

    private func renew() async throws {
        guard let refresh else { throw LabError.sessionExpired }
        let (data, code) = try await request("/api/auth/token/refresh/", body: ["refresh": refresh])
        if code == 400 || code == 401 || code == 403 {
            access = nil
            self.refresh = nil
            throw LabError.sessionExpired
        }
        guard (200..<300).contains(code) else { throw LabError.unavailable(code) }
        let tokens = try decode(LabTokens.self, from: data)
        guard !tokens.access.isEmpty else { throw LabError.incompatible }
        access = tokens.access
        self.refresh = tokens.refresh ?? refresh
    }

    private func authorized(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        guard let access else { throw LabError.sessionExpired }
        var (data, code) = try await request(path, query: query, token: access)
        if code == 401 {
            try await renew()
            guard let renewed = self.access else { throw LabError.sessionExpired }
            (data, code) = try await request(path, query: query, token: renewed)
        }
        if code == 401 { throw LabError.sessionExpired }
        if code == 403 { throw LabError.forbidden }
        guard (200..<300).contains(code) else { throw LabError.unavailable(code) }
        return data
    }

    func samples(matching query: LiveSampleQuery, page: Int) async throws -> LabPage<LiveSample> {
        try await records("/api/samples/", page: page, pageSize: 50, filters: query.queryItems)
    }

    func projects() async throws -> [LabProject] {
        var page = 1
        var projects: [LabProject] = []
        var ids: Set<LabProject.ID> = []
        while true {
            let result: LabPage<LabProject> = try await records("/api/projects/", page: page, pageSize: 200)
            let additions = result.results.filter { ids.insert($0.id).inserted }
            projects.append(contentsOf: additions)
            if result.next == nil { return projects }
            guard !additions.isEmpty else { throw LabError.invalidResponse }
            page += 1
        }
    }

    private func records<Record: Decodable>(_ path: String, page: Int, pageSize: Int,
                                             filters: [URLQueryItem] = []) async throws -> LabPage<Record> {
        let query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ] + filters
        // Each page is requested from the signed-in server, using the same filters.
        let data = try await authorized(path, query: query)
        // Older installations may return an unpaginated list.
        if let list = try? JSONDecoder().decode([Record].self, from: data) {
            return LabPage(results: list, next: nil, count: list.count)
        }
        return try decode(LabPage<Record>.self, from: data)
    }
}

@MainActor
@Observable
final class LabWorkspace {
    private(set) var server: LabServer?
    private(set) var user: LabUser?
    private(set) var samples: [LiveSample] = []
    private(set) var projects: [LabProject] = []
    private(set) var savedServers: [String] = UserDefaults.standard.stringArray(forKey: "openlims.servers") ?? []
    private(set) var isBusy = false
    private(set) var hasMore = false
    private(set) var total = 0
    private(set) var query = LiveSampleQuery()
    private(set) var error: String?
    private(set) var projectsError: String?
    private var page = 0
    private var api: LabAPI?

    func signIn(address: String, username: String, password: String) async {
        guard !isBusy, api == nil else { return }
        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            let selected = try LabServer(address)
            let client = LabAPI(server: selected)
            do {
                let profile = try await client.login(username: username, password: password)
                api = client
                server = selected
                user = profile
                savedServers.removeAll { $0 == selected.id }
                savedServers.insert(selected.id, at: 0)
                UserDefaults.standard.set(savedServers, forKey: "openlims.servers")
            } catch {
                client.close()
                throw error
            }
            query = LiveSampleQuery(assigneeID: user?.id)
            await fetch(reset: true)
            await fetchProjects()
        } catch { self.error = error.localizedDescription }
    }

    func removeServer(_ address: String) {
        savedServers.removeAll { $0 == address }
        UserDefaults.standard.set(savedServers, forKey: "openlims.servers")
    }

    func signOut() {
        guard !isBusy else { return }
        clearSession()
        error = nil
    }

    private func clearSession() {
        api?.close()
        api = nil
        server = nil
        user = nil
        samples = []
        projects = []
        projectsError = nil
        page = 0
        total = 0
        hasMore = false
        query = LiveSampleQuery()
    }

    func search(_ selection: LiveSampleQuery) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        query = selection
        query.search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        await fetch(reset: true)
    }

    func reloadProjects() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await fetchProjects()
    }

    func loadMore() async {
        guard !isBusy, hasMore else { return }
        isBusy = true
        defer { isBusy = false }
        await fetch(reset: false)
    }

    private func fetchProjects() async {
        guard let api else { return }
        do {
            projects = try await api.projects()
            projectsError = nil
        } catch LabError.sessionExpired {
            endExpiredSession()
        } catch {
            projectsError = error.localizedDescription
        }
    }

    private func fetch(reset: Bool) async {
        guard let api else { return }
        error = nil
        if reset {
            samples = []
            page = 0
            total = 0
            hasMore = false
        }
        do {
            let requestedPage = page + 1
            let result = try await api.samples(matching: query, page: requestedPage)
            var ids = Set(samples.map(\.id))
            samples.append(contentsOf: result.results.filter { ids.insert($0.id).inserted })
            page = requestedPage
            total = result.count
            hasMore = result.next != nil && !result.results.isEmpty
        } catch LabError.sessionExpired {
            endExpiredSession()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func endExpiredSession() {
        clearSession()
        error = LabError.sessionExpired.localizedDescription
    }
}

// Public informational pages remain accessible without a laboratory account.
private enum OpenLIMSWebsite {
    static let about = URL(string: "https://mokey2002.github.io/OpenLIMS/")!
    static let support = about.appendingPathComponent("support.html")
    static let privacy = about.appendingPathComponent("privacy.html")
}

private struct OpenLIMSWebsiteLinks: View {
    var body: some View {
        Link(destination: OpenLIMSWebsite.about) {
            Label("About OpenLIMS", systemImage: "info.circle")
        }
        Link(destination: OpenLIMSWebsite.support) {
            Label("Help and Support", systemImage: "questionmark.circle")
        }
        Link(destination: OpenLIMSWebsite.privacy) {
            Label("Privacy Policy", systemImage: "hand.raised")
        }
    }
}

private struct OpenLIMSWebsiteMenu: View {
    var body: some View {
        Menu {
            OpenLIMSWebsiteLinks()
        } label: {
            Label("About and support", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
        }
        .accessibilityLabel("About, support and privacy")
    }
}

struct LabHomeView: View {
    @State private var workspace = LabWorkspace()
    @State private var demo = false

    var body: some View {
        Group {
            if demo {
                DemoWorkspaceView { demo = false }
            } else if let server = workspace.server, let user = workspace.user {
                LiveSamplesView(workspace: workspace, server: server, user: user)
                    .id(server.id)
            } else {
                LabSignInView(workspace: workspace) { demo = true }
            }
        }
    }
}

private struct DemoWorkspaceView: View {
    @State private var store = SampleStore()
    let exit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Fictional demo", systemImage: "flask")
                    .font(.caption.bold())
                Spacer()
                OpenLIMSWebsiteMenu()
                Button("Exit demo", action: exit)
            }
            .padding()
            .background(.thinMaterial)
            SamplesView(store: store)
        }
    }
}

private struct LabSignInView: View {
    let workspace: LabWorkspace
    let openDemo: () -> Void
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "testtube.2")
                            .font(.largeTitle)
                            .foregroundStyle(Color.accentColor)
                        Text("Your laboratory, anywhere.")
                            .font(.title2.bold())
                        Text("Connect directly to the OpenLIMS server provided by your institution.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                if !workspace.savedServers.isEmpty {
                    Section("Saved laboratories") {
                        ForEach(workspace.savedServers, id: \.self) { saved in
                            Button {
                                address = saved
                                username = ""
                                password = ""
                            } label: {
                                Label(saved, systemImage: "server.rack")
                                    .font(.subheadline)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    workspace.removeServer(saved)
                                } label: { Label("Forget", systemImage: "trash") }
                            }
                        }
                    }
                }
                Section {
                    TextField("https://lims.university.edu", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: address) { _, _ in password = "" }
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                    Button {
                        let enteredAddress = address
                        let enteredUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
                        let enteredPassword = password
                        password = ""
                        Task { await workspace.signIn(address: enteredAddress, username: enteredUsername, password: enteredPassword) }
                    } label: {
                        if workspace.isBusy { ProgressView() }
                        else { Text("Sign in") }
                    }
                    .disabled(address.isEmpty || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                } header: {
                    Text("Connect to OpenLIMS")
                } footer: {
                    Text("Use your institution's official HTTPS address. A university Wi-Fi connection or VPN may be required. You will sign in again when switching servers.")
                }
                if let error = workspace.error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
                Section {
                    Button("Explore fictional demo", action: openDemo)
                } footer: {
                    Text("Demo records are stored only on this device and are never uploaded to a laboratory.")
                }
                Section("About and support") {
                    OpenLIMSWebsiteLinks()
                }
            }
            .disabled(workspace.isBusy)
            .navigationTitle("OpenLIMS")
        }
    }
}

private struct LiveSamplesView: View {
    let workspace: LabWorkspace
    let server: LabServer
    let user: LabUser
    @State private var searchText = ""

    private var isMyWork: Bool { workspace.query.assigneeID != nil }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Server", value: server.id)
                    LabeledContent("Signed in as", value: user.username)
                } footer: {
                    Text("Live laboratory workspace · Read-only")
                }

                if let userID = user.id {
                    Picker("Workspace", selection: Binding(
                        get: { isMyWork },
                        set: { assigned in changeQuery { $0.assigneeID = assigned ? userID : nil } }
                    )) {
                        Text("My Work").tag(true)
                        Text("All Samples").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .disabled(workspace.isBusy)
                }

                if isMyWork && !workspace.projects.isEmpty {
                    Section("Projects") {
                        ForEach(workspace.projects.prefix(6)) { project in
                            Button {
                                searchText = ""
                                Task { await workspace.search(LiveSampleQuery(project: project)) }
                            } label: {
                                Label(project.title, systemImage: "folder")
                            }
                        }
                    }
                    .disabled(workspace.isBusy)
                }

                filters

                if let error = workspace.error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        Button("Retry loading samples") {
                            Task {
                                if workspace.hasMore {
                                    await workspace.loadMore()
                                } else {
                                    await workspace.search(workspace.query)
                                }
                            }
                        }
                        .disabled(workspace.isBusy)
                    }
                }

                Section {
                    if workspace.samples.isEmpty && !workspace.isBusy && workspace.error == nil {
                        ContentUnavailableView(
                            isMyWork ? "No assigned samples found" : "No samples found",
                            systemImage: "testtube.2",
                            description: Text("No accessible records match the selected filters.")
                        )
                    }
                    ForEach(workspace.samples) { sample in
                        NavigationLink {
                            LiveSampleDetail(sample: sample)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(sample.sampleID).font(.headline)
                                Text([sample.sampleType, sample.projectName].compactMap { $0 }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Text(sample.statusTitle).font(.caption.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    if workspace.isBusy { ProgressView() }
                    if workspace.hasMore {
                        Button("Load more") { Task { await workspace.loadMore() } }
                            .disabled(workspace.isBusy)
                    }
                } header: {
                    Text(isMyWork ? "Assigned to me" : "Samples")
                } footer: {
                    Text("\(workspace.samples.count) of \(workspace.total) records loaded")
                }
                Section("About and support") {
                    OpenLIMSWebsiteLinks()
                }
            }
            .navigationTitle(isMyWork ? "My Work" : "Samples")
            .searchable(text: $searchText, prompt: "Search by sample ID")
            .onSubmit(of: .search) { changeQuery { $0.search = searchText } }
            .onChange(of: searchText) { _, _ in clearSearchIfNeeded() }
            .onChange(of: workspace.isBusy) { _, _ in clearSearchIfNeeded() }
            .refreshable {
                await workspace.search(workspace.query)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Switch lab") { workspace.signOut() }
                        .disabled(workspace.isBusy)
                }
            }
        }
    }

    private var filters: some View {
        Section("Filters") {
            Picker("Project", selection: Binding(
                get: { workspace.query.project?.id },
                set: { id in changeQuery { $0.project = workspace.projects.first { $0.id == id } } }
            )) {
                Text("All projects").tag(nil as Int?)
                ForEach(workspace.projects) { project in
                    Text(project.title).tag(project.id as Int?)
                }
            }
            .disabled(workspace.isBusy || workspace.projects.isEmpty)

            Picker("Status", selection: Binding(
                get: { workspace.query.status },
                set: { status in changeQuery { $0.status = status } }
            )) {
                Text("All statuses").tag(nil as LiveSampleStatus?)
                ForEach(LiveSampleStatus.allCases, id: \.self) { status in
                    Text(status.title).tag(status as LiveSampleStatus?)
                }
            }
            .disabled(workspace.isBusy)

            if let error = workspace.projectsError {
                Label("Projects unavailable. \(error)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                Button("Reload projects") { Task { await workspace.reloadProjects() } }
                    .disabled(workspace.isBusy)
            }
        }
    }

    private func changeQuery(_ update: (inout LiveSampleQuery) -> Void) {
        var query = workspace.query
        update(&query)
        Task { await workspace.search(query) }
    }

    private func clearSearchIfNeeded() {
        if !workspace.isBusy && searchText.isEmpty && !workspace.query.search.isEmpty {
            changeQuery { $0.search = "" }
        }
    }
}

private struct LiveSampleDetail: View {
    let sample: LiveSample

    var body: some View {
        List {
            Section("Sample") {
                LabeledContent("Sample ID", value: sample.sampleID)
                LabeledContent("Type", value: sample.sampleType ?? "—")
                LabeledContent("Status", value: sample.statusTitle)
                LabeledContent("Project", value: sample.projectName ?? "—")
            }
            Section("Storage and assignment") {
                LabeledContent("Container", value: sample.containerCode ?? "—")
                LabeledContent("Location", value: sample.locationName ?? "—")
                LabeledContent("Assigned to", value: sample.assignedToUsername ?? "—")
            }
            Section("Record") {
                LabeledContent("Created", value: sample.createdAt ?? "—")
            }
        }
        .navigationTitle(sample.sampleID)
        .navigationBarTitleDisplayMode(.inline)
    }
}
