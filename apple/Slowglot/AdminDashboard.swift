import SwiftUI
import Charts
import SlowglotKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One point in a small admin chart. The index is the x position; the label is
/// only for the axis, so a missing day still occupies its slot.
struct AdminSeriesPoint: Identifiable, Hashable {
    let id: Int
    let label: String
    let value: Double
}

/// A compact, shared chart style for the admin dashboard: an area under a line,
/// no y-axis, a few date labels. The same numbers are rendered into the share
/// card, so what is shared matches what is on screen.
///
/// A count of discrete events is drawn as bars: a smoothed line between whole
/// numbers invents peaks between the days that never happened.
struct AdminMetricChart: View {
    enum Style { case line, bar }

    let points: [AdminSeriesPoint]
    var tint: Color = .accentColor
    var style: Style = .line

    var body: some View {
        Chart(points) { point in
            if style == .bar {
                BarMark(
                    x: .value("Day", point.id),
                    y: .value("Value", point.value),
                    width: .fixed(14)
                )
                .foregroundStyle(tint.gradient)
                .cornerRadius(4)
            } else {
                AreaMark(
                    x: .value("Day", point.id),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [tint.opacity(0.42), tint.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Day", point.id),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(tint)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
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
        .chartYAxis(.hidden)
        .chartPlotStyle { plot in
            // Bars sit on the plot baseline; without a little air the date
            // labels touch their feet.
            plot.padding(.bottom, style == .bar ? 10 : 0)
        }
        .frame(height: 150)
        .accessibilityLabel("Chart")
    }
}

/// Family counts as compact chips. A bar chart of equal values reads as four
/// horizontal rules; a chip carries the name and the count without pretending
/// the bars encode a magnitude.
struct AdminFamilyChips: View {
    let rows: [(name: String, count: Int)]
    var tint: Color = .orange

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(rows, id: \.name) { row in
                HStack(spacing: 6) {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                    Text(row.name)
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(row.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.fill.quaternary.opacity(0.6), in: .rect(cornerRadius: 10))
            }
        }
    }
}

/// The image that leaves the app when an admin taps share. It is drawn at
/// 1080×1350 so it looks like a poster in Messages or a story, not a screenshot
/// of a table.
struct AdminShareCard: View {
    let eyebrow: String
    let value: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var points: [AdminSeriesPoint] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "character.bubble.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                Text("SLOWGLOT")
                    .font(.system(size: 24, weight: .bold))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.82))
                Spacer()
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(tint)
            }

            Spacer(minLength: 40)

            Text(eyebrow.uppercased())
                .font(.system(size: 22, weight: .semibold))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.55))

            Text(value)
                .font(.system(size: 132, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.top, 8)

            Text(title)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))

            Text(subtitle)
                .font(.system(size: 24))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 6)

            if !points.isEmpty {
                Chart(points) { point in
                    AreaMark(
                        x: .value("Day", point.id),
                        y: .value("Value", point.value)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [tint.opacity(0.55), tint.opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Day", point.id),
                        y: .value("Value", point.value)
                    )
                    .foregroundStyle(tint)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 5, lineCap: .round))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 230)
                .padding(.top, 28)
            }

            Spacer(minLength: 30)

            HStack {
                Text(Date(), format: .dateTime.day().month(.wide).year())
                Spacer()
                Text("Last 14 days")
            }
            .font(.system(size: 20))
            .foregroundStyle(.white.opacity(0.4))
        }
        .padding(64)
        .frame(width: 1080, height: 1350, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.045, green: 0.06, blue: 0.12)
                RadialGradient(
                    colors: [tint.opacity(0.35), .clear],
                    center: .init(x: 0.85, y: 0.1),
                    startRadius: 0,
                    endRadius: 700
                )
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.35)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

/// Renders any share card with ImageRenderer and presents the system share
/// sheet. The card is fixed-size and dark on purpose: a shared image should not
/// depend on the operator's current theme.
struct AdminShareButton<Card: View>: View {
    let filename: String
    var compact: Bool = false
    var size: CGFloat = 30
    let card: () -> Card

    @State private var file: ShareFile?

    init(filename: String, compact: Bool = false, size: CGFloat = 30, @ViewBuilder card: @escaping () -> Card) {
        self.filename = filename
        self.compact = compact
        self.size = size
        self.card = card
    }

    var body: some View {
        Button {
            let content = card()
                .frame(width: 1080, height: 1350)
                .environment(\.colorScheme, .dark)
            guard let url = renderShareImage(content, name: filename) else { return }
            #if os(macOS)
            NSWorkspace.shared.open(url)
            #else
            file = ShareFile(url: url)
            #endif
        } label: {
            if compact {
                Image(systemName: "square.and.arrow.up")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: size, height: size)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(.circle)
            } else {
                Image(systemName: "square.and.arrow.up")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share")
        #if os(iOS)
        .sheet(item: $file) { file in
            ActivityView(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        #endif
    }
}

struct ShareFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

@MainActor
private func renderShareImage<Content: View>(_ content: Content, name: String) -> URL? {
    let renderer = ImageRenderer(content: content)
    renderer.scale = 1
    #if os(iOS)
    guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
    #elseif os(macOS)
    guard
        let image = renderer.nsImage,
        let tiff = image.tiffRepresentation,
        let rep = NSBitmapImageRep(data: tiff),
        let data = rep.representation(using: .png, properties: [:])
    else { return nil }
    #endif
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(name)-\(UUID().uuidString).png")
    do {
        try data.write(to: url)
        return url
    } catch {
        return nil
    }
}

#if os(iOS)
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

/// The admin opening screen: a usage hero, token/cost tiles and a metric chart
/// whose numbers can each leave the app as a share card.
struct AdminOverviewSection: View {
    let stats: AdminStats?
    let users: [AdminUser]
    let incidents: [Incident]
    let bans: [Ban]

    @State private var metric: Metric = .translations

    enum Metric: String, CaseIterable, Identifiable {
        case translations = "Translations"
        case input = "Input"
        case output = "Output"
        case blocked = "Blocked"

        var id: String { rawValue }
    }

    private var series: [AdminStats.Day] { stats?.series ?? [] }

    private var delta: (text: String, up: Bool)? {
        guard series.count >= 2 else { return nil }
        let today = series[series.count - 1].translations
        let previous = series[series.count - 2].translations
        guard previous > 0 else { return nil }
        let change = (Double(today) - Double(previous)) / Double(previous) * 100
        return ("\(change >= 0 ? "+" : "")\(Int(change.rounded()))%", change >= 0)
    }

    private var averageTokens: String {
        guard let total = stats?.totalTokens, let translations = stats?.translations, translations > 0 else {
            return "—"
        }
        return compact(total / translations)
    }

    private var todayTranslations: String {
        guard let last = series.last else { return "—" }
        return last.translations.formatted()
    }

    private var points: [AdminSeriesPoint] {
        series.enumerated().map { index, day in
            AdminSeriesPoint(id: index, label: shortDay(day.date), value: value(day, metric: metric))
        }
    }

    private var totalForMetric: String {
        switch metric {
        case .translations: stats?.translations.formatted() ?? "—"
        case .input: compact(stats?.inputTokens)
        case .output: compact(stats?.outputTokens)
        case .blocked: stats?.incidents.formatted() ?? "\(incidents.count)"
        }
    }

    private var metricValue: String {
        switch metric {
        case .translations:
            stats?.translations.formatted() ?? "—"
        case .input:
            compact(stats?.inputTokens)
        case .output:
            compact(stats?.outputTokens)
        case .blocked:
            stats?.incidents.formatted() ?? "\(incidents.count)"
        }
    }

    var body: some View {
        Section {
            hero
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            tokensGrid
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } header: {
            Text("Overview")
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                // The metric is the one control that changes the whole card, so
                // it reads as a chip rather than blue link text.
                Menu {
                    Picker("Metric", selection: $metric) {
                        ForEach(Metric.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: 4) {
                        Text(metric.rawValue)
                            .font(.subheadline.weight(.semibold))
                        // A menu draws its own chevron on macOS; adding ours
                        // would leave two on the same chip.
                        #if os(iOS)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                        #endif
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(.fill.quaternary, in: .capsule)
                    .contentShape(.capsule)
                }
                .accessibilityLabel("Metric")
                .tint(.secondary)

                Spacer(minLength: 8)

                AdminShareButton(filename: "overview-\(metric.rawValue.lowercased())") {
                    AdminShareCard(
                        eyebrow: "Last 14 days",
                        value: totalForMetric,
                        title: metric.rawValue,
                        subtitle: "Across \(stats?.users ?? users.count) accounts",
                        symbol: "chart.bar.xaxis",
                        tint: tint(for: metric),
                        points: points
                    )
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(metricValue)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("All time")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if metric == .translations, let delta {
                        HStack(spacing: 3) {
                            Image(systemName: delta.up ? "arrow.up.right" : "arrow.down.right")
                            Text(delta.text)
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(delta.up ? .green : .red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((delta.up ? Color.green : Color.red).opacity(0.14), in: .capsule)
                        .accessibilityLabel("Today \(delta.text) versus yesterday")
                    }
                }
            }

            AdminMetricChart(points: points, tint: tint(for: metric))
                .frame(height: 120)
                .opacity(points.isEmpty ? 0 : 1)
                .overlay {
                    if points.isEmpty {
                        Text("No usage data yet")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }

            HStack(spacing: 16) {
                Label(compact(stats?.inputTokens) + " in", systemImage: "arrow.down.left")
                Label(compact(stats?.outputTokens) + " out", systemImage: "arrow.up.right")
                if let cost = stats?.costUsd, cost > 0 {
                    Label(cost.formatted(.currency(code: "USD")), systemImage: "dollarsign.circle")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [tint(for: metric).opacity(0.16), tint(for: metric).opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
        }
    }

    private var tokensGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            AdminStatTile(value: compact(stats?.inputTokens), label: "Input tokens", tint: .blue)
            AdminStatTile(value: compact(stats?.outputTokens), label: "Output tokens", tint: .purple)
            AdminStatTile(
                value: stats?.costUsd.map { $0.formatted(.currency(code: "USD")) } ?? "—",
                label: "Estimated cost",
                tint: .green
            )
            AdminStatTile(value: "\(stats?.activeBans ?? bans.count)", label: "Active bans", tint: .red)
            AdminStatTile(value: todayTranslations, label: "Translations today", tint: .orange)
            AdminStatTile(value: "\(averageTokens) tok", label: "Avg / translation", tint: .indigo)
        }
    }

    private func value(_ day: AdminStats.Day, metric: Metric) -> Double {
        switch metric {
        case .translations: Double(day.translations)
        case .input: Double(day.inputTokens ?? 0)
        case .output: Double(day.outputTokens ?? 0)
        case .blocked: Double(day.incidents)
        }
    }

    private func tint(for metric: Metric) -> Color {
        switch metric {
        case .translations: .teal
        case .input: .blue
        case .output: .purple
        case .blocked: .orange
        }
    }

    private func compact(_ value: Int?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.notation(.compactName))
    }

    private func shortDay(_ iso: String) -> String {
        guard let date = ISODate.parse(iso) else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// A blocked attempt as a shareable card. The snippet is the point, so it is
/// the largest thing on the image; the device and the detector follow.
struct AdminIncidentShareCard: View {
    let incident: Incident

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.orange)
                Text("SLOWGLOT · BLOCKED")
                    .font(.system(size: 24, weight: .bold))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
            }

            Spacer(minLength: 50)

            Text(incident.severity.uppercased())
                .font(.system(size: 22, weight: .bold))
                .tracking(3)
                .foregroundStyle(.orange)

            Text(incident.family?.replacingOccurrences(of: "_", with: " ") ?? "Refused request")
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 6)

            Text(incident.snippet)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.white.opacity(0.86))
                .lineSpacing(6)
                .lineLimit(8)
                .padding(.top, 26)

            Spacer(minLength: 30)

            VStack(alignment: .leading, spacing: 10) {
                if !incident.user.isEmpty, incident.user != "anonymous" {
                    Label(incident.user, systemImage: "person.crop.circle")
                }
                if let device = incident.deviceModel, !device.isEmpty {
                    Label(device, systemImage: "iphone")
                }
                if !incident.ip.isEmpty {
                    Label(incident.ip, systemImage: "network")
                }
                if let score = incident.score {
                    Label("Detector score \(score)", systemImage: "gauge.with.dots.needle.67percent")
                }
            }
            .font(.system(size: 24))
            .foregroundStyle(.white.opacity(0.62))

            Text(ISODate.parse(incident.timestamp) ?? Date(), format: .dateTime.day().month(.wide).year().hour().minute())
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.4))
                .padding(.top, 24)
        }
        .padding(64)
        .frame(width: 1080, height: 1350, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.045, green: 0.06, blue: 0.12)
                RadialGradient(
                    colors: [Color.orange.opacity(0.3), .clear],
                    center: .init(x: 0.85, y: 0.05),
                    startRadius: 0,
                    endRadius: 650
                )
            }
        }
    }
}

/// The blocked-attempts headline: a count, a 14-day chart and the families that
/// triggered it. It sits above the individual rows, so an operator sees the
/// shape before reading a single snippet.
struct AdminBlockedSummaryContent: View {
    let incidents: [Incident]
    let stats: AdminStats?

    private var points: [AdminSeriesPoint] {
        if let series = stats?.series, !series.isEmpty {
            return series.enumerated().map { index, day in
                AdminSeriesPoint(id: index, label: shortDay(day.date), value: Double(day.incidents))
            }
        }
        return derivedPoints
    }

    private var derivedPoints: [AdminSeriesPoint] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<14).reversed().enumerated().map { index, offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let prefix = dayKey(date)
            let count = incidents.filter { $0.timestamp.hasPrefix(prefix) }.count
            return AdminSeriesPoint(id: index, label: shortDay(prefix), value: Double(count))
        }
    }

    private var families: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for incident in incidents {
            let raw = incident.family?.isEmpty == false ? incident.family! : "unknown"
            let name = raw.replacingOccurrences(of: "_", with: " ")
            counts[name, default: 0] += 1
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(6)
            .map { $0 }
    }

    private var severities: [(name: String, count: Int, tint: Color)] {
        let order = ["critical", "high", "medium", "low"]
        let tints: [String: Color] = ["critical": .red, "high": .orange, "medium": .yellow, "low": .blue]
        return order.compactMap { name in
            let count = incidents.filter { $0.severity.lowercased() == name }.count
            guard count > 0 else { return nil }
            return (name.capitalized, count, tints[name] ?? .secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(incidents.isEmpty ? "0" : "\(incidents.count)")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                    Text("Refused before the model")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                AdminShareButton(filename: "blocked-attempts") {
                    AdminShareCard(
                        eyebrow: "Last 14 days",
                        value: "\(incidents.count)",
                        title: "Blocked attempts",
                        subtitle: "Requests refused before the model",
                        symbol: "shield.lefthalf.filled",
                        tint: .orange,
                        points: points
                    )
                }
            }

            AdminMetricChart(points: points, tint: .orange, style: .bar)
                .frame(height: 120)

            if !severities.isEmpty {
                HStack(spacing: 8) {
                    ForEach(severities, id: \.name) { row in
                        HStack(spacing: 4) {
                            Circle().fill(row.tint).frame(width: 7, height: 7)
                            Text("\(row.name) \(row.count)")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(row.tint.opacity(0.12), in: .capsule)
                    }
                }
            }

            if !families.isEmpty {
                Text("What was refused")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)

                AdminFamilyChips(rows: families, tint: .orange)
            }
        }
        .padding(16)
        .background(.fill.quaternary.opacity(0.45), in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.separator.opacity(0.35), lineWidth: 0.5)
        }
    }

    private func shortDay(_ iso: String) -> String {
        guard let date = ISODate.parse(iso) else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
