import SwiftUI
import SlowglotKit

/// The administrator's sent log: every notification the server keeps, the
/// recipient, the sender and the date, newest first.
///
/// A row expands in place to show the whole message, the way an incident does in
/// Admin, so the log stays a log: no second screen for something this short.
/// Deleting is the only action; removing a notice here removes it from the
/// server, and recipients lose it on their next refresh.
struct AdminNotificationsView: View {
    let strings: Strings

    @Environment(AppModel.self) private var model

    /// The log has its own copy: the inbox in the model belongs to the signed-in
    /// admin, and this list is every message, not their own mail.
    @State private var rows: [AppNotification] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var expanded: Set<String> = []
    @State private var pendingDelete: AppNotification?

    var body: some View {
        Group {
            if isLoading && rows.isEmpty {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                if let errorMessage {
                    failure(errorMessage)
                } else {
                    emptyState
                }
            } else {
                list
            }
        }
        .navigationTitle(strings.notificationsSent)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(
            strings.deleteNotificationTitle,
            isPresented: showingDelete,
            titleVisibility: .visible
        ) {
            Button(strings.delete, role: .destructive) { deletePending() }
            Button(strings.cancel, role: .cancel) { pendingDelete = nil }
        } message: {
            Text(strings.deleteNotificationMessage)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Same rule as the inbox: a failed pull leaves the rows alone and
            // explains itself above them.
            if let errorMessage, !rows.isEmpty {
                Banner(
                    symbol: "exclamationmark.triangle",
                    title: strings.error,
                    message: errorMessage,
                    tint: .orange,
                    action: strings.retry
                ) {
                    Task { await load() }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: List

    private var list: some View {
        List {
            ForEach(rows) { notification in
                row(notification)
                    // A full swipe would delete on the way past; the server has
                    // no undo, so the gesture stops at the confirmation.
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDelete = notification
                        } label: {
                            Label(strings.delete, systemImage: "trash")
                        }
                    }
            }
        }
        .slowglotListChrome()
        .tabBarContentInset()
    }

    private func row(_ notification: AppNotification) -> some View {
        let isOpen = expanded.contains(notification.id)

        return Button {
            withAnimation(.snappy) {
                if isOpen {
                    expanded.remove(notification.id)
                } else {
                    expanded.insert(notification.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(notification.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 8)

                    if let date = notification.createdDate {
                        Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Text(notification.body)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(isOpen ? nil : 2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    Text(target(notification))
                        // An email or a device id is identified by its two ends,
                        // so the middle is the part to lose.
                        .truncationMode(.middle)

                    if let sender = notification.sentBy {
                        Text("·")
                        Text("\(strings.sentBy) \(sender)")
                    }

                    Spacer(minLength: 0)

                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    /// No target means the server showed it to everyone. One target is either an
    /// account or a device, whichever the sender picked.
    private func target(_ notification: AppNotification) -> String {
        if let email = notification.targetEmail {
            return "\(strings.notificationTargetEmail): \(email)"
        }
        if let device = notification.targetDeviceId {
            return "\(strings.notificationTargetDevice): \(device)"
        }
        return strings.notificationTargetAll
    }

    // MARK: States

    private var emptyState: some View {
        scrollable {
            ContentUnavailableView {
                Label(strings.notificationsSentEmptyTitle, systemImage: "paperplane")
            } description: {
                Text(strings.notificationsSentEmptyBody)
            }
        }
    }

    private func failure(_ message: String) -> some View {
        scrollable {
            ContentUnavailableView {
                Label(strings.error, systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button(strings.retry) {
                    Task { await load() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    /// Centred in a scroll view so pull-to-refresh works with no rows, too.
    private func scrollable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .containerRelativeFrame(.vertical)
        }
        .scrollBounceBehavior(.always)
    }

    // MARK: Loading and actions

    private var showingDelete: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private func load() async {
        // Retry from the failure page gets the spinner back; a pull over existing
        // rows keeps them and shows the pull's own progress.
        if rows.isEmpty { isLoading = true }
        defer { isLoading = false }
        do {
            rows = try await model.api.allNotifications()
            errorMessage = nil
        } catch {
            errorMessage = describe(error)
        }
    }

    private func deletePending() {
        guard let notification = pendingDelete else { return }
        pendingDelete = nil
        Task { await delete(notification) }
    }

    /// The client call, not `model.deleteNotification`: that one also drops the
    /// notice from the admin's own inbox, and the two lists are not the same.
    private func delete(_ notification: AppNotification) async {
        do {
            try await model.api.deleteNotification(notification.id)
            withAnimation {
                rows.removeAll { $0.id == notification.id }
                expanded.remove(notification.id)
            }
            errorMessage = nil
        } catch {
            errorMessage = describe(error)
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? APIError)?.localizedDescription ?? error.localizedDescription
    }
}
