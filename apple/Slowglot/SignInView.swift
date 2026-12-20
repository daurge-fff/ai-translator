import SwiftUI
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

            VStack(spacing: 0) {
                Spacer(minLength: 16)

                mark
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.92)

                Spacer(minLength: 20)

                pitch
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)

                Spacer(minLength: 24)

                actions
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 14)

                Spacer(minLength: 8)
            }
            .frame(maxWidth: 400)
            .padding(.horizontal, 26)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                Text("+95")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(.fill.quaternary, in: .capsule)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(strings.featureLanguages)

            VStack(spacing: 14) {
                proof(
                    symbol: "arrow.triangle.2.circlepath",
                    title: strings.featureSync
                )
                proof(
                    symbol: "globe.badge.chevron.backward",
                    title: strings.featureLanguages
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One line of evidence: a small glyph and a sentence. Two, not three — a
    /// list on a splash screen stops being read at the third item.
    private func proof(symbol: String, title: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(preferences.tint)
                .frame(width: 20)
                .padding(.top, 1)

            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 14) {
            Button {
                Task {
                    error = await model.auth.signIn()
                    if error == nil { await model.didSignIn() }
                }
            } label: {
                HStack(spacing: 12) {
                    if model.auth.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image("GoogleG")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                            .padding(6)
                            .background(.white, in: .circle)
                            .accessibilityHidden(true)
                    }

                    Text(strings.signInWithGoogle)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            .tint(preferences.tint)
            .controlSize(.large)
            .disabled(model.auth.isSigningIn || !AuthSession.isAvailable)

            consentLine
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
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
