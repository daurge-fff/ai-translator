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
    @State private var showingPrivacy = false
    @State private var showingChangelog = false
    @State private var showingAcknowledgements = false

    /// Custom colour picked from the picker, mirrored into a `Binding` so the
    /// screen does not need a second observable.
    @State private var customColor: Color = .blue

    private var strings: Strings { preferences.strings }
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
                adminSection(profile: profile)
            }
            appearanceSection
            languageSection
            translationSection
            aboutSection
            signOutSection
        }
        .slowglotListChrome()
        .navigationTitle(strings.profile)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                AppearanceMenu()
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
        .sheet(isPresented: $showingPrivacy) {
            NavigationStack { PrivacyPolicyView() }
        }
        .sheet(isPresented: $showingChangelog) {
            NavigationStack { ChangelogView() }
        }
        .sheet(isPresented: $showingAcknowledgements) {
            NavigationStack { AcknowledgementsView() }
        }
        .onAppear { customColor = preferences.tint }
    }

    // MARK: Account

    @ViewBuilder
    private var accountSection: some View {
        Section {
            if case .signedIn(let profile) = model.auth.state {
                AccountRow(profile: profile)
                LabeledContent(strings.signedInWithGoogle) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.tint)
                }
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

    private func adminSection(profile: UserProfile) -> some View {
        Section {
            NavigationLink {
                AdminView()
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
        }
    }

    // MARK: Appearance

    @ViewBuilder
    private var appearanceSection: some View {
        @Bindable var preferences = preferences

        Section {
            // A menu Picker, not a segmented control: the system renders it as a
            // trailing value with a chevron, exactly like Settings.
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

            // Presets as a row of colour dots; the picker below opens the full
            // system colour panel for anything else.
            LabeledContent {
                AccentSwatches(selection: $preferences.customAccent, preset: $preferences.accent)
            } label: {
                Label {
                    Text(strings.accent)
                } icon: {
                    SettingsIcon(symbol: "paintpalette.fill", tint: .pink)
                }
            }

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

    @ViewBuilder
    private var languageSection: some View {
        @Bindable var preferences = preferences

        Section {
            Picker(selection: $preferences.interfaceLanguage) {
                ForEach(Preferences.InterfaceLanguage.allCases) { language in
                    Text(language.title(strings, in: preferences.interfaceLanguage))
                        .tag(language)
                }
            } label: {
                Label {
                    Text(strings.appLanguage)
                } icon: {
                    SettingsIcon(symbol: "globe", tint: .blue)
                }
            }
            .pickerStyle(.menu)
        } header: {
            Text(strings.language)
        } footer: {
            Text(strings.languageSectionFooter)
        }
    }

    // MARK: Translation behaviour

    @ViewBuilder
    private var translationSection: some View {
        @Bindable var preferences = preferences

        Section {
            Toggle(isOn: $preferences.autoTranslate) {
                Label {
                    Text(strings.autoTranslate)
                } icon: {
                    SettingsIcon(symbol: "text.append", tint: .orange)
                }
            }

            Toggle(isOn: $preferences.haptics) {
                Label {
                    Text(strings.haptics)
                } icon: {
                    SettingsIcon(symbol: "hand.tap.fill", tint: .purple)
                }
            }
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
            } label: {
                Label {
                    Text(strings.version)
                } icon: {
                    SettingsIcon(symbol: "info.circle.fill", tint: .gray)
                }
            }

            Button { showingPrivacy = true } label: {
                LabeledContent(strings.privacyPolicy) {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            Button { showingChangelog = true } label: {
                LabeledContent(strings.changelog) {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            Button { showingAcknowledgements = true } label: {
                LabeledContent(strings.acknowledgements) {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            LabeledContent(strings.server) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(serverColor)
                        .frame(width: 8, height: 8)
                    Text(serverText).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(strings.about)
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
}

// MARK: - Rows

/// The coloured rounded square every Settings row starts with.
private struct SettingsIcon: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(tint.gradient, in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}

/// The signed-in account: avatar, name, address, admin badge.
private struct AccountRow: View {
    let profile: UserProfile
    @Environment(Preferences.self) private var preferences

    var body: some View {
        HStack(spacing: 14) {
            AvatarView(profile: profile, size: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(profile.email)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if profile.isAdmin {
                    Text(preferences.strings.admin.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.red.opacity(0.12), in: .rect(cornerRadius: 4))
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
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
        .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityLabel(profile.displayName)
    }

    private var initials: some View {
        Text(profile.initials)
            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.tint.opacity(0.14))
    }
}

/// The accent preset row: real `Button`s with a selection ring, laid out inside
/// the row the system already provides.
private struct AccentSwatches: View {
    @Binding var selection: Color
    @Binding var preset: Preferences.Accent?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Preferences.Accent.allCases) { accent in
                Button {
                    preset = accent
                    selection = accent.color
                } label: {
                    Circle()
                        .fill(accent.color)
                        .frame(width: 22, height: 22)
                        .overlay {
                            Circle()
                                .strokeBorder(.primary.opacity(0.18), lineWidth: 0.5)
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(.background, lineWidth: 2)
                                .padding(-3)
                        }
                        .overlay {
                            if preset == accent {
                                Circle()
                                    .strokeBorder(accent.color, lineWidth: 1.5)
                                    .padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accent.title(.en))
            }
        }
    }
}

/// The theme shortcut that lives in the navigation bar, so switching light and
/// dark does not need a scroll to Appearance.
struct AppearanceMenu: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Menu {
            Picker(preferences.strings.theme, selection: $preferences.appearance) {
                ForEach(Preferences.Appearance.allCases) { option in
                    Label(option.title(preferences.strings), systemImage: option.symbol)
                        .tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: preferences.appearance.symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(preferences.strings.theme)
    }
}
