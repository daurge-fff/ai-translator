import SwiftUI
import SlowglotKit

/// The picture a shared translation becomes: 1200×675, horizontal, so it lands
/// in a chat as a wide card rather than a tall screenshot.
///
/// Two languages at the top, the sentence as it was written, the answer under
/// it, and the situation that shaped the answer. Dark on purpose: the image
/// should not change with the sender's theme.
struct TranslationShareCard: View {
    let source: String
    let translation: String
    let sourceLanguage: Language
    let targetLanguage: Language
    let situation: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image("AppMark")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Slowglot")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Text("translator.clearn.top")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.42))
                }

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    language(sourceLanguage)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                    language(targetLanguage)
                }
            }

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 16) {
                Text(source)
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .top, spacing: 16) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(Color.accentColor)
                        .frame(width: 5)
                        .frame(maxHeight: .infinity)

                    Text(translation)
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(4)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 20)

            HStack(spacing: 10) {
                if !situation.isEmpty {
                    Text(situation)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.white.opacity(0.08), in: .capsule)
                }

                Spacer(minLength: 0)

                Text("The situation, not just the words")
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .padding(56)
        .frame(width: 1200, height: 675, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.09)

                RadialGradient(
                    colors: [Color.accentColor.opacity(0.28), .clear],
                    center: .init(x: 0.9, y: 0.05),
                    startRadius: 0,
                    endRadius: 700
                )
            }
        }
    }

    private func language(_ language: Language) -> some View {
        HStack(spacing: 7) {
            Text(language.flag.isEmpty ? " " : language.flag)
                .font(.system(size: 22))
            Text(language.shortName)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.white.opacity(0.08), in: .capsule)
    }
}

/// The share control on the result card: a picture when the setting allows it,
/// the bare text when the person asked for no pictures.
struct TranslationShareButton: View {
    @Environment(Preferences.self) private var preferences

    let text: String
    let source: String
    let sourceLanguage: Language
    let targetLanguage: Language
    let situation: String
    let label: String

    @State private var file: ShareFile?

    var body: some View {
        Group {
            if preferences.shareAsImage {
                Button {
                    let card = TranslationShareCard(
                        source: source,
                        translation: text,
                        sourceLanguage: sourceLanguage,
                        targetLanguage: targetLanguage,
                        situation: situation
                    )
                    .frame(width: 1200, height: 675)
                    .environment(\.colorScheme, .dark)
                    guard let url = renderShareImage(card, name: "translation") else { return }
                    file = ShareFile(url: url)
                } label: {
                    glyph
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .accessibilityLabel(label)
            } else {
                ShareLink(item: text) { glyph }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .accessibilityLabel(label)
            }
        }
        #if os(iOS)
        .sheet(item: $file) { file in
            ActivityView(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        #endif
    }

    private var glyph: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.body.weight(.medium))
            .frame(minHeight: 24)
    }
}
