import SwiftUI
import AuthenticationServices
import SlowglotKit

/// The sign-in gate.
///
/// Three zones, weighted like a poster: the mark owns the top third, the pitch
/// owns the middle, and the only action sits at thumb height. The mark is the
/// app's own glyph on a soft disc of the accent, the language row is real flags
/// rather than a claim, and the whole column is capped so it does not stretch on
/// a large screen.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.colorScheme) private var colorScheme
    @Binding var error: String?

    @State private var document: LegalDocument?
    @State private var appeared = false

    private var strings: Strings { model.strings }

    /// Flags shown under the pitch: the four regional variants of English, which
    /// is the feature this app has and other translators do not.
    private let flags = ["🇺🇸", "🇬🇧", "🇦🇺", "🇨🇦", "🇲🇽", "🇧🇷", "🇩🇪", "🇯🇵", "🇰🇷", "🇫🇷"]

    var body: some View {
        ZStack {
            background

            ScrollView {
                VStack(spacing: 0) {
                    mark
                        .padding(.top, 32)
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared ? 1 : 0.92)

                    pitch
                        .padding(.top, 28)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 10)

                    actions
                        .padding(.top, 34)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 14)
                }
                .frame(maxWidth: 400)
                .padding(.horizontal, 26)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(item: $document) { doc in
            NavigationStack {
                LegalDocumentView(document: doc, strings: strings)
            }
        }
        .alert(strings.signInFailedTitle, isPresented: Binding(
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

    // MARK: Background

    /// The accent as a light wash from the top, fading into the page colour. It
    /// gives the screen a direction without drawing a shape.
    private var background: some View {
        ZStack {
            Color.slowglotCanvas
            LinearGradient(
                colors: [preferences.tint.opacity(0.18), preferences.tint.opacity(0.04), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Mark

    /// The app's own icon, masked to a circle, with a soft contact shadow.
    ///
    /// It is the same image the home screen shows, so the first screen and the
    /// icon someone tapped are visibly the same app. `AppIcon` is addressable by
    /// name without duplicating the asset.
    private var mark: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [preferences.tint.opacity(0.20), preferences.tint.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 176, height: 176)
                .blur(radius: 18)

            Image("AppMark")
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: 120, height: 120)
                .clipShape(.rect(cornerRadius: 27, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 27, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        }
        .accessibilityHidden(true)
    }

    // MARK: Pitch

    private var pitch: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text(strings.signInTitle)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))

                Text(strings.signInSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Real flags. A claim about languages is weaker than showing them.
            HStack(spacing: 6) {
                ForEach(flags.prefix(6), id: \.self) { flag in
                    Text(flag)
                        .font(.title3)
                }
                Text("+200")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(.fill.quaternary, in: .capsule)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(strings.featureLanguages)
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 18) {
            // Apple's own button, when the build can sign it. On a build without
            // the capability there is no honest state for it to sit in, so the
            // space goes to the one option that works.
            if AppleSignIn.isAvailable {
                appleButton
            }

            googleButton

            Text(strings.signInFootnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            consentLine
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            #if DEBUG
            if !AppleSignIn.isAvailable {
                Text("Sign in with Apple is built in but unsigned: a personal team cannot carry the capability.")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #endif
        }
    }

    /// The system button. Apple draws it, Apple's rules apply: the dark-mode
    /// style is the outlined one so it does not read as a second solid white
    /// pill above Google.
    private var appleButton: some View {
        SignInWithAppleButton(.signIn) { request in
            request.requestedScopes = [.fullName, .email]
        } onCompletion: { result in
            handleApple(result)
        }
        .signInWithAppleButtonStyle(colorScheme == .dark ? .whiteOutline : .black)
        .frame(height: 54)
        .clipShape(.rect(cornerRadius: 14))
        .disabled(model.auth.isSigningIn)
        .accessibilityIdentifier("signInWithApple")
    }

    private var googleButton: some View {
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
                } else {
                    Image("GoogleG")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 19, height: 19)
                        .padding(5)
                        .background(.white, in: .circle)
                        .accessibilityHidden(true)
                }

                Text(strings.signInWithGoogle)
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.plain)
        .foregroundStyle(colorScheme == .dark ? .black : .white)
        .background(colorScheme == .dark ? .white : .black, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(colorScheme == .dark ? 0 : 0.12), lineWidth: 0.5)
        }
        .disabled(model.auth.isSigningIn || !AuthSession.isAvailable)
        .opacity(AuthSession.isAvailable ? 1 : 0.5)
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let failure):
            if (failure as NSError).code == ASAuthorizationError.canceled.rawValue { return }
            error = failure.localizedDescription
        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let data = credential.identityToken,
                let token = String(data: data, encoding: .utf8)
            else {
                error = "Apple did not return an identity token."
                return
            }

            let name = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
                .joined(separator: " ")

            Task {
                error = await model.auth.signInWithApple(
                    identityToken: token,
                    name: name,
                    email: credential.email
                )
                if error == nil { await model.didSignIn() }
            }
        }
    }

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

/// Whether this build was signed with the Sign in with Apple capability.
/// Personal development teams cannot sign it; a paid team can.
enum AppleSignIn {
    static var isAvailable: Bool {
        #if APPLE_SIGN_IN
        true
        #else
        false
        #endif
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
