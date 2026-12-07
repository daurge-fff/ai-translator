import SwiftUI
import Foundation
import SlowglotKit

/// Admin tools: incidents the injection filter blocked, and the ban list.
///
/// Both are `List`s over server data. Nothing is cached — an admin who bans
/// someone sees the change on the next load, and there is no local truth to
/// reconcile.
struct AdminView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    @State private var bans: [Ban] = []
    @State private var incidents: [Incident] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showingBanForm = false

    private var strings: Strings { preferences.strings }

    var body: some View {
        List {
            Section {
                Button {
                    showingBanForm = true
                } label: {
                    Label("Block an account or device", systemImage: "nosign")
                }
            }

            Section("Incidents") {
                if incidents.isEmpty {
                    Text("None recorded.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(incidents.prefix(25)) { incident in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(incident.severity.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(incident.severity == "high" ? .red : .orange)
                                Spacer()
                                Text(incident.timestamp)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            Text(incident.snippet)
                                .font(.callout)
                                .lineLimit(3)
                            Text(incident.user)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section("Bans") {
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
            }
        }
        .slowglotListChrome()
        .navigationTitle(preferences.strings.adminTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $showingBanForm) {
            NavigationStack {
                BanForm { value, type, reason, warning, expires in
                    Task {
                        await block(BanRequest(
                            value: value, type: type, reason: reason,
                            warningMessage: warning, expiresAt: expires
                        ))
                    }
                }
            }
        }
        .overlay {
            if isLoading && bans.isEmpty && incidents.isEmpty {
                ProgressView().controlSize(.large)
            }
        }
        .alert(strings.error, isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(strings.dismiss, role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let bans = model.api.accessControl()
            async let incidents = model.api.incidents()
            self.bans = try await bans
            self.incidents = try await incidents
        } catch {
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    private func block(_ request: BanRequest) async {
        do {
            try await model.api.addBan(request)
            showingBanForm = false
            await load()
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
}

/// ISO-8601 with milliseconds, the shape the server stores.
private func iso(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    return formatter.string(from: date)
}

/// The ban form: grouped sections, a required-field rule, and the system's date
/// picker for an optional expiry.
private struct BanForm: View {
    let onSave: (String, String, String, String, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var preferences

    @State private var value = ""
    @State private var type = "user"
    @State private var reason = ""
    @State private var warning = ""
    @State private var hasExpiry = false
    @State private var expiresAt = Date().addingTimeInterval(7 * 86_400)

    private let types = ["user", "device", "ip"]

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: $type) {
                    ForEach(types, id: \.self) { Text($0.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)

                TextField(type == "user" ? "Email" : type == "device" ? "Device ID" : "IP address", text: $value)
                    #if os(iOS)
                    .keyboardType(type == "user" ? .emailAddress : .default)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
            }

            Section("Reason") {
                TextField("Shown to the user", text: $reason, axis: .vertical)
                    .lineLimit(2...5)
                TextField("Warning message (optional)", text: $warning, axis: .vertical)
                    .lineLimit(1...3)
            }

            Section {
                Toggle("Expires", isOn: $hasExpiry)
                if hasExpiry {
                    DatePicker("Ends", selection: $expiresAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
            }

            Section {
                Button("Block", role: .destructive) {
                    onSave(
                        value.trimmingCharacters(in: .whitespacesAndNewlines),
                        type,
                        reason.trimmingCharacters(in: .whitespacesAndNewlines),
                        warning.trimmingCharacters(in: .whitespacesAndNewlines),
                        hasExpiry ? iso(expiresAt) : nil
                    )
                }
                .disabled(value.isEmpty || reason.isEmpty)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Block")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(preferences.strings.cancel) { dismiss() }
            }
        }
    }
}
