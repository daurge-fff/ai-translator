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
        // A little headroom above the tallest value. Without it the peak sits
        // right under the caption and, with bars, looks like it is growing out
        // of the text above it.
        .chartYScale(domain: 0...(max(points.map(\.value).max() ?? 1, 1) * 1.18))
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

/// One number on the shared image: a label and a value, optionally tinted.
struct AdminShareStat: Identifiable {
    let label: String
    let value: String
    var tint: Color = .white
    var id: String { label }
}

/// The image that leaves the app when an admin taps share.
///
/// Drawn at 1080×1350 so it lands in Messages, Slack or a story without being
/// re-cropped: one number large enough to read on a phone, the curve behind it,
/// and the four figures a developer would otherwise have to look up. It is dark
/// on purpose — a shared image should not change with the operator's theme.
struct AdminShareCard: View {
    let eyebrow: String
    let value: String
    let title: String
    let subtitle: String
    let tint: Color
    var badge: String? = nil
    var points: [AdminSeriesPoint] = []
    var stats: [AdminShareStat] = []
    var style: AdminMetricChart.Style = .line

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 54)

            Text(eyebrow.uppercased())
                .font(.system(size: 24, weight: .semibold))
                .tracking(4)
                .foregroundStyle(.white.opacity(0.55))

            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text(value)
                    .font(.system(size: 148, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)

                if let badge {
                    Text(badge)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(tint.opacity(0.16), in: .capsule)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 6)

            Text(title)
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.top, 2)

            Text(subtitle)
                .font(.system(size: 26))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 8)

            if !points.isEmpty {
                sharedChart
                    .padding(.top, 30)

                if let first = points.first?.label, let last = points.last?.label {
                    HStack {
                        Text(first)
                        Spacer()
                        Text(last)
                    }
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.top, 10)
                }
            }

            Spacer(minLength: 30)

            if !stats.isEmpty {
                statsRow
                    .padding(.bottom, 40)
            }

            footer
        }
        .padding(72)
        .frame(width: 1080, height: 1080, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.09)
                RadialGradient(
                    colors: [tint.opacity(0.30), .clear],
                    center: .init(x: 0.82, y: 0.08),
                    startRadius: 0,
                    endRadius: 760
                )
                RadialGradient(
                    colors: [Color(red: 0.10, green: 0.16, blue: 0.45).opacity(0.5), .clear],
                    center: .init(x: 0.05, y: 1.0),
                    startRadius: 0,
                    endRadius: 620
                )
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image("AppMark")
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 15, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("Slowglot")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                Text("translator.clearn.top")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.45))
            }

            Spacer(minLength: 0)

            Text(Date(), format: .dateTime.day().month(.abbreviated))
                .font(.system(size: 22, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(.white.opacity(0.07), in: .capsule)
        }
    }

    private var sharedChart: some View {
        Chart(points) { point in
            if style == .bar {
                BarMark(
                    x: .value("Day", point.id),
                    y: .value("Value", point.value),
                    width: .fixed(26)
                )
                .foregroundStyle(tint.gradient)
                .cornerRadius(6)
            } else {
                AreaMark(
                    x: .value("Day", point.id),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [tint.opacity(0.55), tint.opacity(0.02)],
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
                .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
            }
        }
        .chartXScale(domain: 0...Double(max(points.count - 1, 1)))
        .chartYScale(domain: 0...(max(points.map(\.value).max() ?? 1, 1) * 1.1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 320)
    }

    private var statsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(stats) { stat in
                VStack(alignment: .leading, spacing: 6) {
                    Text(stat.label.uppercased())
                        .font(.system(size: 18, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(.white.opacity(0.42))
                    Text(stat.value)
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .foregroundStyle(stat.tint)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(26)
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.07), lineWidth: 1)
        }
    }

    private var rangeLabel: String {
        guard let first = points.first?.label, let last = points.last?.label else {
            return "All time"
        }
        return "\(first) – \(last)"
    }

    private var footer: some View {
        HStack {
            Text(rangeLabel)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.35))
            Spacer()
            Text("Slowglot for iOS and macOS")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.35))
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
    /// A single incident is a square ticket; the dashboard is a 4:5 poster.
    var cardWidth: CGFloat = 1080
    var cardHeight: CGFloat = 1350
    let card: () -> Card

    @State private var file: ShareFile?

    init(
        filename: String,
        compact: Bool = false,
        size: CGFloat = 30,
        cardWidth: CGFloat = 1080,
        cardHeight: CGFloat = 1350,
        @ViewBuilder card: @escaping () -> Card
    ) {
        self.filename = filename
        self.compact = compact
        self.size = size
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.card = card
    }

    var body: some View {
        Button {
            let content = card()
                .frame(width: cardWidth, height: cardHeight)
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
func renderShareImage<Content: View>(_ content: Content, name: String) -> URL? {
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

    private var perDay: String {
        let total = stats?.translations ?? 0
        return "\((Double(total) / 14).rounded().formatted(.number.precision(.fractionLength(0))))"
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
                        tint: tint(for: metric),
                        badge: metric == .translations ? delta?.text : nil,
                        points: points,
                        stats: shareStats,
                        style: metric == .blocked ? .bar : .line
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
        .background(.fill.quaternary.opacity(0.45), in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.separator.opacity(0.3), lineWidth: 0.5)
        }
    }

    /// The four numbers that make the shared image self-contained: a developer
    /// reading it in a chat should not need to open the app to know the volume.
    private var shareStats: [AdminShareStat] {
        var stats: [AdminShareStat] = [
            AdminShareStat(label: "Input", value: compact(self.stats?.inputTokens)),
            AdminShareStat(label: "Output", value: compact(self.stats?.outputTokens)),
            AdminShareStat(label: "Accounts", value: "\(self.stats?.users ?? users.count)"),
        ]
        if let cost = self.stats?.costUsd, cost > 0 {
            stats.append(AdminShareStat(label: "Cost", value: cost.formatted(.currency(code: "USD"))))
        }
        return stats
    }

    private var tokensGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            AdminStatTile(value: compact(stats?.inputTokens), label: "Input tokens", symbol: "arrow.down.left", tint: .blue)
            AdminStatTile(value: compact(stats?.outputTokens), label: "Output tokens", symbol: "arrow.up.right", tint: .purple)
            if let cost = stats?.costUsd, cost > 0 {
                AdminStatTile(
                    value: cost.formatted(.currency(code: "USD")),
                    label: "Estimated cost",
                    symbol: "dollarsign",
                    tint: .green
                )
            } else {
                // No price configured on the server: showing US$0.00 would be
                // a claim, so the tile counts what the store does know.
                AdminStatTile(value: perDay, label: "Translations / day", symbol: "calendar", tint: .green)
            }
            AdminStatTile(value: "\(stats?.activeBans ?? bans.count)", label: "Active bans", symbol: "nosign", tint: .red)
            AdminStatTile(value: todayTranslations, label: "Translations today", symbol: "sun.max", tint: .orange)
            AdminStatTile(value: "\(averageTokens) tok", label: "Avg / translation", symbol: "divide", tint: .indigo)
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


    private func shortDay(_ iso: String) -> String {
        guard let date = ISODate.parse(iso) else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// A blocked attempt as a shareable card. The snippet is the point, so it is
/// the largest thing on the image; the device and the detector follow.
struct AdminIncidentShareCard: View {
    let incident: Incident

    private var severityTint: Color {
        switch incident.severity.lowercased() {
        case "critical": .red
        case "high": .orange
        case "medium": .yellow
        case "low": .blue
        default: .secondary
        }
    }

    private var family: String {
        guard let raw = incident.family, !raw.isEmpty, raw != "unknown" else {
            return "Refused request"
        }
        return raw.replacingOccurrences(of: "_", with: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image("AppMark")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: 15, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Slowglot")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Text("moderation")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.45))
                }

                Spacer(minLength: 0)

                Text(incident.severity.uppercased())
                    .font(.system(size: 22, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(severityTint)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(severityTint.opacity(0.18), in: .capsule)
            }

            Text(family)
                .font(.system(size: 58, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 56)

            Text(incident.snippet)
                .font(.system(size: 32, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .lineSpacing(10)
                .lineLimit(7)
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 20))
                .padding(.top, 24)

            if !incident.pattern.isEmpty {
                Text(incident.pattern)
                    .font(.system(size: 18, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.32))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.top, 14)
            }

            HStack(alignment: .top, spacing: 12) {
                stat("Score", incident.score.map(String.init) ?? "—", tint: severityTint)
                stat("Account", incident.user.isEmpty ? "anonymous" : incident.user)
                stat("Device", incident.deviceModel ?? "—")
            }
            .padding(.top, 40)

            HStack(alignment: .top, spacing: 12) {
                stat("System", incident.osVersion ?? "—")
                stat("App", incident.appVersion ?? "—")
                stat("Address", incident.ip.isEmpty ? "—" : incident.ip)
            }
            .padding(.top, 22)

            Spacer(minLength: 32)

            HStack {
                Text(ISODate.parse(incident.timestamp) ?? Date(),
                     format: .dateTime.day().month(.abbreviated).hour().minute())
                Spacer()
                Text("translator.clearn.top")
            }
            .font(.system(size: 20).monospacedDigit())
            .foregroundStyle(.white.opacity(0.38))
        }
        .padding(72)
        .frame(width: 1080, height: 1080, alignment: .leading)
        .background {
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.09)
                RadialGradient(
                    colors: [severityTint.opacity(0.26), .clear],
                    center: .init(x: 0.85, y: 0.06),
                    startRadius: 0,
                    endRadius: 700
                )
            }
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 18, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.42))
            Text(value)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    /// The one day that carries every incident, when there is only one: a lone
    /// column against a fourteen-day axis needs the sentence to make sense.
    private var singleActiveDay: String? {
        let active = points.filter { $0.value > 0 }
        return active.count == 1 ? active[0].label : nil
    }

    private var families: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for incident in incidents {
            let raw = incident.family?.isEmpty == false ? incident.family! : "unknown"
            // `unknown` is the classifier saying it had no family, which is a
            // fact about the request, not a reason to print the word "unknown".
            let name = raw == "unknown" ? "unrecognised" : raw.replacingOccurrences(of: "_", with: " ")
            counts[name, default: 0] += 1
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted { left, right in
                // Named families first, then the catch-all, then by count.
                if (left.name == "unrecognised") != (right.name == "unrecognised") {
                    return right.name == "unrecognised"
                }
                if left.count != right.count { return left.count > right.count }
                return left.name < right.name
            }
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
                        tint: .orange,
                        points: points,
                        stats: severities.map {
                            AdminShareStat(label: $0.name, value: "\($0.count)", tint: $0.tint)
                        },
                        style: .bar
                    )
                }
            }

            AdminMetricChart(points: points, tint: .orange, style: .bar)
                .frame(height: 120)

            if let only = singleActiveDay {
                Text("All \(incidents.count) on \(only)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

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

/// Short form for a token count: 225K, 1.2M. Shared by the dashboard and the
/// usage screen.
func compact(_ value: Int?) -> String {
    guard let value else { return "—" }
    return value.formatted(.number.notation(.compactName))
}
