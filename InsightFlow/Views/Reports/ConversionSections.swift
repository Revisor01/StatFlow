import SwiftUI
import Charts

// MARK: - Bausteine für Trichter- und Zielauswertung

/// Konversionsquote mit „X von Y“, gemeinsam für Trichter und Ziele.
struct ConversionSummaryCard: View {
    let title: String
    let rate: Double
    let converted: Int
    let entered: Int
    var details: [(label: String, value: String)] = []

    private var color: Color { rate >= 0.5 ? .green : .orange }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: title, icon: "percent")

                HStack(alignment: .firstTextBaseline) {
                    Text(rate.formatted(.percent.precision(.fractionLength(0...1))))
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundStyle(color)
                    Spacer()
                }

                ProgressView(value: min(max(rate, 0), 1))
                    .tint(color)

                Text(String(localized: "conversion.summary.ofVisitors \(converted) \(entered)"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if !details.isEmpty {
                    Divider()
                    ForEach(details, id: \.label) { detail in
                        HStack {
                            Text(detail.label)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(detail.value)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}

/// Eingestiegene und konvertierte Sitzungen je Zeitabschnitt.
struct ConversionChartCard: View {
    let points: [UmamiConversionPoint]

    private struct DatedPoint: Identifiable {
        let date: Date
        let entered: Int
        let converted: Int
        var id: Date { date }
    }

    private var dated: [DatedPoint] {
        points.compactMap { point in
            guard let date = point.date else { return nil }
            return DatedPoint(date: date, entered: point.entered, converted: point.converted)
        }
        .sorted { $0.date < $1.date }
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "conversion.chart.title"))
                        .font(.headline)
                    Text(String(localized: "conversion.chart.subtitle"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                let data = dated
                if data.isEmpty {
                    Text(String(localized: "conversion.chart.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Chart(data) { point in
                        BarMark(
                            x: .value(String(localized: "conversion.axis.time"), point.date),
                            y: .value(String(localized: "conversion.chart.entered"), point.entered),
                            stacking: .unstacked
                        )
                        .foregroundStyle(Color.blue.opacity(0.25))
                        .cornerRadius(3)

                        BarMark(
                            x: .value(String(localized: "conversion.axis.time"), point.date),
                            y: .value(String(localized: "conversion.chart.converted"), point.converted),
                            stacking: .unstacked
                        )
                        .foregroundStyle(Color.blue)
                        .cornerRadius(3)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .chartXAxis {
                        AxisMarks(preset: .aligned) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                    .frame(height: 200)

                    HStack(spacing: 14) {
                        WebVitalLegendDot(color: .blue.opacity(0.35), label: String(localized: "conversion.chart.entered"))
                        WebVitalLegendDot(color: .blue, label: String(localized: "conversion.chart.converted"))
                        Spacer()
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Median-Zeit von Schritt zu Schritt und für den ganzen Trichter.
struct FunnelTimesCard: View {
    let times: UmamiFunnelTimes
    let stepNames: [String]

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "conversion.times.title"))
                        .font(.headline)
                    Text(String(localized: "conversion.times.subtitle"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                ForEach(Array(times.steps.enumerated()).dropFirst(), id: \.offset) { index, seconds in
                    timeRow(
                        label: "\(name(at: index - 1)) → \(name(at: index))",
                        seconds: seconds
                    )
                    Divider()
                }

                timeRow(label: String(localized: "conversion.times.total"), seconds: times.total, emphasized: true)
            }
        }
    }

    private func name(at index: Int) -> String {
        stepNames.indices.contains(index) ? stepNames[index] : String(localized: "conversion.times.step \(index + 1)")
    }

    private func timeRow(label: String, seconds: Double?, emphasized: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .fontWeight(emphasized ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if let seconds {
                Text(ConversionDurationFormatter.string(seconds: seconds))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            } else {
                Text(String(localized: "conversion.times.none"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Auswahl des Sitzungsmerkmals für die Aufschlüsselung.
struct BreakdownFieldPicker: View {
    @Binding var selection: UmamiBreakdownField

    var body: some View {
        Picker(String(localized: "conversion.breakdown.title"), selection: $selection) {
            ForEach(UmamiBreakdownField.allCases) { field in
                Text(field.localizedName).tag(field)
            }
        }
        .pickerStyle(.segmented)
    }
}

/// Eine Zeile der Aufschlüsselung: Wert, Quote als Balken, „X von Y“.
struct BreakdownRowView: View {
    let name: String
    let converted: Int
    let entered: Int
    let rate: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name.isEmpty ? String(localized: "conversion.breakdown.unknown") : name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Spacer()
                Text(rate.formatted(.percent.precision(.fractionLength(0...1))))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(rate >= 0.5 ? .green : .orange)
            }

            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.blue.opacity(0.2))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.blue)
                            .frame(width: max(4, geo.size.width * CGFloat(min(max(rate, 0), 1))))
                    }
            }
            .frame(height: 8)

            Text(String(localized: "conversion.summary.ofVisitors \(converted) \(entered)"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Karte mit Merkmalsauswahl und Zeilen; leer mit Hinweis.
struct BreakdownCard<Rows: View>: View {
    @Binding var field: UmamiBreakdownField
    let isEmpty: Bool
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "conversion.breakdown.title"))
                        .font(.headline)
                    Text(String(localized: "conversion.breakdown.subtitle"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                BreakdownFieldPicker(selection: $field)

                if isEmpty {
                    Text(String(localized: "conversion.breakdown.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                } else {
                    rows()
                }
            }
        }
    }
}
