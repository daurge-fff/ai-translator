import SwiftUI
import Charts
import SlowglotKit

/// A target the operator can act on from the accounts list.
enum AdminModerationTarget: Identifiable, Hashable {
    case account(String)
    case device(String)

    var id: String { "\(type):\(value)" }
    var value: String {
        switch self {
        case .account(let value), .device(let value): value
        }
    }
    var type: String {
        switch self {
        case .account: "user"
        case .device: "device"
        }
    }
    var title: String {
        switch self {
        case .account: "Account"
        case .device: "Device"
        }
    }
}

/// One account in the admin list: who it is, when it was last seen, and how much
/// it has used the product. A banned account stays in the list so it can be
/// lifted without digging through incidents.
struct AdminUserRow: View {
    let user: AdminUser

    @ScaledMetric(relativeTo: .subheadline) private var avatarSide: CGFloat = 38

    var body: some View {
        HStack(spacing: 12) {
            avatar

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(user.display)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if user.isAdmin {
                        badge("Admin", tint: .blue)
                    }
                    if user.isBanned {
                        badge("Banned", tint: .red)
                    }
                }

                HStack(spacing: 8) {
                    if let date = user.lastSeenDate {
                        Text(date, format: .relative(presentation: .named))
                    } else {
                        Text("—")
                    }

                    if !user.deviceId.isEmpty, !user.email.isEmpty {
                        Text(user.deviceId)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Text("\(user.translations) translations · \(user.incidents) blocked")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// The provider picture when the account has one, initials otherwise. Both
    /// fill the same circle, so a list of mixed accounts still lines up.
    private var avatar: some View {
        Group {
            if let raw = user.avatar, !raw.isEmpty, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        initials
                    }
                }
            } else {
                initials
            }
        }
        .frame(width: avatarSide, height: avatarSide)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    private var initials: some View {
        Text(user.initials)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.tint.opacity(0.14))
    }

    private func badge(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: .capsule)
    }
}

/// The account sheet: facts first, then the two actions an operator needs from
/// a list of users — block the account or the device, and send a message.
struct AdminUserSheet: View {
    let user: AdminUser
    let strings: Strings
    var onChanged: () async -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var sheet: ModerationSheet?
    @State private var errorMessage: String?

    private enum ModerationSheet: Identifiable {
        case block(AdminModerationTarget)
        case message(AdminModerationTarget)

        var id: String {
            switch self {
            case .block(let target): "block-\(target.id)"
            case .message(let target): "message-\(target.id)"
            }
        }
    }

    private var targets: [AdminModerationTarget] {
        var values: [AdminModerationTarget] = []
        if !user.email.isEmpty { values.append(.account(user.email)) }
        if !user.deviceId.isEmpty { values.append(.device(user.deviceId)) }
        return values
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Account") {
                        Text(user.email.isEmpty ? "—" : user.email)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    LabeledContent("Device") {
                        Text(user.deviceId.isEmpty ? "—" : user.deviceId)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if !user.name.isEmpty {
                        LabeledContent("Client", value: user.name)
                    }
                    LabeledContent("Last seen") {
                        if let date = user.lastSeenDate {
                            Text(date, format: .dateTime.day().month().year().hour().minute())
                                .foregroundStyle(.secondary)
                        } else {
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Account")
                }

                Section("Usage") {
                    LabeledContent("Translations", value: user.translations.formatted())
                    LabeledContent("Blocked attempts", value: user.incidents.formatted())
                }

                Section {
                    if !user.email.isEmpty {
                        Button {
                            sheet = .block(.account(user.email))
                        } label: {
                            Label("Block this account", systemImage: "person.crop.circle.badge.xmark")
                        }
                    }
                    if !user.deviceId.isEmpty {
                        Button {
                            sheet = .block(.device(user.deviceId))
                        } label: {
                            Label("Block this device", systemImage: "iphone.slash")
                        }
                    }
                    Button {
                        sheet = .message(targets.first ?? .account(user.email))
                    } label: {
                        Label("Send a notification", systemImage: "bell.badge")
                    }
                    .disabled(targets.isEmpty)

                    if user.isBanned {
                        Button(role: .destructive) {
                            Task { await lift() }
                        } label: {
                            Label("Lift the ban", systemImage: "checkmark.shield")
                        }
                    }
                } header: {
                    Text("Moderation")
                }
            }
            .slowglotListChrome()
            .navigationTitle(user.display)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(strings.close) { dismiss() }
                }
            }
            .sheet(item: $sheet) { sheet in
                NavigationStack {
                    switch sheet {
                    case .block(let target):
                        AdminBlockForm(target: target, strings: strings) { request, warning in
                            Task { await block(request, warning: warning) }
                        }
                    case .message(let target):
                        AdminMessageForm(target: target, strings: strings) { request in
                            Task { await send(request) }
                        }
                    }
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
    }

    private func block(_ request: BanRequest, warning: NotificationRequest?) async {
        do {
            try await model.api.addBan(request)
            if let warning { try await model.api.sendNotification(warning) }
            sheet = nil
            await onChanged()
        } catch {
            errorMessage = describe(error)
        }
    }

    private func send(_ request: NotificationRequest) async {
        do {
            try await model.api.sendNotification(request)
            sheet = nil
            await onChanged()
        } catch {
            errorMessage = describe(error)
        }
    }

    private func lift() async {
        let type = user.email.isEmpty ? "device" : "user"
        let value = user.email.isEmpty ? user.deviceId : user.email
        do {
            try await model.api.removeBan(value: value, type: type)
            await onChanged()
        } catch {
            errorMessage = describe(error)
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? APIError)?.localizedDescription ?? error.localizedDescription
    }
}

/// Block a target with a reason, an optional message and an optional expiry.
/// This is the same form as the incident sheet, but it starts from a person
/// rather than from a refused request.
struct AdminBlockForm: View {
    let target: AdminModerationTarget
    let strings: Strings
    let onSave: (BanRequest, NotificationRequest?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var reason = "Automated content that is not a translation"
    @State private var warning = "Translations are paused on this account because of abuse. Reply if you think this is a mistake."
    @State private var notify = true
    @State private var hasExpiry = false
    @State private var expiresAt = Date().addingTimeInterval(7 * 86_400)

    var body: some View {
        Form {
            Section {
                LabeledContent(target.title) {
                    Text(target.value)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } footer: {
                Text("Translation is paused for this \(target.title.lowercased()). The rest of the app stays usable.")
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
                        value: target.value,
                        type: target.type,
                        reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
                        warningMessage: warning.trimmingCharacters(in: .whitespacesAndNewlines),
                        expiresAt: hasExpiry ? adminISO(expiresAt) : nil
                    )
                    let notice = notify ? NotificationRequest(
                        title: "Translation paused",
                        body: warning.trimmingCharacters(in: .whitespacesAndNewlines),
                        targetEmail: target.type == "user" ? target.value : nil,
                        targetDeviceId: target.type == "device" ? target.value : nil
                    ) : nil
                    onSave(request, notice)
                    dismiss()
                }
                .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty || target.value.isEmpty)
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

/// Send a one-off message to an account or a device.
struct AdminMessageForm: View {
    let target: AdminModerationTarget
    let strings: Strings
    let onSave: (NotificationRequest) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = "A note from Slowglot"
    @State private var message = ""

    var body: some View {
        Form {
            Section {
                LabeledContent(target.title) {
                    Text(target.value)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Section("Message") {
                TextField("Title", text: $title)
                TextField("What should they read?", text: $message, axis: .vertical)
                    .lineLimit(3...8)
            }

            Section {
                Button("Send") {
                    onSave(NotificationRequest(
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        body: message.trimmingCharacters(in: .whitespacesAndNewlines),
                        targetEmail: target.type == "user" ? target.value : nil,
                        targetDeviceId: target.type == "device" ? target.value : nil
                    ))
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                    || message.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notification")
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

/// A compact number with a label, used in the admin overview. `GroupBox` is the
/// system container; the number is the loudest thing, not an icon.
struct AdminStatTile: View {
    let value: String
    let label: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.fill.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            Image(systemName: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .padding(10)
        }
    }
}

/// ISO-8601 with milliseconds, the shape the server stores.
func adminISO(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    return formatter.string(from: date)
}

/// Two weeks of translation volume, drawn with Swift Charts. It answers the
/// one question a small operator actually has: is usage growing or flat?
struct AdminActivityChart: View {
    let series: [AdminStats.Day]

    var body: some View {
        Chart(Array(series.enumerated()), id: \.offset) { index, day in
            BarMark(
                x: .value("Day", index),
                y: .value("Translations", day.translations)
            )
            .foregroundStyle(.tint)
            .cornerRadius(2)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 64)
        .accessibilityLabel("Translations, last 14 days")
    }
}
