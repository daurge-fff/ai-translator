import SwiftUI
import Charts
import SlowglotKit

/// Token usage over time: by hour, by day or by month, for everyone or for one
/// account.
///
/// The numbers come from the server's usage ring, which is a recent window, not
/// a billing ledger — the footer says so. The screen exists because "how much is
/// this person costing" is the question an operator asks most, and answering it
/// should not mean reading a log.
struct AdminUsageView: View {
    let strings: Strings

    @Environment(AppModel.self) private var model

    enum Bucket: String, CaseIterable, Identifiable {
        case hour, day, month
        var id: String { rawValue }

        var title: String {
            switch self {
            case .hour: "Hours"
            case .day: "Days"
            case .month: "Months"
            }
        }

        var window: String {
            switch self {
            case .hour: "Last 24 hours"
            case .day: "Last 14 days"
            case .month: "Last 12 months"
            }
        }
    }

    @State private var bucket: Bucket = .day
    @State private var account: String?
    @State private var users: [AdminUser] = []
    @State private var anchor: Date?
    @State private var series: UsageSeries?
    @State private var isLoading = true
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                Picker("Window", selection: $bucket) {
                    ForEach(Bucket.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: bucket) { _, _ in anchor = nil }

                periodMenu
                accountMenu
            }

            Section {
                totals
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                chartSection
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                Text(periodTitle)
            } footer: {
                Text("From the server's recent usage window, not a billing ledger. A restart starts the window over.")
            }
        }
        .slowglotListChrome()
        .tabBarContentInset()
        .navigationTitle("Token usage")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                AdminShareButton(filename: "usage", size: 30, cardWidth: 1200, cardHeight: 675) {
                    UsageShareCard(
                        title: periodTitle,
                        account: account ?? "All accounts",
                        series: series,
                        points: points.map { UsageShareCard.Point(label: $0.label, input: $0.input, output: $0.output) }
                    )
                    .frame(width: 1200, height: 675)
                }
            }
        }
        .task { await loadUsers() }
        .task(id: bucket) { await load() }
        .task(id: account) { await load() }
        .task(id: anchor) { await load() }
    }

    // MARK: Account filter

    /// A concrete day, month or year instead of only "the last N". The window
    /// follows the bucket: hours belong to a day, days to a month, months to a
    /// year.
    private var periodMenu: some View {
        Menu {
            Button {
                anchor = nil
            } label: {
                Label(bucket.window, systemImage: anchor == nil ? "checkmark" : "clock")
            }
            Divider()
            ForEach(periodChoices, id: \.date) { choice in
                Button {
                    anchor = choice.date
                } label: {
                    Label(choice.title, systemImage: isSamePeriod(choice.date) ? "checkmark" : "calendar")
                }
            }
        } label: {
            HStack {
                Label("Period", systemImage: "calendar")
                Spacer()
                Text(periodTitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .menuIndicator(.hidden)
        .tint(.primary)
    }

    private struct Choice {
        let date: Date
        let title: String
    }

    private var periodChoices: [Choice] {
        let calendar = Calendar(identifier: .gregorian)
        switch bucket {
        case .hour:
            return (0..<14).compactMap { offset in
                guard let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else { return nil }
                let title: String
                if offset == 0 { title = "Today" }
                else if offset == 1 { title = "Yesterday" }
                else { title = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
                return Choice(date: date, title: title)
            }
        case .day:
            return (0..<18).compactMap { offset in
                guard let date = calendar.date(byAdding: .month, value: -offset, to: Date()) else { return nil }
                return Choice(date: date, title: date.formatted(.dateTime.month(.wide).year()))
            }
        case .month:
            let year = calendar.component(.year, from: Date())
            return (0..<8).compactMap { offset in
                let value = year - offset
                guard let date = calendar.date(from: DateComponents(year: value, month: 1, day: 1)) else { return nil }
                return Choice(date: date, title: "\(value)")
            }
        }
    }

    private func isSamePeriod(_ date: Date) -> Bool {
        guard let anchor else { return false }
        let calendar = Calendar(identifier: .gregorian)
        switch bucket {
        case .hour:
            return calendar.isDate(date, inSameDayAs: anchor)
        case .day:
            return calendar.isDate(date, equalTo: anchor, toGranularity: .month)
        case .month:
            return calendar.isDate(date, equalTo: anchor, toGranularity: .year)
        }
    }

    private var periodTitle: String {
        guard let anchor else { return bucket.window }
        switch bucket {
        case .hour:
            return anchor.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .day:
            return anchor.formatted(.dateTime.month(.wide).year())
        case .month:
            return anchor.formatted(.dateTime.year())
        }
    }

    private var accountMenu: some View {
        Menu {
            Button {
                account = nil
            } label: {
                Label("All accounts", systemImage: account == nil ? "checkmark" : "person.2")
            }
            if !users.isEmpty {
                Divider()
                ForEach(users) { user in
                    Button {
                        account = user.email.isEmpty ? nil : user.email
                    } label: {
                        Label(user.display, systemImage: account == user.email ? "checkmark" : "person")
                    }
                }
            }
        } label: {
            HStack {
                Label("Account", systemImage: "person.crop.circle")
                Spacer()
                Text(account ?? "All accounts")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .menuIndicator(.hidden)
        .tint(.primary)
    }

    // MARK: Totals

    private var totals: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            AdminStatTile(
                value: compact(series?.inputTokens),
                label: "Input tokens",
                symbol: "arrow.down.left",
                tint: .blue
            )
            AdminStatTile(
                value: compact(series?.outputTokens),
                label: "Output tokens",
                symbol: "arrow.up.right",
                tint: .purple
            )
            AdminStatTile(
                value: "\(series?.translations ?? 0)",
                label: "Translations",
                symbol: "character.bubble",
                tint: .teal
            )
            AdminStatTile(
                value: cost,
                label: "Estimated cost",
                symbol: "dollarsign",
                tint: .green
            )
        }
    }

    private var cost: String {
        guard let value = series?.costUsd, value > 0 else { return "—" }
        return value.formatted(.currency(code: "USD"))
    }

    // MARK: Chart

    @ViewBuilder
    private var chartSection: some View {
        if isLoading && series == nil {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 180)
        } else if let failure {
            ContentUnavailableView {
                Label(strings.error, systemImage: "wifi.exclamationmark")
            } description: {
                Text(failure)
            } actions: {
                Button(strings.retry) { Task { await load() } }
            }
        } else if points.isEmpty || (series?.totalTokens ?? 0) == 0 {
            ContentUnavailableView {
                Label("No usage yet", systemImage: "chart.xyaxis.line")
            } description: {
                Text("Translations made in this window will show their tokens here.")
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Chart {
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("Bucket", point.index),
                            y: .value("Tokens", point.input)
                        )
                        .foregroundStyle(by: .value("Kind", "Input"))
                        .opacity(0.22)
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Bucket", point.index),
                            y: .value("Tokens", point.input)
                        )
                        .foregroundStyle(by: .value("Kind", "Input"))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))

                        LineMark(
                            x: .value("Bucket", point.index),
                            y: .value("Tokens", point.output)
                        )
                        .foregroundStyle(by: .value("Kind", "Output"))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                }
                .chartForegroundStyleScale(["Input": Color.blue, "Output": Color.purple])
                .chartLegend(.hidden)
                .chartYAxis(.hidden)
                .chartXScale(domain: 0...Double(max(points.count - 1, 1)))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self), points.indices.contains(index) {
                                Text(points[index].label)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        AxisTick().foregroundStyle(.clear)
                        AxisGridLine().foregroundStyle(.clear)
                    }
                }
                .frame(height: 190)

                HStack(spacing: 14) {
                    Label("Input", systemImage: "circle.fill")
                        .foregroundStyle(.blue)
                    Label("Output", systemImage: "circle.fill")
                        .foregroundStyle(.purple)
                    Spacer()
                    Text("\(series?.translations ?? 0) translations")
                        .foregroundStyle(.secondary)
                }
                .font(.caption2)
            }
            .padding(14)
            .background(.fill.quaternary.opacity(0.45), in: .rect(cornerRadius: 18))
        }
    }

    /// One point per bucket with a label short enough for an axis.
    private var points: [Point] {
        (series?.series ?? []).enumerated().map { index, bucket in
            Point(
                index: index,
                label: short(bucket.label),
                input: bucket.inputTokens,
                output: bucket.outputTokens
            )
        }
    }

    private struct Point: Identifiable {
        let index: Int
        let label: String
        let input: Int
        let output: Int
        var id: Int { index }
    }

    private func short(_ label: String) -> String {
        switch bucket {
        case .hour:
            // 2026-12-20T14:00 → 14:00
            return String(label.suffix(5))
        case .month:
            // 2026-12 → Dec
            let parts = label.split(separator: "-")
            guard parts.count == 2, let month = Int(parts[1]) else { return label }
            let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                         "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            return names[max(0, min(11, month - 1))]
        case .day:
            guard let date = ISODate.parse(label) else { return label }
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    // MARK: Loading

    private func dateKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func loadUsers() async {
        guard users.isEmpty else { return }
        users = (try? await model.api.adminUsers()) ?? []
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        #if DEBUG
        if model.isDemoSession {
            series = DemoAdmin.usage(bucket)
            failure = nil
            return
        }
        #endif
        do {
            series = try await model.api.adminUsage(
                bucket: bucket.rawValue,
                email: account,
                date: anchor.map(dateKey)
            )
            failure = nil
        } catch {
            failure = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }
}


/// The usage window as a wide picture: what was spent, for whom, and the shape
/// of it. 1200×675, the same landscape as a shared translation, so both leave
/// the app looking like the same product.
struct UsageShareCard: View {
    struct Point: Identifiable {
        let label: String
        let input: Int
        let output: Int
        var id: String { label }
    }

    let title: String
    let account: String
    let series: UsageSeries?
    let points: [Point]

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
                    Text(account)
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 0)

                Text("TOKEN USAGE")
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(2.5)
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.teal.opacity(0.14), in: .capsule)
            }

            Text(title)
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 26)

            HStack(alignment: .top, spacing: 36) {
                stat("Input", AdminUsageShareFormat.compact(series?.inputTokens), tint: .blue)
                stat("Output", AdminUsageShareFormat.compact(series?.outputTokens), tint: .purple)
                stat("Translations", "\(series?.translations ?? 0)", tint: .teal)
                stat("Cost", cost, tint: .green)
            }
            .padding(.top, 18)

            Spacer(minLength: 18)

            chart

            Spacer(minLength: 16)

            HStack {
                Text("translator.clearn.top")
                Spacer()
                Text("recent usage window")
            }
            .font(.system(size: 16))
            .foregroundStyle(.white.opacity(0.3))
        }
        .padding(48)
        .frame(width: 1200, height: 675, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.09)
                RadialGradient(
                    colors: [Color.teal.opacity(0.26), .clear],
                    center: .init(x: 0.88, y: 0.04),
                    startRadius: 0,
                    endRadius: 640
                )
            }
        }
    }

    private var cost: String {
        guard let value = series?.costUsd, value > 0 else { return "—" }
        return value.formatted(.currency(code: "USD"))
    }

    private func stat(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 15, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.4))
            Text(value)
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                LineMark(x: .value("Bucket", index), y: .value("Tokens", point.input))
                    .foregroundStyle(.blue)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
                LineMark(x: .value("Bucket", index), y: .value("Tokens", point.output))
                    .foregroundStyle(.purple)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
            }
        }
        .chartXScale(domain: 0...Double(max(points.count - 1, 1)))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 175)
    }
}

enum AdminUsageShareFormat {
    static func compact(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }
}
