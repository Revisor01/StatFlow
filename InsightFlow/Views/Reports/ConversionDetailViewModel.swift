import Foundation
import os

/// Verlauf, Zeiten und Aufschlüsselung eines gespeicherten Trichters; nur ab Umami 3.5.1 vorhanden.
@MainActor
final class FunnelInsightsViewModel: ObservableObject {
    let websiteId: String

    @Published var chart: [UmamiConversionPoint] = []
    @Published var times: UmamiFunnelTimes?
    @Published var breakdown: [UmamiFunnelBreakdownRow] = []
    @Published var breakdownField: UmamiBreakdownField = .device
    /// Erst nach einer erfolgreichen Antwort sichtbar, damit ältere Server nichts Leeres zeigen.
    @Published var isAvailable = false
    @Published var isLoading = false

    private var loadingTask: Task<Void, Never>?
    private var breakdownTask: Task<Void, Never>?
    private let api: UmamiAPI

    init(websiteId: String, api: UmamiAPI = .shared) {
        self.websiteId = websiteId
        self.api = api
    }

    func load(funnelId: String, dateRange: DateRange) async {
        loadingTask?.cancel()
        breakdownTask?.cancel()
        let field = breakdownField
        let api = self.api
        let websiteId = self.websiteId
        let task = Task {
            isLoading = true
            defer { if !Task.isCancelled { isLoading = false } }

            do {
                let chartResult = try await api.getSavedFunnelChart(websiteId: websiteId, funnelId: funnelId, dateRange: dateRange)
                guard !Task.isCancelled else { return }
                async let timesResult = api.getSavedFunnelTimes(websiteId: websiteId, funnelId: funnelId, dateRange: dateRange)
                async let breakdownResult = api.getSavedFunnelBreakdown(
                    websiteId: websiteId, funnelId: funnelId, dateRange: dateRange, field: field
                )
                let loadedTimes = try? await timesResult
                let loadedBreakdown = (try? await breakdownResult) ?? []
                guard !Task.isCancelled else { return }
                chart = chartResult
                times = loadedTimes
                breakdown = loadedBreakdown
                isAvailable = true
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.debug("Trichter-Auswertung nicht verfügbar: \(error.localizedDescription)")
                reset()
            }
        }
        loadingTask = task
        await task.value
    }

    func loadBreakdown(funnelId: String, dateRange: DateRange) async {
        breakdownTask?.cancel()
        let field = breakdownField
        let task = Task {
            do {
                let result = try await api.getSavedFunnelBreakdown(
                    websiteId: websiteId, funnelId: funnelId, dateRange: dateRange, field: field
                )
                guard !Task.isCancelled else { return }
                breakdown = result
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.debug("Trichter-Aufschlüsselung fehlgeschlagen: \(error.localizedDescription)")
                breakdown = []
            }
        }
        breakdownTask = task
        await task.value
    }

    func reset() {
        chart = []
        times = nil
        breakdown = []
        isAvailable = false
    }
}

/// Zusammenfassung, Verlauf und Aufschlüsselung eines gespeicherten Ziels.
@MainActor
final class GoalDetailViewModel: ObservableObject {
    let websiteId: String
    let goal: Report

    @Published var result: GoalReportResult?
    @Published var summary: UmamiGoalSummary?
    @Published var chart: [UmamiConversionPoint] = []
    @Published var breakdown: [UmamiGoalBreakdownRow] = []
    @Published var breakdownField: UmamiBreakdownField = .device
    /// Nur ab Umami 3.5.1; davor bleibt es bei der Erfüllungsquote.
    @Published var isAvailable = false
    @Published var isLoading = false
    @Published var error: String?

    private var loadingTask: Task<Void, Never>?
    private var breakdownTask: Task<Void, Never>?
    private let api: UmamiAPI

    init(websiteId: String, goal: Report, api: UmamiAPI = .shared) {
        self.websiteId = websiteId
        self.goal = goal
        self.api = api
    }

    func load(dateRange: DateRange) async {
        loadingTask?.cancel()
        breakdownTask?.cancel()
        let field = breakdownField
        let goalId = goal.id
        let goalType = goal.parameters?.type ?? "event"
        let goalValue = goal.parameters?.value ?? ""
        let api = self.api
        let websiteId = self.websiteId
        let task = Task {
            isLoading = true
            error = nil
            defer { if !Task.isCancelled { isLoading = false } }

            do {
                let stats = try await api.getGoalReport(
                    websiteId: websiteId, dateRange: dateRange, goalType: goalType, goalValue: goalValue
                )
                guard !Task.isCancelled else { return }
                result = stats
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.error("Ziel-Detail: \(error.localizedDescription)")
                self.error = error.localizedDescription
            }

            do {
                let loadedSummary = try await api.getSavedGoalSummary(websiteId: websiteId, goalId: goalId, dateRange: dateRange)
                guard !Task.isCancelled else { return }
                async let chartResult = api.getSavedGoalChart(websiteId: websiteId, goalId: goalId, dateRange: dateRange)
                async let breakdownResult = api.getSavedGoalBreakdown(
                    websiteId: websiteId, goalId: goalId, dateRange: dateRange, field: field
                )
                let loadedChart = (try? await chartResult) ?? []
                let loadedBreakdown = (try? await breakdownResult) ?? []
                guard !Task.isCancelled else { return }
                summary = loadedSummary
                chart = loadedChart
                breakdown = loadedBreakdown
                isAvailable = true
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.debug("Ziel-Auswertung nicht verfügbar: \(error.localizedDescription)")
                summary = nil
                chart = []
                breakdown = []
                isAvailable = false
            }
        }
        loadingTask = task
        await task.value
    }

    func loadBreakdown(dateRange: DateRange) async {
        breakdownTask?.cancel()
        let field = breakdownField
        let goalId = goal.id
        let task = Task {
            do {
                let rows = try await api.getSavedGoalBreakdown(
                    websiteId: websiteId, goalId: goalId, dateRange: dateRange, field: field
                )
                guard !Task.isCancelled else { return }
                breakdown = rows
            } catch {
                guard !Task.isCancelled else { return }
                Logger.ui.debug("Ziel-Aufschlüsselung fehlgeschlagen: \(error.localizedDescription)")
                breakdown = []
            }
        }
        breakdownTask = task
        await task.value
    }
}
