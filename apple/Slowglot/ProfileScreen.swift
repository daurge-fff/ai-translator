import SwiftUI
import SlowglotKit

/// Settings.
///
/// The layout is the one every iPhone user already knows: a large title, then
/// grouped `List` sections with a tinted SF Symbol, a label and a control. There
/// is no container drawn by hand — the section chrome, the separators, the row
/// insets and the glass header all come from the system. Everything scales with
/// Dynamic Type because every size is a text style.
struct ProfileScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    @State private var showingSignOut = false
    @State private var document: LegalDocument?
    @State private var showingChangelog = false
    @State private var showingAdmin = false
    @State private var showingNotifications = false

    private var strings: Strings { model.strings }
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }
    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    var body: some View {
        @Bindable var preferences = preferences

        List {
            accountSection
            if case .signedIn(let profile) = model.auth.state, profile.isAdmin {
                adminSection
            }
            appearanceSection
            languageSection
            translationSection
            aboutSection
            legalSection
            signOutSection
        }
        .slowglotListChrome()
        .labelStyle(SettingsLabelStyle())
        .navigationTitle(strings.profile)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                AppearanceMenu(strings: strings)
            }
            #endif
        }
        .confirmationDialog(strings.signOutTitle, isPresented: $showingSignOut, titleVisibility: .visible) {
            Button(strings.signOut, role: .destructive) {
                model.auth.signOut()
                model.didSignOut()
            }
            Button(strings.cancel, role: .cancel) {}
        } message: {
            Text(strings.signOutMessage)
        }
        .sheet(item: $document) { doc in
            NavigationStack {
                LegalDocumentView(document: doc, strings: strings)
            }
        }
        .navigationDestination(isPresented: $showingChangelog) {
            ChangelogView(strings: strings)
        }
        .navigationDestination(isPresented: $showingAdmin) {
            AdminView(strings: strings)
        }
        .navigationDestination(isPresented: $showingNotifications) {
            NotificationsScreen(strings: strings)
        }
        .task {
            await model.checkServer()
            #if DEBUG
            if let raw = DemoFlags.document {
                document = raw.lowercased() == "terms" ? .terms : .privacy
            }
            if DemoFlags.sheet == "changelog" {
                showingChangelog = true
            }
            switch DemoFlags.screen?.lowercased() {
            case "admin": showingAdmin = true
            case "notifications": showingNotifications = true
            default: break
            }
            #endif
        }
    }

    // MARK: Account

    @ViewBuilder
    private var accountSection: some View {
        Section {
            if case .signedIn(let profile) = model.auth.state {
                AccountRow(profile: profile, strings: strings)
                LabeledContent(strings.signedInWithGoogle) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.tint)
                        .padding(.leading, 8)
                }

                NavigationLink {
                    NotificationsScreen(strings: strings)
                } label: {
                    Label {
                        Text(strings.notifications)
                    } icon: {
                        SettingsIcon(symbol: "bell.badge.fill", tint: .red)
                    }
                }
                .badge(model.unreadNotifications)
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(strings.account)
        } footer: {
            Text(strings.accountSectionFooter)
        }
    }

    private var adminSection: some View {
        Section {
            NavigationLink {
                AdminView(strings: strings)
            } label: {
                Label {
                    HStack {
                        Text(strings.adminTitle)
                        Spacer(minLength: 8)
                        Text(strings.admin)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } icon: {
                    SettingsIcon(symbol: "shield.lefthalf.filled", tint: .red)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    // MARK: Appearance

    @ViewBuilder
    private var appearanceSection: some View {
        @Bindable var preferences = preferences

        Section {
            Picker(selection: $preferences.appearance) {
                ForEach(Preferences.Appearance.allCases) { option in
                    Label(option.title(strings), systemImage: option.symbol)
                        .tag(option)
                }
            } label: {
                Label {
                    Text(strings.theme)
                } icon: {
                    SettingsIcon(symbol: "circle.lefthalf.filled", tint: .indigo)
                }
            }
            .pickerStyle(.menu)

            AccentRow(preferences: preferences, strings: strings)

            ColorPicker(selection: Binding(
                get: { preferences.accent?.color ?? preferences.customAccent },
                set: { preferences.chooseCustom($0) }
            ), supportsOpacity: false) {
                Label {
                    Text(strings.customColor)
                } icon: {
                    SettingsIcon(symbol: "eyedropper.halffull", tint: .teal)
                }
            }
        } header: {
            Text(strings.appearance)
        } footer: {
            Text(strings.appearanceSectionFooter)
        }
    }

    // MARK: Language

    /// The language is a system setting, not an in-app switch. The row states
    /// where it is and what it is set to; tapping it opens Settings.
    private var languageSection: some View {
        Section {
            LabeledContent {
                Text(strings.appLanguageValue)
                    .foregroundStyle(.secondary)
            } label: {
                Label {
                    Text(strings.appLanguage)
                } icon: {
                    SettingsIcon(symbol: "globe", tint: .blue)
                }
            }

            #if os(iOS)
            Button {
                openAppSettings()
            } label: {
                Label {
                    Text(strings.openSettings)
                } icon: {
                    SettingsIcon(symbol: "gearshape.fill", tint: .gray)
                }
            }
            #endif
        } header: {
            Text(strings.language)
        } footer: {
            Text(strings.languageSectionFooter)
        }
    }

    // MARK: Behaviour

    @ViewBuilder
    private var translationSection: some View {
        @Bindable var preferences = preferences

        Section {
            // `.switch` is the iOS switch. Without it a `Toggle` inside a `Form`
            // can render as a trailing checkmark, which reads as a checkbox.
            Toggle(isOn: $preferences.autoTranslate) {
                Label {
                    Text(strings.autoTranslate)
                } icon: {
                    SettingsIcon(symbol: "text.append", tint: .orange)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: $preferences.haptics) {
                Label {
                    Text(strings.haptics)
                } icon: {
                    SettingsIcon(symbol: "hand.tap.fill", tint: .purple)
                }
            }
            .toggleStyle(.switch)
        } header: {
            Text(strings.translation)
        } footer: {
            Text(preferences.autoTranslate ? strings.autoTranslateFooter : strings.hapticsFooter)
        }
    }

    // MARK: About

    @ViewBuilder
    private var aboutSection: some View {
        Section {
            LabeledContent {
                Text("\(version) (\(build))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .padding(.leading, 8)
            } label: {
                Label {
                    Text(strings.version)
                } icon: {
                    SettingsIcon(symbol: "info.circle.fill", tint: .gray)
                }
            }

            serverRow

            NavigationLink {
                ChangelogView(strings: strings)
            } label: {
                Label {
                    Text(strings.changelog)
                } icon: {
                    SettingsIcon(symbol: "clock.arrow.circlepath", tint: .brown)
                }
            }
            .foregroundStyle(.primary)

            NavigationLink {
                AcknowledgementsView(strings: strings)
            } label: {
                Label {
                    Text(strings.acknowledgements)
                } icon: {
                    SettingsIcon(symbol: "heart.fill", tint: .pink)
                }
            }
            .foregroundStyle(.primary)
        } header: {
            Text(strings.about)
        }
    }

    /// Reachability, with a way to re-check. A 404 on the probe path used to read
    /// as "unreachable" while every real endpoint worked.
    private var serverRow: some View {
        LabeledContent {
            HStack(spacing: 6) {
                if model.isCheckingServer {
                    ProgressView().controlSize(.mini)
                } else {
                    Circle()
                        .fill(serverColor)
                        .frame(width: 8, height: 8)
                }
                Text(serverText).foregroundStyle(.secondary)
                Button {
                    Task { await model.checkServer() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(strings.checkServer)
            }
            .padding(.leading, 8)
        } label: {
            Label {
                Text(strings.server)
            } icon: {
                SettingsIcon(symbol: "network", tint: .green)
            }
        }
    }

    private var serverColor: Color {
        switch model.serverReachable {
        case .some(true): .green
        case .some(false): .red
        case .none: .secondary
        }
    }

    private var serverText: String {
        switch model.serverReachable {
        case .some(true): strings.connected
        case .some(false): strings.offline
        case .none: "—"
        }
    }

    // MARK: Legal

    private var legalSection: some View {
        Section {
            ForEach(LegalDocument.allCases) { doc in
                NavigationLink {
                    LegalDocumentView(document: doc, strings: strings)
                } label: {
                    Label {
                        Text(doc.title(strings))
                    } icon: {
                        SettingsIcon(symbol: doc.symbol, tint: doc.tint)
                    }
                }
                .foregroundStyle(.primary)
            }
        } header: {
            Text(strings.legal)
        } footer: {
            Text(strings.legalFooter)
        }
    }

    // MARK: Sign out

    private var signOutSection: some View {
        Section {
            Button(role: .destructive) {
                showingSignOut = true
            } label: {
                Text(strings.signOut)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
        }
    }

    private func openAppSettings() {
        #if os(iOS)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
        #endif
    }
}

// MARK: - Rows

/// The coloured rounded square every Settings row starts with. Both the square
/// and the glyph follow Dynamic Type: at accessibility sizes a 28pt fixed icon
/// next to 40pt text looks like a sticker, and the system's own Settings icons
/// grow with the text.
private struct SettingsIcon: View {
    let symbol: String
    let tint: Color

    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(tint.gradient, in: .rect(cornerRadius: side * 0.25))
            .accessibilityHidden(true)
    }
}

/// The signed-in account: avatar, name, address, admin badge.
private struct AccountRow: View {
    let profile: UserProfile
    let strings: Strings

    var body: some View {
        HStack(spacing: 14) {
            AvatarView(profile: profile, size: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(profile.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(profile.email)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if profile.isAdmin {
                    Text(strings.admin.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.red.opacity(0.12), in: .rect(cornerRadius: 4))
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// The avatar. A remote image when one exists, otherwise the initials on the
/// accent colour — no placeholder rectangle.
struct AvatarView: View {
    let profile: UserProfile
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let url = profile.avatarURL {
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
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityLabel(profile.displayName)
    }

    private var initials: some View {
        Text(profile.initials)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(size * 0.18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.tint.opacity(0.15))
    }
}

/// The accent presets: real `Button`s with breathing room, and no outline drawn
/// around each dot. The selected one is marked by a ring in its own colour only,
/// which is what Settings does; a black hairline around every swatch made the
/// row look like a colour picker from another platform.
private struct AccentRow: View {
    @Bindable var preferences: Preferences
    let strings: Strings

    var body: some View {
        LabeledContent {
            // Nine swatches plus their rings do not fit beside a label on an
            // iPhone, so they scroll. A fixed row overflows the section instead,
            // which is what made the circles run past the card edge.
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Preferences.Accent.allCases) { accent in
                    Button {
                        preferences.choose(accent)
                        Haptics.selection()
                    } label: {
                        Circle()
                            .fill(accent.color)
                            .frame(width: 22, height: 22)
                            .overlay {
                                if preferences.accent == accent {
                                    // The ring lives inside a 28-point box, so
                                    // nothing is clipped by the row's height.
                                    Circle()
                                        .strokeBorder(.primary.opacity(0.55), lineWidth: 1.5)
                                        .frame(width: 28, height: 28)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accent.title(strings))
                    .accessibilityAddTraits(preferences.accent == accent ? [.isSelected] : [])
                    }
                }
                .padding(.leading, 6)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        } label: {
            Label {
                Text(strings.accent)
            } icon: {
                SettingsIcon(symbol: "paintpalette.fill", tint: .pink)
            }
        }
    }
}

/// The theme shortcut that lives in the navigation bar, so switching light and
/// dark does not need a scroll to Appearance.
struct AppearanceMenu: View {
    @Environment(Preferences.self) private var preferences
    let strings: Strings

    var body: some View {
        @Bindable var preferences = preferences

        Menu {
            Picker(strings.theme, selection: $preferences.appearance) {
                ForEach(Preferences.Appearance.allCases) { option in
                    Label(option.title(strings), systemImage: option.symbol)
                        .tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: preferences.appearance.symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(strings.theme)
    }
}
