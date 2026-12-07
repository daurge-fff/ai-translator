import SwiftUI
import SlowglotKit

/// Recent commits from the repository — the changelog without a second copy of
/// the history to maintain. GitHub's own REST API, no key, read-only.
struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var preferences

    @State private var commits: [Commit] = []
    @State private var isLoading = true
    @State private var failed = false

    private var strings: Strings { preferences.strings }

    struct Commit: Decodable, Identifiable {
        struct Author: Decodable { let name: String?; let date: String? }
        struct Inner: Decodable { let message: String; let author: Author? }

        let sha: String
        let htmlURL: String
        let commit: Inner

        var id: String { sha }
        var shortSHA: String { String(sha.prefix(7)) }
        var title: String { commit.message.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? "" }
        var date: Date? { commit.author?.date.flatMap(ISODate.parse) }

        enum CodingKeys: String, CodingKey {
            case sha, commit
            case htmlURL = "html_url"
        }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if failed || commits.isEmpty {
                ContentUnavailableView {
                    Label("Changelog unavailable", systemImage: "cloud.slash")
                } description: {
                    Text("The list comes from GitHub. Check the connection and try again.")
                } actions: {
                    Button(strings.retry) { Task { await load() } }
                }
            } else {
                List(commits) { commit in
                    Link(destination: URL(string: commit.htmlURL) ?? URL(string: "https://github.com")!) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(commit.title)
                                .font(.body)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            HStack(spacing: 6) {
                                Text(commit.shortSHA).monospaced()
                                if let date = commit.date {
                                    Text(date, format: .dateTime.day().month().year())
                                }
                                if let name = commit.commit.author?.name {
                                    Text("·")
                                    Text(name)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .slowglotListChrome()
            }
        }
        .navigationTitle(strings.changelog)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(strings.done) { dismiss() }
            }
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        failed = false
        defer { isLoading = false }

        var components = URLComponents(string: "https://api.github.com/repos/daurge-fff/ai-translator/commits")!
        components.queryItems = [
            URLQueryItem(name: "per_page", value: "50"),
            URLQueryItem(name: "sha", value: "main"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                failed = true
                return
            }
            commits = try JSONDecoder().decode([Commit].self, from: data)
        } catch {
            failed = true
        }
    }
}
