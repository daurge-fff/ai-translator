import SwiftUI
import SlowglotKit

/// Recent commits from the repository, as cards.
///
/// A changelog is read, not scanned: each entry gets its subject at reading
/// size, the body of the message when there is one, and a footer with the date,
/// the size of the change and the hash. The list keeps the last good answer on
/// disk, because old commits never change — only new ones arrive.
struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss
    let strings: Strings

    @State private var commits: [Commit] = []
    @State private var isLoading = true
    /// `nil` while the request is in flight, then the reason nothing is shown.
    @State private var failure: Failure?

    enum Failure {
        /// GitHub allows 60 unauthenticated requests an hour from one address.
        case rateLimited
        case unavailable
    }

    /// Commits are immutable, so the cache never has to be invalidated: it is
    /// merged by hash and the newest entry wins.
    private static let cacheKey = "changelog.cache.v2"

    struct Commit: Codable, Identifiable {
        struct Author: Codable {
            let name: String?
            let date: String?
        }
        struct Inner: Codable {
            let message: String
            let author: Author?
        }

        let sha: String
        let htmlURL: String
        let commit: Inner
        /// Present only when the commit was requested with stats.
        var stats: Stats?

        struct Stats: Codable {
            let total: Int
            let additions: Int
            let deletions: Int
        }

        var id: String { sha }
        var shortSHA: String { String(sha.prefix(7)) }

        var title: String {
            commit.message.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        }

        /// The message body, its leading dash-bullets flattened to sentences so
        /// the card does not become a nested list.
        var details: String? {
            let rest = commit.message
                .split(separator: "\n", maxSplits: 1)
                .dropFirst()
                .joined(separator: " ")
                .replacingOccurrences(of: " - ", with: ". ")
                .replacingOccurrences(of: "  ", with: " ")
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
                list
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

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if failure == .rateLimited {
                    inlineNotice
                }

                ForEach(commits) { commit in
                    card(commit)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(.background)
        .scrollBounceBehavior(.basedOnSize)
    }

    /// A card, not a list row: a subject, a body when there is one, and a footer
    /// with the facts. The metadata is the small print, not a row of badges.
    private func card(_ commit: Commit) -> some View {
        Link(destination: URL(string: commit.htmlURL) ?? URL(string: "https://github.com")!) {
            VStack(alignment: .leading, spacing: 8) {
                Text(commit.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if let details = commit.details {
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                footer(commit)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.fill.quaternary, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func footer(_ commit: Commit) -> some View {
        HStack(spacing: 10) {
            if let date = commit.date {
                Text(date, format: .dateTime.day().month(.abbreviated).year())
                    .foregroundStyle(.secondary)
            }

            if let stats = commit.stats {
                Text("\(stats.total) \(stats.total == 1 ? "file" : "files")")
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    Text("+\(stats.additions)")
                        .foregroundStyle(.green)
                    Text("−\(stats.deletions)")
                        .foregroundStyle(.red)
                }
                .monospacedDigit()
            }

            Spacer(minLength: 0)

            Text(commit.shortSHA)
                .monospaced()
                .foregroundStyle(.tertiary)
        }
        .font(.caption)
    }

    private var inlineNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hourglass")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Showing saved entries")
                    .font(.footnote.weight(.medium))
                Text("GitHub limits anonymous requests per hour. New commits appear here when the limit resets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 14))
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

    // MARK: Loading

    private func load() async {
        isLoading = true
        failure = nil
        defer { isLoading = false }

        // Show what is known before the network answers: old commits are final,
        // so there is never a reason to hide them behind a spinner.
        let cached = loadCache()
        if commits.isEmpty, !cached.isEmpty { commits = cached }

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
                failure = (status == 403 || status == 429) ? .rateLimited : .unavailable
                return
            }
            let fresh = try JSONDecoder().decode([Commit].self, from: data)
            guard !fresh.isEmpty else {
                failure = .unavailable
                return
            }

            // Merge: keep cached rows the response did not include, and keep the
            // stats already fetched for hashes that were seen before.
            let known = Dictionary(uniqueKeysWithValues: cached.map { ($0.sha, $0) })
            commits = fresh.map { commit in
                var merged = commit
                if merged.stats == nil { merged.stats = known[commit.sha]?.stats }
                return merged
            } + cached.filter { old in !fresh.contains { $0.sha == old.sha } }

            saveCache()
            await loadStats()
        } catch {
            failure = .unavailable
        }
    }

    /// One extra request per commit. Old ones are already cached, so after the
    /// first run this costs nothing.
    private func loadStats() async {
        let missing = commits.indices.filter { commits[$0].stats == nil }.prefix(10)
        for index in missing {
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
        saveCache()
    }

    private struct CommitDetail: Decodable {
        let stats: Commit.Stats?
    }

    private func saveCache() {
        guard let data = try? JSONEncoder().encode(commits) else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
    }

    private func loadCache() -> [Commit] {
        guard let data = UserDefaults.standard.data(forKey: Self.cacheKey) else { return [] }
        return (try? JSONDecoder().decode([Commit].self, from: data)) ?? []
    }
}
