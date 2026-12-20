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
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var expanded: Set<String> = []
    @State private var action: IncidentAction?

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

    var body: some View {
        List {
            Section {
                NavigationLink {
                    AdminNotificationsView(strings: strings)
                } label: {
                    Label(strings.notificationsSent, systemImage: "paperplane.fill")
                }
            }

            if !activeIncidents.isEmpty {
                Section {
                    ForEach(activeIncidents) { incident in
                        incidentRow(incident)
                    }
                } header: {
                    HStack {
                        Text("Blocked attempts")
                        Spacer()
                        Text("\(activeIncidents.count)")
                            .monospacedDigit()
                    }
                } footer: {
                    Text("Each row is a request the server refused before it reached the model. Expanding one shows the device and lets you act on it.")
                }
            }

            bansSection
        }
        .slowglotListChrome()
        .navigationTitle(strings.adminTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await load() }
        .task { await load() }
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

    // MARK: Incidents

    private func incidentRow(_ incident: Incident) -> some View {
        let isOpen = expanded.contains(incident.id)

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) {
                    if isOpen { expanded.remove(incident.id) } else { expanded.insert(incident.id) }
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    SeverityDot(severity: incident.severity)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(incident.family?.replacingOccurrences(of: "_", with: " ") ?? incident.severity)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                            Spacer(minLength: 4)
                            if let score = incident.score {
                                Text("\(score)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            // The server writes an ISO string; parse it rather
                            // than rounding a timestamp to "now".
                            Text(ISODate.parse(incident.timestamp) ?? Date.distantPast,
                                 format: .dateTime.day().month().hour().minute())
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }

                        Text(incident.snippet)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(isOpen ? nil : 2)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            if !incident.user.isEmpty, incident.user != "anonymous" {
                                Text(incident.user)
                            }
                            if let device = incident.deviceModel, !device.isEmpty {
                                Text("·")
                                Text(device)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isOpen {
                details(incident)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 4)
    }

    /// Everything an operator needs, each field selectable so an address or an
    /// identifier can be copied straight into another tool.
    private func details(_ incident: Incident) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(fields(of: incident), id: \.label) { field in
                HStack(alignment: .top, spacing: 8) {
                    Text(field.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .leading)
                    Text(field.value)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button {
                        copy(field.value)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Copy \(field.label)")
                }
                .padding(.vertical, 6)
                Divider()
            }

            if !incident.pattern.isEmpty {
                Text(incident.pattern)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .padding(.vertical, 6)
            }

            actions(for: incident)
                .padding(.top, 6)
        }
        .padding(.leading, 22)
        .padding(.trailing, 4)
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
        VStack(alignment: .leading, spacing: 8) {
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
                Divider()
                Button { action = .warn(incident) } label: {
                    Label("Send a warning", systemImage: "bell.badge")
                }
            } label: {
                Label("Act on this", systemImage: "hand.raised")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                Task { await dismiss(incident) }
            } label: {
                Label("Mark reviewed", systemImage: "checkmark.circle")
                    .font(.footnote)
            }
            .buttonStyle(.borderless)
        }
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
            async let bans = model.api.accessControl()
            async let incidents = model.api.incidents()
            self.bans = try await bans
            self.incidents = try await incidents.sorted { $0.timestamp > $1.timestamp }
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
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
