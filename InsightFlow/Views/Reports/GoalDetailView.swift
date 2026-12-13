import SwiftUI

/// Ein gespeichertes Ziel mit Zusammenfassung; Verlauf und Aufschlüsselung ab Umami 3.5.1.
struct GoalDetailView: View {
    let website: Website
    @ObservedObject private var dateRangeStore = DateRangeStore.shared
    private var dateRange: DateRange { dateRangeStore.range }

    @StateObject private var viewModel: GoalDetailViewModel

    init(website: Website, goal: Report) {
        self.website = website
        _viewModel = StateObject(wrappedValue: GoalDetailViewModel(websiteId: website.id, goal: goal))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if viewModel.isLoading && viewModel.result == nil {
                    ProgressView()
                        .padding(40)
                } else if let error = viewModel.error, viewModel.result == nil {
                    ReportErrorBanner(title: String(localized: "reports.goals"), message: error)
                        .padding(.horizontal)
                } else {
                    goalHeader

                    if let result = viewModel.result {
                        ConversionSummaryCard(
                            title: String(localized: "conversion.summary.title"),
                            rate: result.total > 0 ? Double(result.num) / Double(result.total) : 0,
                            converted: result.num,
                            entered: result.total,
                            details: summaryDetails
                        )
                        .padding(.horizontal)
                    }

                    if viewModel.isAvailable {
                        ConversionChartCard(points: viewModel.chart)
                            .padding(.horizontal)

                        BreakdownCard(field: $viewModel.breakdownField, isEmpty: viewModel.breakdown.isEmpty) {
                            ForEach(viewModel.breakdown) { row in
                                BreakdownRowView(
                                    name: row.name,
                                    converted: row.converted,
                                    entered: row.visitors,
                                    rate: row.conversionRate
                                )
                                if row.id != viewModel.breakdown.last?.id {
                                    Divider()
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(viewModel.goal.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            DateRangeBar(selection: $dateRangeStore.range)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .task(id: dateRange) {
            await viewModel.load(dateRange: dateRange)
        }
        .onChange(of: viewModel.breakdownField) {
            Task { await viewModel.loadBreakdown(dateRange: dateRange) }
        }
    }

    private var goalHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: viewModel.goal.parameters?.type == "path" ? "doc.text" : "bolt.fill")
                .foregroundStyle(.orange)
            Text(viewModel.goal.parameters?.value ?? "")
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            TagBadge(
                text: viewModel.goal.parameters?.type == "path"
                    ? String(localized: "conversion.goal.typePath")
                    : String(localized: "conversion.goal.typeEvent"),
                color: .orange
            )
        }
        .padding(.horizontal)
    }

    private var summaryDetails: [(label: String, value: String)] {
        guard let summary = viewModel.summary else { return [] }
        var rows: [(label: String, value: String)] = [
            (String(localized: "conversion.goal.completions"), "\(summary.completions)")
        ]
        rows.append((
            String(localized: "conversion.goal.medianTime"),
            summary.median.map { ConversionDurationFormatter.string(seconds: $0) } ?? String(localized: "conversion.times.none")
        ))
        return rows
    }
}
