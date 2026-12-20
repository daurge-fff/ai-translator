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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var error: String?

    @State private var document: LegalDocument?
    @State private var appeared = false
    @State private var sample = 0
    @State private var appleNote = false

    private var strings: Strings { model.strings }

    /// What the login screen demonstrates: a request as a visitor would say it,
    /// and the answer in the region's own English. Latin script throughout —
    /// the demo should read to anyone, not just to the person who built it.
    private let samples: [Sample] = [
        Sample(flag: "🇪🇸", text: "¿Dónde está la farmacia más cercana?",
               answer: "Where's the nearest pharmacy?", answerFlag: "🇺🇸"),
        Sample(flag: "🇫🇷", text: "Pourriez-vous parler un peu plus lentement ?",
               answer: "Could you speak a little slower?", answerFlag: "🇬🇧"),
        Sample(flag: "🇩🇪", text: "Ich hätte gern einen Tisch für zwei.",
               answer: "I'd like a table for two.", answerFlag: "🇦🇺"),
    ]

    private struct Sample: Sendable {
        let flag: String
        let text: String
        let answer: String
        let answerFlag: String
    }

    private var current: Sample { samples[sample % samples.count] }

    var body: some View {
        ZStack {
            background

            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                    header
                        .padding(.top, 26)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 12)

                    demo
                        .padding(.top, 32)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 18)

                    actions
                        .padding(.top, 30)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 22)
                }
                    .frame(maxWidth: 380)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: proxy.size.height, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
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
            withAnimation(.smooth(duration: 0.55)) { appeared = true }
        }
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4.2))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.5)) {
                    sample = (sample + 1) % samples.count
                }
            }
        }
    }

    // MARK: Background

    /// A single quiet gradient. Nothing moves: the screen has one job, and a
    /// drifting light behind it competes with the only thing to read.
    private var background: some View {
        ZStack {
            Color.slowglotCanvas

            LinearGradient(
                colors: [
                    preferences.tint.opacity(colorScheme == .dark ? 0.28 : 0.16),
                    preferences.tint.opacity(0.04),
                    .clear,
                ],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 12) {
            Image("AppMark")
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: 76, height: 76)
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.22), radius: 14, y: 8)
                .accessibilityHidden(true)

            VStack(spacing: 5) {
                Text(strings.signInTitle)
                    .font(.system(.title, design: .rounded, weight: .bold))

                Text(strings.signInSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: The demonstration

    /// A small, honest picture of what the app does: the message as typed, the
    /// answer as it comes back, and the situation arrow between them.
    private var demo: some View {
        VStack(alignment: .leading, spacing: 12) {
            bubble(
                flag: current.flag,
                text: current.text,
                tinted: false
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(preferences.tint)
                    .padding(7)
                    .background(preferences.tint.opacity(0.14), in: .circle)

                Rectangle()
                    .fill(.separator.opacity(0.5))
                    .frame(height: 0.5)

                Text("situation · casual")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .accessibilityHidden(true)

            bubble(
                flag: current.answerFlag,
                text: current.answer,
                tinted: true
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .background(.regularMaterial, in: .rect(cornerRadius: 26))
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.08 : 0.4), lineWidth: 0.5)
        }
        .animation(.smooth(duration: 0.45), value: sample)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(current.text) — \(current.answer)")
    }

    private func bubble(flag: String, text: String, tinted: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if !tinted {
                Text(flag)
                    .font(.callout)
            }

            Text(text)
                .font(.callout)
                .foregroundStyle(tinted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)

            if tinted {
                Text(flag)
                    .font(.callout)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            if tinted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [preferences.tint, preferences.tint.opacity(0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.fill.quaternary)
            }
        }
        .id(text)
        .transition(.blurReplace)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 14) {
            appleButton

            if appleNote, !AppleSignIn.isAvailable {
                Text("Apple ID sign-in turns on when the app is built with the paid developer program. Everything else works now.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.blurReplace)
            }

            googleButton

            Text(strings.signInFootnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            consentLine
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Apple's own button when the build carries the capability; an identical
    /// pill when it does not, so the screen still shows the option instead of a
    /// hole, and says what it needs rather than failing behind a system sheet.
    @ViewBuilder
    private var appleButton: some View {
        if AppleSignIn.isAvailable {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 54)
            .clipShape(.rect(cornerRadius: 14))
            .disabled(model.auth.isSigningIn)
            .accessibilityIdentifier("signInWithApple")
        } else {
            Button {
                withAnimation(.smooth(duration: 0.3)) { appleNote.toggle() }
                Haptics.selection()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 19, weight: .medium))
                    Text("Sign in with Apple")
                        .font(.system(size: 19, weight: .semibold))
                }
                .foregroundStyle(colorScheme == .dark ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(colorScheme == .dark ? .white : .black, in: .rect(cornerRadius: 14))
                .contentShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Unavailable until the app is built with the paid developer program")
        }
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
                    .font(.system(size: 19, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(colorScheme == .dark ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.background))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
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
