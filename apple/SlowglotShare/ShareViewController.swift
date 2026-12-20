import UIKit
import UniformTypeIdentifiers

/// The share sheet's "Translate" action.
///
/// It has no interface of its own: it reads the selected text (or the page
/// address when the selection comes from Safari), hands it to the app through
/// the `slowglot://translate` scheme, and closes. The app then opens on the
/// translator with the text already in the field, which is the whole point of
/// the action.
final class ShareViewController: UIViewController {
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var hasOpened = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        readSelection()
    }

    // MARK: Reading

    private func readSelection() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            finish()
            return
        }

        for item in items {
            if let text = item.attributedContentText?.string, !text.isEmpty {
                open(text)
                return
            }

            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    loadText(from: provider, type: UTType.plainText.identifier)
                    return
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
                    loadText(from: provider, type: UTType.text.identifier)
                    return
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    loadText(from: provider, type: UTType.url.identifier)
                    return
                }
            }
        }

        finish()
    }

    private func loadText(from provider: NSItemProvider, type: String) {
        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, _ in
            let text: String?
            switch item {
            case let value as String:
                text = value
            case let value as URL:
                text = value.absoluteString
            case let value as Data:
                text = String(data: value, encoding: .utf8)
            default:
                text = nil
            }

            DispatchQueue.main.async {
                guard let self else { return }
                if let text, !text.isEmpty {
                    self.open(text)
                } else {
                    self.finish()
                }
            }
        }
    }

    // MARK: Handing over

    private func open(_ text: String) {
        guard !hasOpened else { return }
        hasOpened = true

        // The server rejects anything over 10 000 characters; the field is for
        // a selection, not a book. Keep the URL well inside its practical size.
        let trimmed = String(text.prefix(8_000))
        var components = URLComponents()
        components.scheme = "slowglot"
        components.host = "translate"
        components.queryItems = [URLQueryItem(name: "text", value: trimmed)]

        guard let url = components.url else {
            finish()
            return
        }

        extensionContext?.open(url) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
