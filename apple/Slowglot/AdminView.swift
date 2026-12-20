import SwiftUI
import SlowglotKit

/// Admin tools: blocked attempts first, then the ban list.
///
/// The list is built for triage. An incident expands in place to show the full
/// prompt, the detector's score and matched family, the account, the device, the
/// OS and the address — the things an operator needs to decide what to do. From
/// the expanded row, one menu bans the account or the device and sends a warning
/// that the person sees in the app, so a block is explained instead of silent.
struct AdminView: View {
    @Environment(AppModel.self) private var model
    let strings: Strings

    @State private var bans: [Ban] = []
    @State private var incidents: [Incident] = []
    @State private var users: [AdminUser] = []
    @State private var stats: AdminStats?
    @State private var notificationCount = 0
    @State private var query = ""
    @State private var severityFilter = "all"
    @State private var selectedUser: AdminUser?
    @State private var incidentSelection = Set<String>()
    @State private var selectingIncidents = false
    @State private var showingDeleteAllIncidents = false
    @State private var showingDeleteSelectedIncidents = false
    @State private var pendingDeleteIncident: Incident?
    @State private var didSeedDemo = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var expanded: Set<String> = []
    @State private var action: IncidentAction?
    @State private var tab: AdminTab = AdminTab(rawValue: DemoFlags.adminSection ?? "") ?? .overview
    @State private var showingUsage = DemoFlags.adminUsage

    /// The four things an operator opens this screen for. One at a time, so
    /// none of them is buried under another.
    enum AdminTab: String, CaseIterable, Identifiable {
        case overview, accounts, blocked, bans
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: "Overview"
            case .accounts: "Accounts"
            case .blocked: "Blocked"
            case .bans: "Bans"
            }
        }
    }

    private enum IncidentAction: Identifiable {
        case ban(Incident, BanTarget)
        case warn(Incident)

        var id: String {
            switch self {
            case .ban(let incident, let target): "ban-\(incident.id)-\(target.key)"
            case .warn(let incident): "warn-\(incident.id)"
            }
        }
    }

    enum BanTarget: String {
        case user, device, ip

        var key: String { rawValue }

        var title: String {
            switch self {
            case .user: "Account"
            case .device: "Device"
            case .ip: "IP address"
            }
        }
    }

    private var activeIncidents: [Incident] {
        incidents.filter { !$0.dismissed }
    }

    private var filteredIncidents: [Incident] {
        guard severityFilter != "all" else { return activeIncidents }
        return activeIncidents.filter { $0.severity.lowercased() == severityFilter }
    }

    /// The system search field belongs to the Accounts tab only: it is the one
    /// place with rows to filter, and a search bar over a chart is decoration.
    @ViewBuilder
    private var content: some View {
        if tab == .accounts {
            #if os(iOS)
            list.searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search accounts"
            )
            #else
            list.searchable(text: $query, prompt: "Search accounts")
            #endif
        } else {
            list
        }
    }

    private var list: some View {
        List {
            switch tab {
            case .overview:
                AdminOverviewSection(stats: stats, users: users, incidents: incidents, bans: bans)

                Section {
                    NavigationLink {
                        AdminUsageView(strings: strings)
                    } label: {
                        Label("Token usage", systemImage: "chart.xyaxis.line")
                    }

                    NavigationLink {
                        AdminNotificationsView(strings: strings)
                    } label: {
                        Label(strings.notificationsSent, systemImage: "paperplane.fill")
                            .badge(notificationCount)
                    }
                }
            case .accounts:
                accountsSection
            case .blocked:
                blockedSection
            case .bans:
                bansSection
            }
        }
    }

    /// A strip under the title instead of one long scroll: accounts and blocked
    /// attempts each get the whole screen, and neither is hidden below the fold.
    private var header: some View {
        VStack(spacing: 10) {
            Picker("Section", selection: $tab) {
                ForEach(AdminTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Admin section")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if tab == .blocked, !activeIncidents.isEmpty {
                if selectingIncidents {
                    Button("Done") {
                        withAnimation {
                            selectingIncidents = false
                            incidentSelection.removeAll()
                        }
                    }
                } else {
                    severityMenu
                    bulkMenu
                }
            }
        }

        if selectingIncidents {
            // Beside the back button, where the destructive action belongs.
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .destructive) {
                    showingDeleteSelectedIncidents = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(incidentSelection.isEmpty)
                .accessibilityLabel("Delete selected")
            }
        }
    }

    private var severityMenu: some View {
        Menu {
            Picker("Severity", selection: $severityFilter) {
                Text("All severities").tag("all")
                Text("Critical").tag("critical")
                Text("High").tag("high")
                Text("Medium").tag("medium")
                Text("Low").tag("low")
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Filter by severity")
    }

    private var bulkMenu: some View {
        Menu {
            Button(selectingIncidents ? "Done selecting" : "Select") {
                withAnimation {
                    selectingIncidents.toggle()
                    incidentSelection.removeAll()
                }
            }
            Button("Select all") {
                withAnimation {
                    selectingIncidents = true
                    incidentSelection = Set(filteredIncidents.map(\.id))
                }
            }
            Divider()
            Button("Delete all", role: .destructive) {
                showingDeleteAllIncidents = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Bulk actions")
    }

    @ViewBuilder
    private var blockedSection: some View {
        if activeIncidents.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("Nothing blocked", systemImage: "shield.checkered")
                } description: {
                    Text("Requests the filter refuses appear here with the account, the device and the pattern that matched.")
                }
            }
        } else {
            Section {
                AdminBlockedSummaryContent(incidents: activeIncidents, stats: stats)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                ForEach(filteredIncidents) { incident in
                    incidentRow(incident)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } header: {
                HStack {
                    Text("Blocked attempts")
                    Text("\(filteredIncidents.count)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Each row is a request the server refused before it reached the model. Expanding one shows the device, the score and the pattern, and lets you act on it.")
            }
        }
    }

    var body: some View {
        content
            .slowglotListChrome()
            .tabBarContentInset()
            .navigationTitle(strings.adminTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .toolbar { toolbar }
            .refreshable { await load() }
            .task { await load() }
        .navigationDestination(isPresented: $showingUsage) {
            AdminUsageView(strings: strings)
        }
            .confirmationDialog(
                "Delete all blocked attempts?",
                isPresented: $showingDeleteAllIncidents,
                titleVisibility: .visible
            ) {
            Button("Delete all", role: .destructive) {
                Task { await clearIncidents() }
            }
        } message: {
            Text("Every incident will be removed from the store. This cannot be undone.")
        }
        .confirmationDialog(
            "Delete the selected attempts?",
            isPresented: $showingDeleteSelectedIncidents,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task { await deleteSelectedIncidents() }
            }
        } message: {
            Text("They will be removed from the store.")
        }
        .confirmationDialog(
            "Delete this attempt?",
            isPresented: Binding(
                get: { pendingDeleteIncident != nil },
                set: { if !$0 { pendingDeleteIncident = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let incident = pendingDeleteIncident {
                    Task { await deleteIncident(incident) }
                }
            }
        } message: {
            Text("The record will be removed from the store.")
        }
        .sheet(item: $selectedUser) { user in
            AdminUserSheet(user: user, strings: strings) {
                await load()
            }
        }
        .sheet(item: $action) { action in
            NavigationStack {
                switch action {
                case .ban(let incident, let target):
                    BanForm(incident: incident, target: target, strings: strings) { request, warning in
                        Task { await block(request, warning: warning) }
                    }
                case .warn(let incident):
                    WarnForm(incident: incident, strings: strings) { request in
                        Task { await warn(request) }
                    }
                }
            }
        }
        .overlay {
            if isLoading && bans.isEmpty && incidents.isEmpty {
                ProgressView().controlSize(.large)
            }
        }
        .alert(strings.adminActionFailedTitle, isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(strings.dismiss, role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Overview and accounts

    private var filteredUsers: [AdminUser] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return users }
        return users.filter {
            $0.display.lowercased().contains(needle)
                || $0.deviceId.lowercased().contains(needle)
                || $0.name.lowercased().contains(needle)
        }
    }

    @ViewBuilder
    private var accountsSection: some View {
        Section {
            if users.isEmpty {
                Text("No accounts have been seen yet.")
                    .foregroundStyle(.secondary)
            } else if filteredUsers.isEmpty {
                Text("No accounts match “\(query)”.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filteredUsers) { user in
                    Button {
                        selectedUser = user
                    } label: {
                        AdminUserRow(user: user)
                    }
                    .buttonStyle(.plain)
                }
            }
        } footer: {
            Text("Derived from history, blocked attempts, notifications and bans. Tap an account to block it or send a message.")
        }
    }

    // MARK: Incidents

    private func clearIncidents() async {
        do {
            try await model.api.clearIncidents()
            await load()
            withAnimation {
                selectingIncidents = false
                incidentSelection.removeAll()
            }
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func deleteSelectedIncidents() async {
        do {
            try await model.api.deleteIncidents(ids: Array(incidentSelection))
            await load()
            withAnimation {
                incidentSelection.removeAll()
                selectingIncidents = false
            }
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func deleteIncident(_ incident: Incident) async {
        do {
            try await model.api.deleteIncident(id: incident.id)
            await load()
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func incidentRow(_ incident: Incident) -> some View {
        let isOpen = expanded.contains(incident.id)
        let isSelected = incidentSelection.contains(incident.id)
        let tint = severityColor(incident.severity)

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if selectingIncidents {
                    if isSelected {
                        incidentSelection.remove(incident.id)
                    } else {
                        incidentSelection.insert(incident.id)
                    }
                    Haptics.selection()
                } else {
                    withAnimation(.smooth(duration: 0.3)) {
                        if isOpen { expanded.remove(incident.id) } else { expanded.insert(incident.id) }
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(tint)
                                .frame(width: 6, height: 6)
                            Text(incident.severity.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.16), in: .capsule)

                        Text(familyTitle(incident.family))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if let score = incident.score, isOpen {
                            Text("score \(score)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .transition(.opacity)
                        }

                        if selectingIncidents {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
                                .contentTransition(.symbolEffect(.replace))
                        } else {
                            // One glyph that turns, instead of two that swap:
                            // the swap was the part that looked jerky.
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isOpen ? 180 : 0))
                        }
                    }

                    Text(incident.snippet)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(isOpen ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    // Who and when, in both states: an open card should not lose
                    // the line that says whose request it was.
                    metaLine(incident)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if !selectingIncidents {
                actions(for: incident)
            }

            if isOpen, !selectingIncidents {
                details(incident)
                    .transition(.blurReplace)
            }
        }
        .padding(14)
        .background(.fill.quaternary.opacity(0.5), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(tint)
                .frame(width: 3)
                .padding(.vertical, 14)
        }
        .padding(.vertical, 2)
    }

    /// The one line that stays when a card is closed: who, and when. The device
    /// and the address move into the panel — four fields on one line is four
    /// ellipses.
    private func metaLine(_ incident: Incident) -> some View {
        HStack(spacing: 6) {
            if !incident.user.isEmpty, incident.user != "anonymous" {
                Text(incident.user)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let device = incident.deviceModel, !device.isEmpty {
                Text(device)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(ISODate.parse(incident.timestamp) ?? Date.distantPast,
                 format: .relative(presentation: .named))
                .lineLimit(1)
                .layoutPriority(1)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    /// `unknown` is what the classifier writes when no family matched. Printing
    /// that word in a moderation list reads like a bug, not a fact.
    private func familyTitle(_ family: String?) -> String {
        guard let family, !family.isEmpty else { return "Refused request" }
        if family == "unknown" { return "unrecognised" }
        return family.replacingOccurrences(of: "_", with: " ")
    }

    private func severityColor(_ severity: String) -> Color {
        switch severity.lowercased() {
        case "critical": .red
        case "high": .orange
        case "medium": .yellow
        case "low": .blue
        default: .secondary
        }
    }

    /// Everything an operator needs, each field selectable so an address or an
    /// identifier can be copied straight into another tool. The panel sits on
    /// its own fill so an open card reads as two layers, not one long column.
    private func details(_ incident: Incident) -> some View {
        let rows = fields(of: incident)

        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.label) { index, field in
                HStack(spacing: 10) {
                    Text(field.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 72, alignment: .leading)

                    Text(field.value)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Button {
                        copy(field.value)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                            .frame(width: 36, height: 30)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Copy \(field.label)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                if index < rows.count - 1 {
                    Divider().padding(.leading, 10)
                }
            }

            if !incident.pattern.isEmpty {
                Divider().padding(.leading, 10)
                Text(incident.pattern)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
        .background(.fill.quaternary.opacity(0.55), in: .rect(cornerRadius: 12))
    }

    private func fields(of incident: Incident) -> [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if !incident.user.isEmpty { rows.append(("Account", incident.user)) }
        if !incident.deviceId.isEmpty { rows.append(("Device ID", incident.deviceId)) }
        if let model = incident.deviceModel, !model.isEmpty { rows.append(("Device", model)) }
        if let os = incident.osVersion, !os.isEmpty { rows.append(("System", os)) }
        if let app = incident.appVersion, !app.isEmpty { rows.append(("App", app)) }
        if !incident.ip.isEmpty { rows.append(("IP", incident.ip)) }
        return rows
    }

    private func actions(for incident: Incident) -> some View {
        HStack(spacing: 8) {
            Menu {
                if !incident.user.isEmpty, incident.user != "anonymous" {
                    Button { action = .ban(incident, .user) } label: {
                        Label("Block this account", systemImage: "person.crop.circle.badge.xmark")
                    }
                }
                if !incident.deviceId.isEmpty, incident.deviceId != "unknown" {
                    Button { action = .ban(incident, .device) } label: {
                        Label("Block this device", systemImage: "iphone.slash")
                    }
                }
                if !incident.ip.isEmpty {
                    Button { action = .ban(incident, .ip) } label: {
                        Label("Block this IP address", systemImage: "network.slash")
                    }
                }
            } label: {
                Image(systemName: "hand.raised")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel("Block")

            incidentAction("bell.badge", label: "Warn") {
                action = .warn(incident)
            }

            incidentAction("checkmark.circle", label: "Mark reviewed") {
                Task { await dismiss(incident) }
            }

            incidentAction("trash", label: "Delete", tint: .red) {
                pendingDeleteIncident = incident
            }

            Spacer(minLength: 8)

            AdminShareButton(filename: "incident-\(incident.id)", compact: true, size: 40, cardHeight: 1080) {
                AdminIncidentShareCard(incident: incident)
            }
        }
        .padding(.top, 2)
    }

    private func incidentAction(
        _ symbol: String,
        label: String,
        tint: Color = .primary,
        _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Bans

    private var bansSection: some View {
        Section {
            if bans.isEmpty {
                Text("Nobody is blocked.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(bans) { ban in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(ban.type.uppercased())
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.red.opacity(0.12), in: .rect(cornerRadius: 3))
                                .foregroundStyle(.red)
                            Text(ban.value)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        if !ban.reason.isEmpty {
                            Text(ban.reason)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let expires = ban.expiresAt, !expires.isEmpty {
                            Text("Until \(expires)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 2)
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await lift(ban) }
                        } label: {
                            Label("Lift", systemImage: "checkmark.shield")
                        }
                    }
                }
            }
        } header: {
            Text("Bans")
        }
    }

    // MARK: Loading and actions

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            async let bansTask = model.api.accessControl()
            async let incidentsTask = model.api.incidents()
            async let usersTask = try? model.api.adminUsers()
            async let statsTask = try? model.api.adminStats()
            async let notificationsTask = try? model.api.allNotifications()

            self.bans = try await bansTask
            self.incidents = try await incidentsTask.sorted { $0.timestamp > $1.timestamp }

            let loadedUsers = await usersTask
            self.stats = await statsTask
            self.notificationCount = (await notificationsTask)?.count ?? 0
            self.users = (loadedUsers?.isEmpty == false) ? loadedUsers! : derivedUsers()
            errorMessage = nil

            #if DEBUG
            // `-openFirstIncident` opens the newest card so the expanded state
            // can be looked at (and captured) without tapping through.
            if DemoFlags.openFirstIncident, expanded.isEmpty, let first = self.incidents.first {
                expanded.insert(first.id)
            }
            #endif
        } catch {
            if !model.isDemoSession {
                errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
            }
            self.users = derivedUsers()
        }

        #if DEBUG
        if model.isDemoSession, !didSeedDemo {
            didSeedDemo = true
            incidents = DemoAdmin.incidents
            stats = DemoAdmin.stats
            users = derivedUsers()
        }
        #endif
    }

    /// Older deployments do not have the accounts endpoint yet. The incidents,
    /// bans and messages still name real people, so the list is usable before
    /// the server catches up; translation counts stay unknown rather than zero.
    private func derivedUsers() -> [AdminUser] {
        struct Row {
            var email = ""
            var device = ""
            var name = ""
            var lastSeen = ""
            var incidents = 0
            var banned = false
        }

        var rows: [String: Row] = [:]
        for incident in incidents {
            let email = incident.user
            let key = (!email.isEmpty && email != "anonymous") ? email : incident.deviceId
            guard !key.isEmpty else { continue }

            var row = rows[key] ?? Row()
            if row.email.isEmpty, email != "anonymous" { row.email = email }
            if row.device.isEmpty { row.device = incident.deviceId }
            if row.name.isEmpty, let model = incident.deviceModel { row.name = model }
            if incident.timestamp > row.lastSeen { row.lastSeen = incident.timestamp }
            row.incidents += 1
            rows[key] = row
        }

        for ban in bans where !ban.value.isEmpty {
            let key = ban.value
            var row = rows[key] ?? Row()
            if ban.type == "user" {
                row.email = ban.value
            } else {
                row.device = ban.value
            }
            row.banned = true
            rows[key] = row
        }

        // The signed-in operator is a real account even on a fresh server with
        // no history yet, and they should be able to test a notification on
        // themselves from this list.
        if case .signedIn(let profile) = model.auth.state {
            var row = rows[profile.email] ?? Row()
            row.email = profile.email
            row.name = profile.displayName
            row.lastSeen = adminISO(Date())
            rows[profile.email] = row
        }

        return rows.values
            .map { row in
                AdminUser(
                    email: row.email,
                    deviceId: row.device,
                    name: row.name,
                    lastSeen: row.lastSeen,
                    translations: 0,
                    incidents: row.incidents,
                    isBanned: row.banned,
                    isAdmin: UserProfile.adminEmails.contains(row.email.lowercased())
                )
            }
            .sorted { $0.lastSeen > $1.lastSeen }
    }

    private func block(_ request: BanRequest, warning: NotificationRequest?) async {
        do {
            try await model.api.addBan(request)
            if let warning {
                try await model.api.sendNotification(warning)
            }
            action = nil
            await load()
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func warn(_ request: NotificationRequest) async {
        do {
            try await model.api.sendNotification(request)
            action = nil
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func dismiss(_ incident: Incident) async {
        do {
            try await model.api.dismissIncident(id: incident.id)
            withAnimation {
                expanded.remove(incident.id)
                incidents = incidents.map {
                    guard $0.id == incident.id else { return $0 }
                    return Incident(
                        id: $0.id, timestamp: $0.timestamp, user: $0.user,
                        deviceId: $0.deviceId, ip: $0.ip, snippet: $0.snippet,
                        pattern: $0.pattern, severity: $0.severity,
                        deviceModel: $0.deviceModel, osVersion: $0.osVersion,
                        appVersion: $0.appVersion, score: $0.score,
                        family: $0.family, dismissed: true
                    )
                }
            }
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func lift(_ ban: Ban) async {
        do {
            try await model.api.removeBan(value: ban.value, type: ban.type)
            await load()
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        Haptics.selection()
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Three states, three colours: the list is scanned, not read.
private struct SeverityDot: View {
    let severity: String

    private var color: Color {
        switch severity {
        case "high": .red
        case "medium": .orange
        default: .yellow
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .padding(.top, 5)
            .accessibilityLabel(severity)
    }
}

/// Ban a target taken from an incident. The reason is filled in from what the
/// detector found, so the operator is not starting from a blank form.
private struct BanForm: View {
    let incident: Incident
    let target: AdminView.BanTarget
    let strings: Strings
    let onSave: (BanRequest, NotificationRequest?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var reason: String
    @State private var warning: String
    @State private var notify = true
    @State private var hasExpiry = false
    @State private var expiresAt = Date().addingTimeInterval(7 * 86_400)

    init(
        incident: Incident,
        target: AdminView.BanTarget,
        strings: Strings,
        onSave: @escaping (BanRequest, NotificationRequest?) -> Void
    ) {
        self.incident = incident
        self.target = target
        self.strings = strings
        self.onSave = onSave
        _reason = State(initialValue: "Automated content that is not a translation")
        _warning = State(initialValue: "Translations are paused on this \(target == .user ? "account" : "device") because of abuse. Reply if you think this is a mistake.")
    }

    private var value: String {
        switch target {
        case .user: incident.user
        case .device: incident.deviceId
        case .ip: incident.ip
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(target.title) {
                    Text(value)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } footer: {
                Text("The block applies to the \(target.title.lowercased()), not to the text that was refused.")
            }

            Section("Reason") {
                TextField("Shown in the ban list", text: $reason, axis: .vertical)
                    .lineLimit(2...4)
            }

            Section {
                Toggle("Send a notification", isOn: $notify)
                if notify {
                    TextField("Shown to the person", text: $warning, axis: .vertical)
                        .lineLimit(2...5)
                }
            } footer: {
                Text("The notification appears in the app the next time it is opened.")
            }

            Section {
                Toggle("Expires", isOn: $hasExpiry)
                if hasExpiry {
                    DatePicker("Ends", selection: $expiresAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
            }

            Section {
                Button("Block", role: .destructive) {
                    let request = BanRequest(
                        value: value,
                        type: target.rawValue,
                        reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
                        warningMessage: warning.trimmingCharacters(in: .whitespacesAndNewlines),
                        expiresAt: hasExpiry ? iso(expiresAt) : nil
                    )
                    let notice = notify ? NotificationRequest(
                        title: "Translation paused",
                        body: warning.trimmingCharacters(in: .whitespacesAndNewlines),
                        targetEmail: target == .user ? incident.user : nil,
                        targetDeviceId: target == .device ? incident.deviceId : nil
                    ) : nil
                    onSave(request, notice)
                }
                .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty || value.isEmpty)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Block")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.cancel) { dismiss() }
            }
        }
    }
}

/// A warning with no block: the person keeps translating but sees the message.
private struct WarnForm: View {
    let incident: Incident
    let strings: Strings
    let onSave: (NotificationRequest) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title = "Warning about your usage"
    @State private var message = "Some of your requests were not translations and were refused. Repeated attempts will pause translation on this account."

    var body: some View {
        Form {
            Section {
                TextField("Title", text: $title)
                TextField("Message", text: $message, axis: .vertical)
                    .lineLimit(3...8)
            } header: {
                Text("Notification")
            } footer: {
                Text("Sent to \(incident.user.isEmpty ? incident.deviceId : incident.user) and shown in the app.")
            }

            Section {
                Button("Send") {
                    onSave(NotificationRequest(
                        title: title,
                        body: message,
                        targetEmail: incident.user.isEmpty || incident.user == "anonymous" ? nil : incident.user,
                        targetDeviceId: incident.user.isEmpty || incident.user == "anonymous" ? incident.deviceId : nil
                    ))
                    dismiss()
                }
                .disabled(title.isEmpty || message.isEmpty)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Warn")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.cancel) { dismiss() }
            }
        }
    }
}

/// ISO-8601 with milliseconds, the shape the server stores.
private func iso(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    return formatter.string(from: date)
}
