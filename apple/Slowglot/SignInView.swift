import SwiftUI
import SlowglotKit

/// The sign-in gate.
///
/// A short hero, one system button, the consent line and nothing else. The
/// background is the accent colour in a very low opacity wash, which is enough
/// to feel designed without drawing a card or a gradient mesh by hand.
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
                Spacer(minLength: 24)
                hero
                Spacer(minLength: 24)
                actions
                Spacer(minLength: 24)
            }
            .frame(maxWidth: 380)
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
            withAnimation(.smooth(duration: 0.6)) { appeared = true }
        }
    }

    /// Two soft washes of the tint, which the system renders as a solid colour
    /// with the app's own shadow-free depth. No image, no blur.
    private var background: some View {
        ZStack {
            Color.slowglotCanvas
            RadialGradient(
                colors: [preferences.tint.opacity(0.22), .clear],
                center: .init(x: 0.5, y: 0.18),
                startRadius: 10,
                endRadius: 420
            )
            RadialGradient(
                colors: [preferences.tint.opacity(0.10), .clear],
                center: .init(x: 0.2, y: 0.95),
                startRadius: 10,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
    }

    private var hero: some View {
        VStack(spacing: 14) {
            Image(systemName: "character.bubble.fill")
                .font(.system(size: 60))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(preferences.tint)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(strings.signInTitle)
                    .font(.largeTitle.bold())
                Text(strings.signInSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .offset(y: appeared ? 0 : 8)
        .opacity(appeared ? 1 : 0)
    }

    private var actions: some View {
        VStack(spacing: 18) {
            Button {
                Task {
                    error = await model.auth.signIn()
                    if error == nil { await model.didSignIn() }
                }
            } label: {
                HStack(spacing: 9) {
                    if model.auth.isSigningIn {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "g.circle.fill")
                    }
                    Text(strings.signInWithGoogle)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(model.auth.isSigningIn || !AuthSession.isAvailable)

            // The consent line the stores and the law both expect, with the two
            // documents one tap away.
            consentLine
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .offset(y: appeared ? 0 : 12)
        .opacity(appeared ? 1 : 0)
    }

    private var consentLine: some View {
        var text = Text(strings.consentPrefix)
        text = text + Text(strings.consentTerms).bold().underline()
        text = text + Text(strings.consentAnd)
        text = text + Text(strings.consentPrivacy).bold().underline()
        text = text + Text(strings.consentSuffix)

        return text
            .environment(\.openURL, OpenURLAction { url in
                // The links are not real URLs: they open the document sheets.
                switch url.absoluteString {
                case "slowglot://terms": document = .terms
                case "slowglot://privacy": document = .privacy
                default: break
                }
                return .handled
            })
            .overlay(alignment: .bottom) {
                // Invisible tappable areas over the two bold fragments, so the
                // consent line stays one wrapping paragraph.
                HStack(spacing: 6) {
                    Button(strings.consentTerms) { document = .terms }
                        .buttonStyle(.borderless)
                    Button(strings.consentPrivacy) { document = .privacy }
                        .buttonStyle(.borderless)
                }
                .font(.footnote.weight(.semibold))
                .opacity(0.001)
            }
            .overlay(alignment: .bottomTrailing) {
                EmptyView()
            }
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
