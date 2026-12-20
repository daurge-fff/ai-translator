import SwiftUI
import SlowglotKit

/// The account's inbox: warnings, ban explanations and anything else the
/// server sent to this person.
///
/// The rows are the system's `List` rows with a plain SF Symbol; unread is a
/// dot and a heavier title, which is the shape people already know from Mail.
/// Opening a message is what marks it read, so there is no "mark read" tap
/// target to miss. Selection mode mirrors History: the same checkmarks, the
/// same delete bar, and a destructive confirmation only when the loss is real.
struct NotificationsScreen: View {
    let strings: Strings

    @Environment(AppModel.self) private var model

    /// Starts `true`: the first frame has no rows yet, and announcing an empty
    /// inbox before the first answer would be wrong.
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selection = Set<String>()
    @State private var isSelecting = false
    @State private var showingDeleteAll = false
    @State private var showingDeleteSelected = false

    var body: some View {
        Group {
            if isLoading && model.notifications.isEmpty {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.notifications.isEmpty {
                if let errorMessage {
                    failure(errorMessage)
                } else {
                    emptyState
                }
            } else {
                list
            }
        }
        .navigationTitle(strings.notifications)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                selectionBar
            }
        }
        .refreshable { await reload() }
        .safeAreaInset(edge: .top, spacing: 0) {
            // A failed pull keeps the rows already on screen and says so above
            // them, instead of replacing a usable list with an error page.
            if let errorMessage, !model.notifications.isEmpty {
                Banner(
                    symbol: "exclamationmark.triangle",
                    title: strings.error,
                    message: errorMessage,
                    tint: .orange,
                    action: strings.retry
                ) {
                    Task { await reload() }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
        .confirmationDialog(
            strings.deleteAllNotificationsTitle,
            isPresented: $showingDeleteAll,
            titleVisibility: .visible
        ) {
            Button(strings.deleteAll, role: .destructive) {
                Task {
                    await model.deleteAllNotifications()
                    endSelecting()
                }
            }
            Button(strings.cancel, role: .cancel) {}
        } message: {
            Text(strings.deleteAllNotificationsMessage)
        }
        .confirmationDialog(
            strings.deleteSelectedNotificationsTitle,
            isPresented: $showingDeleteSelected,
            titleVisibility: .visible
        ) {
            Button(strings.delete, role: .destructive) {
                Task { await deleteSelected() }
            }
            Button(strings.cancel, role: .cancel) {}
        } message: {
            Text(strings.deleteSelectedNotificationsMessage)
        }
        .task {
            // Bootstrap already pulled the inbox for the badge, so opening the
            // screen is free when it is loaded; only an empty list asks again.
            guard model.notifications.isEmpty else {
                isLoading = false
                return
            }
            await reload()
        }
    }

    // MARK: List

    private var list: some View {
        List {
            ForEach(model.notifications) { notification in
                if isSelecting {
                    Button {
                        toggle(notification.id)
                    } label: {
                        HStack(spacing: 12) {
                            NotificationRow(notification: notification, strings: strings)

                            Image(systemName: selection.contains(notification.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(
                                    selection.contains(notification.id)
                                        ? AnyShapeStyle(.tint)
                                        : AnyShapeStyle(.tertiary)
                                )
                                .accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.contains(notification.id) ? .isSelected : [])
                } else {
                    NavigationLink {
                        NotificationDetail(notification: notification)
                    } label: {
                        NotificationRow(notification: notification, strings: strings)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Task { await model.deleteNotifications([notification.id]) }
                        } label: {
                            Label(strings.delete, systemImage: "trash")
                        }
                    }
                }
            }
        }
        .slowglotListChrome()
        .tabBarContentInset()
    }

    // MARK: States

    private var emptyState: some View {
        scrollable {
            ContentUnavailableView {
                Label(strings.notificationsEmptyTitle, systemImage: "bell")
            } description: {
                Text(strings.notificationsEmptyBody)
            }
        }
    }

    /// A first load that failed has nothing to keep, so the error gets the whole
    /// screen and the retry sits where the empty state's explanation would be.
    private func failure(_ message: String) -> some View {
        scrollable {
            ContentUnavailableView {
                Label(strings.error, systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button(strings.retry) {
                    Task { await reload() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    /// The empty and error states sit in a scroll view so pull-to-refresh still
    /// works when there are no rows to pull on.
    private func scrollable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .containerRelativeFrame(.vertical)
        }
        .scrollBounceBehavior(.always)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            if isSelecting {
                Button(strings.doneSelecting) { endSelecting() }
            } else {
                Menu {
                    if model.unreadNotifications > 0 {
                        Button {
                            Task { await model.markAllNotificationsRead() }
                        } label: {
                            Label(strings.markAllRead, systemImage: "checkmark.circle")
                        }
                    }

                    Button {
                        withAnimation { isSelecting = true }
                    } label: {
                        Label(strings.select, systemImage: "checkmark.circle")
                    }

                    Button(role: .destructive) {
                        showingDeleteAll = true
                    } label: {
                        Label(strings.deleteAll, systemImage: "trash")
                    }
                    .disabled(model.notifications.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(strings.more)
            }
        }
    }

    /// The bottom bar is the same shape as History's: a select-all shortcut on
    /// the left, the destructive action with a count on the right.
    private var selectionBar: some View {
        HStack {
            Button(selection.count == model.notifications.count ? strings.deselectAll : strings.selectAll) {
                if selection.count == model.notifications.count {
                    selection.removeAll()
                } else {
                    selection = Set(model.notifications.map(\.id))
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)

            Spacer(minLength: 12)

            Button(role: .destructive) {
                showingDeleteSelected = true
            } label: {
                Text(selection.isEmpty ? strings.deleteSelected : "\(strings.deleteSelected) (\(selection.count))")
                    .fontWeight(.medium)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .disabled(selection.isEmpty)
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Actions

    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
        Haptics.selection()
    }

    private func endSelecting() {
        withAnimation {
            isSelecting = false
            selection.removeAll()
        }
    }

    private func deleteSelected() async {
        await model.deleteNotifications(Array(selection))
        endSelecting()
    }

    /// Reads the inbox through the client rather than `refreshNotifications()`:
    /// that method swallows the error, and this screen has to say a refresh
    /// failed. The rows still land in the model, so Profile's row and the badge
    /// stay in step.
    private func reload() async {
        // A retry from a failed first load should show the spinner again rather
        // than a frozen error page; with rows on screen, the pull has its own.
        if model.notifications.isEmpty { isLoading = true }
        defer { isLoading = false }
        do {
            model.notifications = try await model.api.notifications()
            errorMessage = nil
        } catch {
            errorMessage = describe(error)
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? APIError)?.localizedDescription ?? error.localizedDescription
    }
}

/// One message: the title, what it says, and when. The unread dot keeps its slot
/// when a row is read, so titles do not jump sideways between states.
private struct NotificationRow: View {
    let notification: AppNotification
    let strings: Strings

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 6) {
                Text(notification.title)
                    .font(.body.weight(notification.isRead ? .regular : .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 8)

                Circle()
                    .fill(.tint)
                    .frame(width: 7, height: 7)
                    .padding(.top, 6)
                    .opacity(notification.isRead ? 0 : 1)
                    .accessibilityHidden(true)

                if let date = notification.createdDate {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Text(notification.body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(notification.isRead ? strings.notificationRead : strings.notificationUnread)
    }
}

/// The full message. A row clips at two lines; a warning often runs longer, and
/// this is where it is allowed to breathe and to be selected and copied.
private struct NotificationDetail: View {
    let notification: AppNotification

    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(notification.title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.leading)

                if let date = notification.createdDate {
                    Text(date, format: .dateTime.day().month(.wide).year().hour().minute())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text(notification.body)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .navigationTitle(notification.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            // The tap and the push are one action: reaching the message is what
            // reading it means. The model updates locally first, so the row has
            // lost its dot by the time this screen is dismissed.
            await model.markNotificationRead(notification.id)
        }
    }
}
