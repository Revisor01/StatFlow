import SwiftUI

// MARK: - UTM Report View

struct UTMReportView: View {
    let website: Website
    @ObservedObject private var dateRangeStore = DateRangeStore.shared
    private var dateRange: DateRange { dateRangeStore.range }

    @StateObject private var viewModel: ReportsViewModel

    init(website: Website) {
        self.website = website
        _viewModel = StateObject(wrappedValue: ReportsViewModel(websiteId: website.id))
    }

    var sortedUTMData: [UTMReportItem] {
        viewModel.utmData.sorted { $0.visitors > $1.visitors }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if viewModel.isLoading && viewModel.utmData.isEmpty {
                    ProgressView()
                        .padding(40)
                } else if viewModel.utmData.isEmpty && !viewModel.isLoading {
                    ContentUnavailableView(
                        String(localized: "reports.empty.utm"),
                        systemImage: "link.badge.plus",
                        description: Text(String(localized: "reports.empty.utm.description"))
                    )
                } else {
                    ForEach(sortedUTMData) { item in
                        UTMReportRow(item: item)
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(String(localized: "reports.utm"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            DateRangeBar(selection: $dateRangeStore.range)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .task(id: dateRange) {
            await viewModel.loadUTMReport(dateRange: dateRange)
        }
    }
}

struct UTMReportRow: View {
    let item: UTMReportItem

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                // Campaign name as headline (if present)
                if let campaign = item.campaign {
                    HStack {
                        Image(systemName: "megaphone.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                        Text(campaign)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                        Text("\(item.visitors)")
                            .font(.title3)
                            .fontWeight(.bold)
                            .monospacedDigit()
                    }
                } else {
                    HStack {
                        Text(String(localized: "utm.visitors \(item.visitors)"))
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }

                // Source + Medium as labeled row
                HStack(spacing: 16) {
                    if let source = item.source {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "utm.source"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TagBadge(text: source, color: .blue)
                        }
                    }
                    if let medium = item.medium {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "utm.medium"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TagBadge(text: medium, color: .green)
                        }
                    }
                    if let content = item.content {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "utm.content"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TagBadge(text: content, color: .purple)
                        }
                    }
                    if let term = item.term {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "utm.term"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TagBadge(text: term, color: .cyan)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Attribution Report View

struct AttributionReportView: View {
    let website: Website
    @ObservedObject private var dateRangeStore = DateRangeStore.shared
    private var dateRange: DateRange { dateRangeStore.range }

    @StateObject private var viewModel: ReportsViewModel

    init(website: Website) {
        self.website = website
        _viewModel = StateObject(wrappedValue: ReportsViewModel(websiteId: website.id))
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.attributionData.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.attributionData.isEmpty {
                ContentUnavailableView(
                    String(localized: "reports.empty.attribution"),
                    systemImage: "point.3.filled.connected.trianglepath.dotted",
                    description: Text(String(localized: "reports.empty.attribution.description"))
                )
            } else {
                List(viewModel.attributionData) { item in
                    AttributionRow(item: item)
                }
                .listStyle(.plain)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(String(localized: "reports.attribution"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            DateRangeBar(selection: $dateRangeStore.range)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .task(id: dateRange) {
            await viewModel.loadAttributionReport(dateRange: dateRange)
        }
    }
}

struct AttributionRow: View {
    let item: AttributionItem

    private func badgeColor(for kind: AttributionItem.Kind) -> Color {
        switch kind {
        case .referrer: return .blue
        case .paidAds: return .pink
        case .utm: return .purple
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)

                TagBadge(text: item.category, color: badgeColor(for: item.kind))
            }

            Spacer()

            Text("\(item.count)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Funnel Report View

struct FunnelReportView: View {
    let website: Website
    @ObservedObject private var dateRangeStore = DateRangeStore.shared
    private var dateRange: DateRange { dateRangeStore.range }

    @StateObject private var viewModel: ReportsViewModel
    @StateObject private var insights: FunnelInsightsViewModel
    @State private var selectedFunnel: Report?
    @State private var strictOrder = false

    init(website: Website) {
        self.website = website
        _viewModel = StateObject(wrappedValue: ReportsViewModel(websiteId: website.id))
        _insights = StateObject(wrappedValue: FunnelInsightsViewModel(websiteId: website.id))
    }

    /// Ohne Angabe im gespeicherten Trichter zählt Umami nicht streng.
    private var savedStrict: Bool {
        selectedFunnel?.parameters?.strict ?? false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Funnel picker when multiple funnels exist
                if viewModel.funnelReports.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(viewModel.funnelReports) { report in
                                Button {
                                    Task { await select(report) }
                                } label: {
                                    Text(report.name)
                                        .font(.subheadline)
                                        .fontWeight(selectedFunnel?.id == report.id ? .semibold : .regular)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(selectedFunnel?.id == report.id ? Color.blue : Color(.secondarySystemBackground))
                                        .foregroundStyle(selectedFunnel?.id == report.id ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                }

                if viewModel.isLoading && viewModel.funnelData.isEmpty {
                    ProgressView()
                        .padding(40)
                } else if viewModel.funnelData.isEmpty && !viewModel.isLoading {
                    ContentUnavailableView(
                        String(localized: "reports.empty.funnel"),
                        systemImage: "chart.bar.doc.horizontal",
                        description: Text(String(localized: "reports.empty.funnel.description"))
                    )
                } else {
                    if let name = selectedFunnel?.name {
                        Text(name)
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                    }

                    if insights.isAvailable {
                        strictToggle
                    }

                    funnelSummary
                    funnelStepsView

                    if insights.isAvailable {
                        funnelInsights
                    }
                }
            }
            .padding(.vertical)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(String(localized: "reports.funnel"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            DateRangeBar(selection: $dateRangeStore.range)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .task {
            await viewModel.loadReports()
            if let first = viewModel.funnelReports.first {
                await select(first)
            }
        }
        .onChange(of: insights.breakdownField) {
            guard let report = selectedFunnel else { return }
            Task { await insights.loadBreakdown(funnelId: report.id, dateRange: dateRange) }
        }
        .onChange(of: dateRange) {
            guard let report = selectedFunnel else { return }
            Task { await load(report) }
        }
    }

    private func select(_ report: Report) async {
        selectedFunnel = report
        strictOrder = report.parameters?.strict ?? false
        await load(report)
    }

    private func load(_ report: Report) async {
        let reports = viewModel
        let details = insights
        let range = dateRange
        // Ein gespeicherter strenger Trichter stammt von einem Server ab 3.5.1, der `strict` kennt.
        let strict: Bool? = strictOrder ? true : nil
        async let stepsLoad: Void = reports.loadFunnelReport(report: report, dateRange: range, strict: strict)
        async let detailsLoad: Void = details.load(funnelId: report.id, dateRange: range)
        await stepsLoad
        await detailsLoad
    }

    private var strictToggle: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(String(localized: "conversion.strict.title"), isOn: Binding(
                    get: { strictOrder },
                    set: { newValue in
                        strictOrder = newValue
                        guard let report = selectedFunnel else { return }
                        Task {
                            await viewModel.loadFunnelReport(report: report, dateRange: dateRange, strict: newValue ? true : nil)
                        }
                    }
                ))
                .font(.subheadline)
                .fontWeight(.medium)
                Text(String(localized: "conversion.strict.description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
    }

    private var funnelSummary: some View {
        let summary = FunnelConversionSummary(steps: viewModel.funnelData)
        return ConversionSummaryCard(
            title: String(localized: "conversion.summary.title"),
            rate: summary.rate,
            converted: summary.converted,
            entered: summary.entered
        )
        .padding(.horizontal)
    }

    @ViewBuilder
    private var funnelInsights: some View {
        VStack(spacing: 16) {
            ConversionChartCard(points: insights.chart)

            if let times = insights.times {
                FunnelTimesCard(times: times, stepNames: viewModel.funnelData.map(\.value))
            }

            BreakdownCard(field: $insights.breakdownField, isEmpty: insights.breakdown.isEmpty) {
                ForEach(insights.breakdown) { row in
                    BreakdownRowView(
                        name: row.name,
                        converted: row.visitors.last ?? 0,
                        entered: row.visitors.first ?? 0,
                        rate: row.conversionRate
                    )
                    if row.id != insights.breakdown.last?.id {
                        Divider()
                    }
                }
            }

            if strictOrder != savedStrict {
                Text(savedStrict ? String(localized: "conversion.strict.savedOn") : String(localized: "conversion.strict.savedOff"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var funnelStepsView: some View {
        let maxVisitors = viewModel.funnelData.map(\.visitors).max() ?? 1

        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(viewModel.funnelData.enumerated()), id: \.element.id) { index, step in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(step.value)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .lineLimit(1)

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(step.visitors) \(String(localized: "reports.funnel.visitors"))")
                                    .font(.caption)
                                    .fontWeight(.semibold)

                                if index > 0 && step.droppedCount > 0 {
                                    Text("-\(Int(step.dropoffRate * 100))% \(String(localized: "reports.funnel.dropoff"))")
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                        }

                        GeometryReader { geo in
                            let width = maxVisitors > 0
                                ? geo.size.width * CGFloat(step.visitors) / CGFloat(maxVisitors)
                                : 0
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.blue.opacity(0.2))
                                .frame(maxWidth: .infinity)
                                .overlay(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.blue)
                                        .frame(width: max(4, width))
                                }
                        }
                        .frame(height: 8)
                    }

                    if index < viewModel.funnelData.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Goal Report View

struct GoalReportView: View {
    let website: Website
    @ObservedObject private var dateRangeStore = DateRangeStore.shared
    private var dateRange: DateRange { dateRangeStore.range }

    @StateObject private var viewModel: ReportsViewModel

    init(website: Website) {
        self.website = website
        _viewModel = StateObject(wrappedValue: ReportsViewModel(websiteId: website.id))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if viewModel.isLoading && viewModel.goalData.isEmpty {
                    ProgressView()
                        .padding(40)
                } else if viewModel.goalData.isEmpty && !viewModel.isLoading {
                    ContentUnavailableView(
                        String(localized: "reports.empty.goals"),
                        systemImage: "target",
                        description: Text(String(localized: "reports.empty.goals.description"))
                    )
                } else {
                    goalItemsView
                }
            }
            .padding(.vertical)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(String(localized: "reports.goals"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            DateRangeBar(selection: $dateRangeStore.range)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .task(id: dateRange) {
            await viewModel.loadAllGoals(dateRange: dateRange)
        }
    }

    @ViewBuilder
    private var goalItemsView: some View {
        ForEach(viewModel.goalData) { item in
            if let report = item.report {
                NavigationLink {
                    GoalDetailView(website: website, goal: report)
                } label: {
                    goalCard(item, showsChevron: true)
                }
                .buttonStyle(.plain)
            } else {
                goalCard(item, showsChevron: false)
            }
        }
    }

    private func goalCard(_ item: GoalReportItem, showsChevron: Bool) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "target")
                        .font(.title3)
                        .foregroundStyle(.orange)

                    Text(item.name)
                        .font(.headline)
                        .lineLimit(2)

                    Spacer()

                    if showsChevron {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }

                HStack {
                    ProgressView(value: min(item.completionRate, 1.0))
                        .tint(item.completionRate >= 0.5 ? .green : .orange)

                    Text(String(format: "%.1f%%", item.completionRate * 100))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(item.completionRate >= 0.5 ? .green : .orange)
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }

                HStack {
                    Text("\(item.result)")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text(String(localized: "reports.goals.of"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(item.goal)")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text(String(localized: "reports.goals.visitors"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Shared Helper Views

struct TagBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
