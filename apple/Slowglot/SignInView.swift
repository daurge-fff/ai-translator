import SwiftUI
import SlowglotKit

/// The sign-in gate.
///
/// One system button, the app's own explanation, and the system's own progress
/// and error presentation. The whole block is centred as a unit rather than
/// spread by flexible spacers, so a tall window does not push the button to the
/// floor.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Binding var error: String?

    private var strings: Strings { preferences.strings }

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                Image(systemName: "character.bubble.fill")
                    .font(.system(size: 56))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text(strings.signInTitle)
                    .font(.largeTitle.bold())

                Text(strings.signInSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 12) {
                Button {
                    Task {
                        error = await model.auth.signIn()
                        if error == nil { await model.didSignIn() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if model.auth.isSigningIn {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "g.circle.fill")
                        }
                        Text(strings.signInWithGoogle)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(model.auth.isSigningIn || !AuthSession.isAvailable)

                Text(strings.signInFooter)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 340)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .alert(strings.error, isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button(strings.notNow, role: .cancel) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }
}

/// Privacy text. Deliberately short and concrete: what leaves the device, what
/// does not.
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var preferences

    var body: some View {
        List {
            Section {
                Text("""
                Slowglot sends the text you type, the languages and the situation you describe to the translation server at translator.clearn.top. The server forwards them to the model provider, which returns the translation. Nothing else leaves the device.

                Your history, situations and preferences are stored locally. They are not synced, and deleting the app deletes them.

                The only credentials kept are a Google identity token and a random device identifier, both in the system keychain. The token authenticates requests; the identifier lets the server apply a ban to a device rather than to an account.
                """)
                .font(.callout)
            }

            Section("Kept on the server") {
                Text("""
                The account email from the Google token, the device identifier, and the texts you ask to translate, for as long as the service keeps request logs. Ban records name either an email or a device identifier.
                """)
                .font(.callout)
            }
        }
        .slowglotListChrome()
        .navigationTitle(preferences.strings.privacyPolicy)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(preferences.strings.done) { dismiss() }
            }
        }
    }
}

/// Acknowledgements: the one third-party dependency, spelled out.
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var preferences

    var body: some View {
        List {
            Section {
                LabeledContent("GoogleSignIn-iOS", value: "10.1.0")
                LabeledContent("AppAuth-iOS", value: "transitive")
                LabeledContent("SwiftData, SwiftUI, Foundation", value: "Apple")
            } footer: {
                Text("GoogleSignIn-iOS and AppAuth are licensed under the Apache License 2.0. No other third-party code is linked into the app.")
            }
        }
        .slowglotListChrome()
        .navigationTitle(preferences.strings.acknowledgements)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(preferences.strings.done) { dismiss() }
            }
        }
    }
}
