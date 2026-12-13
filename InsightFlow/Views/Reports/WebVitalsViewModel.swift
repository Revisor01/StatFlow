import Foundation
import SwiftUI
import os

/// Bewertung eines Web-Vital-Werts nach den offiziellen Core-Web-Vitals-Schwellwerten.
enum WebVitalRating {
    case good
    case needsImprovement
    case poor

    var color: Color {
        switch self {
        case .good: return .green
        case .needsImprovement: return .orange
        case .poor: return .red
        }
    }

    var localizedName: String {
        switch self {
        case .good: return String(localized: "webvitals.rating.good")
        case .needsImprovement: return String(localized: "webvitals.rating.needsImprovement")
        case .poor: return String(localized: "webvitals.rating.poor")
        }
    }

    var symbolName: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .needsImprovement: return "exclamationmark.triangle.fill"
        case .poor: return "xmark.octagon.fill"
        }
    }
}

/// Core-Web-Vitals-Schwellwerte; LCP/INP/FCP/TTFB in Millisekunden, CLS ohne Einheit.
extension UmamiWebVitalMetric {
    /// Obergrenze für „gut“ (Wert ≤ goodThreshold).
    var goodThreshold: Double {
        switch self {
        case .lcp: return 2500
        case .inp: return 200
        case .cls: return 0.1
        case .fcp: return 1800
        case .ttfb: return 800
        }
    }

    /// Obergrenze für „verbesserungswürdig“ (Wert > poorThreshold ⇒ schlecht).
    var poorThreshold: Double {
        switch self {
        case .lcp: return 4000
        case .inp: return 500
        case .cls: return 0.25
        case .fcp: return 3000
        case .ttfb: return 1800
        }
    }

    /// CLS ist eine einheitenlose Verschiebungs-Kennzahl, alle anderen sind Zeiten.
    var isDuration: Bool {
        self != .cls
    }

    var localizedName: String {
        switch self {
        case .lcp: return String(localized: "webvitals.metric.lcp")
        case .inp: return String(localized: "webvitals.metric.inp")
        case .cls: return String(localized: "webvitals.metric.cls")
        case .fcp: return String(localized: "webvitals.metric.fcp")
        case .ttfb: return String(localized: "webvitals.metric.ttfb")
        }
    }

    var shortName: String {
        rawValue.uppercased()
    }

    var localizedDescription: String {
        switch self {
        case .lcp: return String(localized: "webvitals.metric.lcp.description")
        case .inp: return String(localized: "webvitals.metric.inp.description")
        case .cls: return String(localized: "webvitals.metric.cls.description")
        case .fcp: return String(localized: "webvitals.metric.fcp.description")
        case .ttfb: return String(localized: "webvitals.metric.ttfb.description")
        }
    }

    func rating(for value: Double) -> WebVitalRating {
        if value <= goodThreshold { return .good }
        if value > poorThreshold { return .poor }
        return .needsImprovement
    }

    /// Zeiten als „340 ms“ bzw. „1,2 s“, CLS mit drei Nachkommastellen.
    func formattedValue(_ value: Double) -> String {
        guard isDuration else {
            return value.formatted(
                .number.precision(.fractionLength(3)).grouping(.never)
            )
        }

        if value < 1000 {
            let rounded = value.rounded()
            return String(
                localized: "webvitals.unit.milliseconds \(rounded.formatted(.number.precision(.fractionLength(0))))"
            )
        }

        let seconds = value / 1000
        let fractionDigits = seconds < 10 ? 2 : 1
        return String(
            localized: "webvitals.unit.seconds \(seconds.formatted(.number.precision(.fractionLength(fractionDigits))))"
        )
    }

    /// Kurzform für Achsenbeschriftungen — ohne Einheit im Label selbst.
    func axisLabel(_ value: Double) -> String {
        guard isDuration else {
            return value.formatted(.number.precision(.fractionLength(2)).grouping(.never))
        }
        if value < 1000 {
            return value.formatted(.number.precision(.fractionLength(0)))
        }
        return (value / 1000).formatted(.number.precision(.fractionLength(1))) + " s"
    }

    var axisUnitLabel: String {
        isDuration ? String(localized: "webvitals.axis.time") : String(localized: "webvitals.axis.score")
    }
}

/// Ein Punkt der Zeitreihe, aufbereitet für Swift Charts.
struct WebVitalsChartPoint: Identifiable {
    let id = UUID()
    let date: Date
    let p50: Double
    let p75: Double
    let p95: Double
    /// Abschnitt der Linie; eine fehlende Messung beginnt einen neuen, damit eine Lücke bleibt.
    var segment: Int = 0
}

@MainActor
final class WebVitalsViewModel: ObservableObject {
    let websiteId: String

    @Published var report: UmamiPerformanceReport?
    @Published var selectedMetric: UmamiWebVitalMetric = .lcp
    @Published var isLoading = false
    @Published var isOffline = false
    @Published var error: String?

    private var loadingTask: Task<Void, Never>?
    private let api: UmamiAPI

    init(websiteId: String, api: UmamiAPI = .shared) {
        self.websiteId = websiteId
        self.api = api
    }

    // MARK: - Abgeleitete Werte

    var percentiles: UmamiPercentiles? {
        report?.summary.percentiles(for: selectedMetric)
    }

    /// Bewertet wird nach Konvention das 75. Perzentil.
    var rating: WebVitalRating? {
        guard let percentiles else { return nil }
        return selectedMetric.rating(for: percentiles.p75)
    }

    var sampleCount: Int {
        Int(report?.summary.count ?? 0)
    }

    var hasData: Bool {
        guard let report else { return false }
        if report.summary.count > 0 { return true }
        return !chartPoints.isEmpty
    }

    var chartPoints: [WebVitalsChartPoint] {
        guard let report else { return [] }
        return Self.chartPoints(from: report.chart)
    }

    /// Nur gemessene Tage als Punkte; ein Tag ohne Messung trennt die Linie.
    static func chartPoints(from chart: [UmamiPerformanceChartPoint]) -> [WebVitalsChartPoint] {
        let dated = chart.compactMap { point -> (Date, UmamiPerformanceChartPoint)? in
            guard let date = parseDate(point.t) else { return nil }
            return (date, point)
        }
        .sorted { $0.0 < $1.0 }

        var segment = 0
        var points: [WebVitalsChartPoint] = []
        for (date, point) in dated {
            guard point.hasMeasurement else {
                if points.last?.segment == segment { segment += 1 }
                continue
            }
            points.append(WebVitalsChartPoint(date: date, p50: point.p50, p75: point.p75, p95: point.p95, segment: segment))
        }
        return points
    }

    /// Y-Achse mindestens bis zur „schlecht“-Schwelle, damit die Linien sichtbar bleiben.
    var chartUpperBound: Double {
        let dataMax = chartPoints.map(\.p95).max() ?? 0
        let threshold = selectedMetric.poorThreshold
        return max(dataMax * 1.15, threshold * 1.25)
    }

    /// Aufschlüsselung nach Seiten für die gewählte Kennzahl (Top 8, nach p75 absteigend).
    var topPages: [UmamiPerformanceMetric] {
        guard let report else { return [] }
        return Self.topPages(from: report.pages)
    }

    /// Gemessene Seiten zuerst; Seiten ohne Messung stehen hinten, statt als 0 ms oben.
    static func topPages(from pages: [UmamiPerformanceMetric], limit: Int = 8) -> [UmamiPerformanceMetric] {
        let named = pages.filter { !($0.name ?? "").isEmpty }
        let measured = named.filter(\.hasMeasurement).sorted { $0.p75 > $1.p75 }
        let unmeasured = named.filter { !$0.hasMeasurement }
        return Array((measured + unmeasured).prefix(limit))
    }

    // MARK: - Laden

    func load(dateRange: DateRange) async {
        loadingTask?.cancel()
        let metric = selectedMetric
        let task = Task {
            isLoading = true
            isOffline = false
            error = nil
            defer { if !Task.isCancelled { isLoading = false } }

            do {
                let result = try await api.getPerformanceReport(
                    websiteId: websiteId,
                    dateRange: dateRange,
                    metric: metric
                )
                guard !Task.isCancelled else { return }
                report = result
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.error("WebVitals error: \(error.localizedDescription)")
                report = nil
                if error.isNetworkError {
                    self.isOffline = true
                } else {
                    self.error = error.localizedDescription
                }
            }
        }
        loadingTask = task
        await task.value
    }

    // MARK: - Helfer

    private static func parseDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: value) { return date }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd", "yyyy-MM"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
