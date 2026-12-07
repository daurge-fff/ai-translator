import SwiftUI
import SlowglotKit

/// The sign-in gate.
///
/// The layout is deliberately plain: the mark, one sentence about what the app
/// does, one button, and the consent line. Nothing is decorated, because a
/// first screen has one job — say what this is and offer the only way in.
///
/// The background is the page colour with one soft wash of the accent behind the
/// mark. It used to be a strong radial gradient, which made the button
/// disappear into its own tint on a bright accent.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Binding var error: String?

    @State private var document: LegalDocument?
    @State private var appeared = false

    private var strings: Strings { model.strings }

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                Spacer(minLength: 32)

                header
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)

                Spacer(minLength: 40)

                actions
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 14)

                Spacer(minLength: 28)
            }
            .frame(maxWidth: 360)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(item: $document) { doc in
            NavigationStack {
                LegalDocumentView(document: doc, strings: strings)
            }
        }
        .alert(strings.error, isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button(strings.notNow, role: .cancel) { error = nil }
        } message: {
            Text(error ?? "")
        }
        .onAppear {
            withAnimation(.smooth(duration: 0.5)) { appeared = true }
        }
    }

    // MARK: Background

    private var background: some View {
        ZStack {
            Color.slowglotCanvas
            // One wash, light enough that a filled button still stands out.
            RadialGradient(
                colors: [preferences.tint.opacity(0.07), .clear],
                center: .init(x: 0.5, y: 0.26),
                startRadius: 8,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 18) {
            Image(systemName: "character.bubble.fill")
                .font(.system(size: 52))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(preferences.tint)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(strings.signInTitle)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))

                Text(strings.signInSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 16) {
            Button {
                Task {
                    error = await model.auth.signIn()
                    if error == nil { await model.didSignIn() }
                }
            } label: {
                HStack(spacing: 10) {
                    if model.auth.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        // A white plate behind the mark: it is the one element on
                        // the button that must stay legible on every accent.
                        GoogleMark(size: 18)
                            .padding(3)
                            .background(.white, in: .circle)
                    }

                    Text(strings.signInWithGoogle)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .buttonStyle(.glassProminent)
            .tint(preferences.tint)
            .controlSize(.large)
            .disabled(model.auth.isSigningIn || !AuthSession.isAvailable)

            consentLine
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The consent paragraph. The two documents are real markdown links inside
    /// the sentence, so they wrap with the text and are tappable in place.
    private var consentLine: some View {
        Text(consentMarkdown)
            .tint(.accentColor)
            .environment(\.openURL, OpenURLAction { url in
                switch url.absoluteString {
                case LegalDocument.terms.link: document = .terms
                case LegalDocument.privacy.link: document = .privacy
                default: return .systemAction
                }
                return .handled
            })
    }

    private var consentMarkdown: AttributedString {
        let terms = "[**\(strings.consentTerms)**](\(LegalDocument.terms.link))"
        let privacy = "[**\(strings.consentPrivacy)**](\(LegalDocument.privacy.link))"
        let raw = strings.consentPrefix + terms + strings.consentAnd + privacy + strings.consentSuffix

        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return attributed
        }
        return AttributedString(raw.replacingOccurrences(of: "**", with: ""))
    }
}

/// Acknowledgements: the third-party code, spelled out.
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss
    let strings: Strings

    var body: some View {
        List {
            Section {
                LabeledContent("GoogleSignIn-iOS", value: "10.1.0")
                LabeledContent("AppAuth-iOS", value: "transitive")
                LabeledContent("SwiftUI, SwiftData, Foundation", value: "Apple")
            } footer: {
                Text("GoogleSignIn-iOS and AppAuth are licensed under the Apache License 2.0. No other third-party code is linked into the app. The interface uses SF Symbols, which are Apple's.")
            }
        }
        .slowglotListChrome()
        .navigationTitle(strings.acknowledgements)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(strings.done) { dismiss() }
            }
        }
    }
}
