import SwiftUI
import SlowglotKit

/// Recent commits from the repository — the changelog without a second copy of
/// the history to maintain.
///
/// Each entry shows the subject, the date, and how many files and lines the
/// commit touched. A list of bare subject lines says nothing about the size of a
/// change; the stats make a refactor look different from a typo fix.
struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss
    let strings: Strings

    @State private var commits: [Commit] = []
    @State private var isLoading = true
    /// `nil` while the request is in flight, then the reason nothing is shown.
    @State private var failure: Failure?

    enum Failure {
        /// GitHub allows 60 unauthenticated requests an hour from one address. A
        /// shared network reaches that easily, and it is not an outage.
        case rateLimited
        case unavailable
    }

    /// The last list that loaded, so a rate-limited request still shows history
    /// instead of an empty screen.
    private static let cacheKey = "changelog.cache"

    struct Commit: Decodable, Identifiable {
        struct Author: Decodable {
            let name: String?
            let date: String?
        }
        struct Inner: Decodable {
            let message: String
            let author: Author?
        }

        let sha: String
        let htmlURL: String
        let commit: Inner
        /// Present only when the commit was requested with stats.
        var stats: Stats?

        struct Stats: Decodable {
            let total: Int
            let additions: Int
            let deletions: Int
        }

        var id: String { sha }
        var shortSHA: String { String(sha.prefix(7)) }

        /// The subject line, which is what a changelog entry is.
        var title: String {
            commit.message.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        }

        /// Everything after the subject, collapsed to one paragraph.
        var details: String? {
            let rest = commit.message
                .split(separator: "\n", maxSplits: 1)
                .dropFirst()
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.isEmpty ? nil : rest
        }

        var date: Date? { commit.author?.date.flatMap(ISODate.parse) }

        enum CodingKeys: String, CodingKey {
            case sha, commit, stats
            case htmlURL = "html_url"
        }
    }

    var body: some View {
        Group {
            if isLoading && commits.isEmpty {
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if commits.isEmpty {
                emptyState
            } else {
                List(commits) { commit in
                    Link(destination: URL(string: commit.htmlURL) ?? URL(string: "https://github.com")!) {
                        row(commit)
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

    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                failure == .rateLimited ? "GitHub is rate limiting" : "Changelog unavailable",
                systemImage: failure == .rateLimited ? "hourglass" : "cloud.slash"
            )
        } description: {
            Text(failure == .rateLimited
                 ? "GitHub allows a limited number of anonymous requests per hour from one address. The list comes back on its own."
                 : "The list comes from GitHub. Check the connection and try again.")
        } actions: {
            Button(strings.retry) { Task { await load() } }
        }
    }

    private func row(_ commit: Commit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(commit.title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if let details = commit.details {
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 10) {
                if let date = commit.date {
                    Label {
                        Text(date, format: .dateTime.day().month().year())
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }

                if let stats = commit.stats {
                    Label {
                        Text("\(stats.total) files")
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }

                    Text("+\(stats.additions)")
                        .foregroundStyle(.green)
                    Text("−\(stats.deletions)")
                        .foregroundStyle(.red)
                }

                Spacer(minLength: 4)

                Text(commit.shortSHA)
                    .monospaced()
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    // MARK: Loading

    private func load() async {
        isLoading = true
        failure = nil
        defer { isLoading = false }

        // Show the last good list while the request is in flight, so reopening
        // the screen is instant instead of a spinner.
        if commits.isEmpty { commits = loadCache() }

        var components = URLComponents(string: "https://api.github.com/repos/daurge-fff/ai-translator/commits")!
        components.queryItems = [
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "sha", value: "main"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                // 403 from GitHub means the hourly anonymous quota, not an
                // outage; the wording matters because the fix is to wait.
                failure = (status == 403 || status == 429) ? .rateLimited : .unavailable
                return
            }
            let fresh = try JSONDecoder().decode([Commit].self, from: data)
            guard !fresh.isEmpty else {
                failure = .unavailable
                return
            }
            commits = fresh
            saveCache(data)
            await loadStats()
        } catch {
            failure = .unavailable
        }
    }

    /// One extra request per commit, so they load after the list is on screen.
    private func loadStats() async {
        for index in commits.indices.prefix(10) {
            let sha = commits[index].sha
            guard let url = URL(string: "https://api.github.com/repos/daurge-fff/ai-translator/commits/\(sha)") else { continue }
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 15
            guard
                let (data, response) = try? await URLSession.shared.data(for: request),
                (response as? HTTPURLResponse)?.statusCode == 200,
                let detail = try? JSONDecoder().decode(CommitDetail.self, from: data)
            else { continue }
            if let position = commits.firstIndex(where: { $0.sha == sha }) {
                commits[position].stats = detail.stats
            }
        }
    }

    private struct CommitDetail: Decodable {
        let stats: Commit.Stats?
    }

    private func saveCache(_ data: Data) {
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
    }

    private func loadCache() -> [Commit] {
        guard let data = UserDefaults.standard.data(forKey: Self.cacheKey) else { return [] }
        return (try? JSONDecoder().decode([Commit].self, from: data)) ?? []
    }
}
