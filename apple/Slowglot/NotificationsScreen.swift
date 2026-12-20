import SwiftUI
import SlowglotKit

/// The account's inbox: warnings, ban explanations and anything else the
/// server sent to this person.
///
/// The rows are the system's `List` rows with a plain SF Symbol; unread is a
/// dot and a heavier title, which is the shape people already know from Mail.
/// Opening a message is what marks it read, so there is no "mark read" tap
/// target to miss.
struct NotificationsScreen: View {
    let strings: Strings

    @Environment(AppModel.self) private var model

    /// Starts `true`: the first frame has no rows yet, and announcing an empty
    /// inbox before the first answer would be wrong.
    @State private var isLoading = true
    @State private var isMarkingAll = false
    @State private var errorMessage: String?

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
                NavigationLink {
                    NotificationDetail(notification: notification)
                } label: {
                    NotificationRow(notification: notification, strings: strings)
                }
            }
        }
        .slowglotListChrome()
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
            // Reading is not destructive, so it needs no confirmation — only a
            // button that appears when there is something to read.
            if model.unreadNotifications > 0 {
                Button(strings.markAllRead) {
                    Task { await markAllRead() }
                }
                .disabled(isMarkingAll)
            }
        }
    }

    // MARK: Actions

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

    private func markAllRead() async {
        isMarkingAll = true
        defer { isMarkingAll = false }
        await model.markAllNotificationsRead()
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
