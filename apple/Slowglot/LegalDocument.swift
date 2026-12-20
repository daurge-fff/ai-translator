import SwiftUI

/// The documents the Profile screen links to, and the view that renders one.
enum LegalDocument: String, CaseIterable, Identifiable {
    case privacy, terms

    var id: String { rawValue }

    func title(_ strings: Strings) -> String {
        switch self {
        case .privacy: strings.privacyPolicy
        case .terms: strings.terms
        }
    }

    func body(_ strings: Strings) -> String {
        switch self {
        case .privacy: strings.privacyDocument
        case .terms: strings.termsDocument
        }
    }

    var symbol: String {
        switch self {
        case .privacy: "hand.raised.fill"
        case .terms: "doc.text.fill"
        }
    }

    /// The URL the consent paragraph links to. It is never loaded — the app
    /// intercepts it and opens the document sheet — but it has to be a URL for
    /// the text to be a link.
    var link: String {
        switch self {
        case .privacy: "https://vitiaz.dev/privacy.html"
        case .terms: "https://vitiaz.dev/terms.html"
        }
    }

    var tint: Color {
        switch self {
        case .privacy: .blue
        case .terms: .gray
        }
    }
}

/// Renders a document as readable prose.
///
/// The source is hard-wrapped at about 76 columns and separates paragraphs and
/// headings with a blank line, so the parse is: split on blank lines, then decide
/// whether a block is a heading by its shape. Joining lines inside a block is
/// what keeps a sentence from breaking in the middle on a narrow window.
struct LegalDocumentView: View {
    let document: LegalDocument
    let strings: Strings

    @Environment(\.dismiss) private var dismiss

    private enum Block: Identifiable {
        case title(String)
        case heading(String)
        case paragraph(String)

        var id: String {
            switch self {
            case .title(let text), .heading(let text), .paragraph(let text): text
            }
        }
    }

    private var blocks: [Block] {
        let raw = document.body(strings)
        let chunks = raw
            .components(separatedBy: "\n\n")
            .map { chunk in
                chunk
                    .split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            }
            .filter { !$0.isEmpty }

        return chunks.enumerated().map { index, text in
            if index == 0 { return .title(text) }
            // A heading is short, has no closing period, and does not read as a
            // sentence. Everything else is body copy.
            let words = text.split(separator: " ").count
            let isHeading = words <= 8 && !text.hasSuffix(".") && !text.hasSuffix(":")
            return isHeading ? .heading(text) : .paragraph(text)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(blocks) { block in
                    switch block {
                    case .title(let text):
                        Text(text)
                            .font(.largeTitle.bold())
                            .padding(.bottom, 16)
                    case .heading(let text):
                        Text(text)
                            .font(.headline)
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                    case .paragraph(let text):
                        Text(text)
                            .font(.body)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 10)
                    }
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(.background)
        .navigationTitle(document.title(strings))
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
