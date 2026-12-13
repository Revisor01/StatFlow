import Foundation
import os

@MainActor
class WebsiteDetailViewModel: ObservableObject {
    let websiteId: String
    let domain: String
    /// Besitzendes Konto, vor jedem Load konfiguriert, damit „Alle Konten“ nicht gegen das falsche fragt.
    let account: AnalyticsAccount?

    @Published var stats: WebsiteStats?
    @Published var activeVisitors: Int = 0
    @Published var pageviewsData: [TimeSeriesPoint] = []
    @Published var sessionsData: [TimeSeriesPoint] = []
    @Published var topPages: [MetricItem] = []
    @Published var pageTitles: [MetricItem] = []
    @Published var entryPages: [MetricItem] = []
    @Published var exitPages: [MetricItem] = []
    @Published var referrers: [MetricItem] = []
    @Published var countries: [MetricItem] = []
    @Published var regions: [MetricItem] = []
    @Published var cities: [MetricItem] = []
    @Published var devices: [MetricItem] = []
    @Published var browsers: [MetricItem] = []
    @Published var operatingSystems: [MetricItem] = []
    @Published var languages: [MetricItem] = []
    @Published var screens: [MetricItem] = []
    @Published var events: [MetricItem] = []
    @Published var goals: [GoalConversion] = []
    /// Vermerke im Zeitraum (Umami ab 3.4), leer ohne Serverunterstützung.
    @Published var annotations: [UmamiAnnotation] = []
    @Published var totalVisitors: Int = 0
    @Published var activeFilters: [PlausibleQueryFilter] = []
    @Published var isLoading = false
    /// true, solange noch keine Chart-Daten vorliegen; steuert das Skeleton.
    @Published var isChartLoading = false
    @Published var isOffline = false
    /// Die gewählte Kohorte lässt sich auf dem Server nicht mehr auswerten (Umami ab 3.5).
    @Published var cohortNeedsUpdate = false
    @Published var error: String?
    private var loadingTask: Task<Void, Never>?
    private let cache: AnalyticsCacheService
    /// Zeitraum der angezeigten Kennzahlen und Kurven, gegen Werte des vorigen Zeitraums.
    private(set) var shownRangeId: String?

    init(websiteId: String, domain: String = "", account: AnalyticsAccount? = nil, cache: AnalyticsCacheService = .shared) {
        self.websiteId = websiteId
        self.domain = domain
        self.account = account
        self.cache = cache
    }

    /// `silent`: lädt ohne Spinner neu, für das Auto-Refresh.
    func loadData(dateRange: DateRange, silent: Bool = false) async {
        // Vorherigen Load abbrechen, sonst läuft er im Hintergrund weiter und kostet Akku
        loadingTask?.cancel()
        let task = Task {
            if !silent { isLoading = true }
            isOffline = false
            if !silent { cohortNeedsUpdate = false }
            defer {
                if !Task.isCancelled && !silent {
                    isLoading = false
                }
            }

            showCachedValues(for: dateRange)

            // Provider vor dem Laden auf das besitzende Konto stellen.
            await ensureProviderConfigured()
            guard !Task.isCancelled else { return }

            await withTaskGroup(of: Void.self) { group in
                group.addTask { await self.loadStats(dateRange: dateRange) }
                group.addTask { await self.loadActiveVisitors() }
                group.addTask { await self.loadPageviews(dateRange: dateRange) }
                group.addTask { await self.loadTopPages(dateRange: dateRange) }
                group.addTask { await self.loadPageTitles(dateRange: dateRange) }
                group.addTask { await self.loadReferrers(dateRange: dateRange) }
                group.addTask { await self.loadCountries(dateRange: dateRange) }
                group.addTask { await self.loadRegions(dateRange: dateRange) }
                group.addTask { await self.loadCities(dateRange: dateRange) }
                group.addTask { await self.loadDevices(dateRange: dateRange) }
                group.addTask { await self.loadBrowsers(dateRange: dateRange) }
                group.addTask { await self.loadOperatingSystems(dateRange: dateRange) }
                group.addTask { await self.loadLanguages(dateRange: dateRange) }
                group.addTask { await self.loadScreens(dateRange: dateRange) }
                group.addTask { await self.loadEvents(dateRange: dateRange) }
                group.addTask { await self.loadEntryPages(dateRange: dateRange) }
                group.addTask { await self.loadExitPages(dateRange: dateRange) }
                group.addTask { await self.loadGoals(dateRange: dateRange) }
                group.addTask { await self.loadAnnotations(dateRange: dateRange) }
            }
        }
        loadingTask = task
        await task.value
    }

    /// Beim Zeitraumwechsel Kennzahlen und Kurven aus dem Cache des neuen Zeitraums, sonst leer.
    /// Sonst zeichnet das Diagramm Stundenwerte des Vortags in Tagesbalken, gestapelt auf einen Tag.
    func showCachedValues(for dateRange: DateRange) {
        let rangeId = dateRange.cacheId
        guard rangeId != shownRangeId else { return }
        shownRangeId = rangeId

        if !cohortNeedsUpdate, let cached = cache.loadStats(websiteId: websiteId, dateRangeId: rangeId) {
            let cachedStats = cached.data.toAnalyticsStats().toWebsiteStats()
            stats = cachedStats
            totalVisitors = cachedStats.visitors.value
        } else {
            stats = nil
            totalVisitors = 0
        }

        if !cohortNeedsUpdate, let cached = cache.loadChart(websiteId: websiteId, dateRangeId: rangeId) {
            pageviewsData = cached.data.pageviews
            sessionsData = cached.data.visitors
        } else {
            pageviewsData = []
            sessionsData = []
        }
    }

    /// Konfiguriert den Provider für das besitzende Konto, falls nötig.
    private func ensureProviderConfigured() async {
        guard let account else { return }
        if AccountManager.shared.activeAccount?.id != account.id {
            await AccountManager.shared.configureProviderForAccount(account)
        }
    }

    func cancelLoading() {
        loadingTask?.cancel()
        loadingTask = nil

        // Hier folgt kein Lauf mehr, daher `isLoading` zurücksetzen.
        isLoading = false
    }

    /// Zeiträume, die still vorgeladen werden, damit die Chips sofort stimmen.
    private static let prefetchPresets: [DateRangePreset] = DateRange.allCases.map(\.preset)

    private var prefetchTask: Task<Void, Never>?

    /// Lädt Kennzahlen und Kurven der übrigen Zeiträume still in den Cache.
    func prefetchOtherRanges(except current: DateRange) {
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            await self.ensureProviderConfigured()
            guard let provider = AnalyticsManager.shared.currentProvider else { return }
            for preset in Self.prefetchPresets where preset != current.preset {
                if Task.isCancelled { return }
                let range = DateRange(preset: preset)
                do {
                    async let statsTask = provider.getAnalyticsStats(websiteId: self.websiteId, dateRange: range)
                    async let pageviewTask = provider.getPageviewsData(websiteId: self.websiteId, dateRange: range)
                    async let visitorTask = provider.getVisitorsData(websiteId: self.websiteId, dateRange: range)
                    let (analyticsStats, pageviewData, visitorData) = try await (statsTask, pageviewTask, visitorTask)
                    if Task.isCancelled { return }
                    self.cache.saveStats(CachedStats(from: analyticsStats), websiteId: self.websiteId, dateRangeId: range.cacheId)
                    let chart = CachedChart(
                        pageviews: self.fillMissingTimeSlots(
                            data: pageviewData.map { TimeSeriesPoint(x: DateFormatters.iso8601.string(from: $0.date), y: $0.value) },
                            dateRange: range
                        ),
                        visitors: self.fillMissingTimeSlots(
                            data: visitorData.map { TimeSeriesPoint(x: DateFormatters.iso8601.string(from: $0.date), y: $0.value) },
                            dateRange: range
                        )
                    )
                    self.cache.saveChart(chart, websiteId: self.websiteId, dateRangeId: range.cacheId)
                } catch {
                    // Vorladen ist best-effort — Fehler still ignorieren.
                }
            }
        }
    }

    func stopPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    // MARK: - Periodisches Hintergrund-Refresh

    private var autoRefreshTask: Task<Void, Never>?
    private let autoRefreshInterval: Duration = .seconds(45)

    /// Hält die Tages-Stats aktuell, solange die Ansicht offen ist; den ersten Load macht die View.
    func startAutoRefresh(dateRange: DateRange) {
        autoRefreshTask?.cancel()
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.autoRefreshInterval ?? .seconds(45))
                guard !Task.isCancelled, let self else { return }
                await self.loadData(dateRange: dateRange, silent: true)
            }
        }
    }

    func stopAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
    }

    private func loadStats(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        let dateRangeId = dateRange.cacheId

        // Cache-first, danach still revalidieren.
        if !cohortNeedsUpdate, let cached = cache.loadStats(websiteId: websiteId, dateRangeId: dateRangeId) {
            let cachedStats = cached.data.toAnalyticsStats().toWebsiteStats()
            if stats != cachedStats {
                stats = cachedStats
                totalVisitors = cachedStats.visitors.value
            }
        }

        do {
            let analyticsStats = try await provider.getAnalyticsStats(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            let websiteStats = analyticsStats.toWebsiteStats()
            // Nur bei echter Änderung überschreiben, gegen Springen.
            if stats != websiteStats {
                stats = websiteStats
                totalVisitors = websiteStats.visitors.value
            }
            cache.saveStats(CachedStats(from: analyticsStats), websiteId: websiteId, dateRangeId: dateRangeId)
        } catch {
            guard !Task.isCancelled else { return }
            if error.isNetworkError {
                isOffline = true
            } else if case APIError.cohortNeedsUpdate = error {
                markCohortNeedsUpdate()
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    // Zahlen aus dem Cache gelten ohne Kohorte und würden sonst als Kohortenwerte erscheinen.
    private func markCohortNeedsUpdate() {
        cohortNeedsUpdate = true
        stats = nil
        totalVisitors = 0
        pageviewsData = []
        sessionsData = []
        isChartLoading = false
    }

    /// Entfernt die Kohorte und lädt ohne sie neu.
    func clearCohort(dateRange: DateRange) async {
        await UmamiAPI.shared.setCohort(nil)
        await loadData(dateRange: dateRange)
    }

    private func loadActiveVisitors() async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let result = try await provider.getActiveVisitors(websiteId: websiteId)
            guard !Task.isCancelled else { return }
            activeVisitors = result
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load active visitors: \(error.localizedDescription)") }
        }
    }

    private func loadPageviews(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        let dateRangeId = dateRange.cacheId

        // Cache-first wie bei loadStats, danach still revalidieren.
        if !cohortNeedsUpdate, let cached = cache.loadChart(websiteId: websiteId, dateRangeId: dateRangeId) {
            if pageviewsData != cached.data.pageviews { pageviewsData = cached.data.pageviews }
            if sessionsData != cached.data.visitors { sessionsData = cached.data.visitors }
        }

        // Skeleton nur zeigen, wenn wirklich noch nichts da ist (kein Cache-Treffer).
        isChartLoading = pageviewsData.isEmpty

        do {
            async let pageviewTask = provider.getPageviewsData(websiteId: websiteId, dateRange: dateRange)
            async let visitorTask = provider.getVisitorsData(websiteId: websiteId, dateRange: dateRange)
            let (pageviewData, visitorData) = try await (pageviewTask, visitorTask)

            let filledPageviews = fillMissingTimeSlots(
                data: pageviewData.map { TimeSeriesPoint(x: DateFormatters.iso8601.string(from: $0.date), y: $0.value) },
                dateRange: dateRange
            )
            let filledSessions = fillMissingTimeSlots(
                data: visitorData.map { TimeSeriesPoint(x: DateFormatters.iso8601.string(from: $0.date), y: $0.value) },
                dateRange: dateRange
            )
            guard !Task.isCancelled else { return }
            // Beide zugleich und nur bei Änderung, damit der Graph nicht unnötig neu zeichnet.
            if pageviewsData != filledPageviews { pageviewsData = filledPageviews }
            if sessionsData != filledSessions { sessionsData = filledSessions }
            isChartLoading = false
            cache.saveChart(CachedChart(pageviews: filledPageviews, visitors: filledSessions),
                            websiteId: websiteId, dateRangeId: dateRangeId)
        } catch {
            if !Task.isCancelled {
                isChartLoading = false
                if case APIError.cohortNeedsUpdate = error {
                    markCohortNeedsUpdate()
                }
                Logger.ui.error("Failed to load pageviews: \(error.localizedDescription)")
            }
        }
    }

    /// Fills in missing time slots with zero values for complete chart display
    private func fillMissingTimeSlots(data: [TimeSeriesPoint], dateRange: DateRange) -> [TimeSeriesPoint] {
        let calendar = Calendar.current
        let now = Date()
        let isHourly = dateRange.unit == "hour"

        // Werte kommen schon lokal zurück, eine Umrechnung nach UTC verschöbe die Punkte.
        var dataByComponent: [String: Int] = [:]
        for point in data {
            let date = point.date
            let comps = isHourly
                ? calendar.dateComponents([.year, .month, .day, .hour], from: date)
                : calendar.dateComponents([.year, .month, .day], from: date)
            let key = isHourly
                ? "\(comps.year!)-\(comps.month!)-\(comps.day!)-\(comps.hour!)"
                : "\(comps.year!)-\(comps.month!)-\(comps.day!)"
            dataByComponent[key] = point.value
        }

        var result: [TimeSeriesPoint] = []

        // Slots im selben (lokalen) Kalender erzeugen, in dem auch geschlüsselt wird.
        let slotCalendar = calendar

        // Spätester Punkt als Untergrenze fürs Auffüllen.
        let latestDataDate = data.map(\.date).max()

        if isHourly {
            let nowStartOfDay = slotCalendar.startOfDay(for: now)

            // Slot-Anfang und -Ende abhängig vom Preset bestimmen.
            let startOfDay: Date
            let lastHourOffset: Int // Stunden seit startOfDay (inklusiver Endwert)

            switch dateRange.preset {
            case .today:
                startOfDay = nowStartOfDay
                // Nur bis zur aktuellen Stunde auffüllen.
                let currentHourOffset = slotCalendar.component(.hour, from: now)
                // Liegt ein Punkt später (Geräteuhr geht nach), bis dorthin auffüllen.
                let latestDataHourOffset: Int
                if let latest = latestDataDate, latest >= startOfDay {
                    latestDataHourOffset = Int(
                        (latest.timeIntervalSince(startOfDay) / 3600.0).rounded(.down)
                    )
                } else {
                    latestDataHourOffset = currentHourOffset
                }
                lastHourOffset = max(currentHourOffset, latestDataHourOffset)

            case .yesterday:
                let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
                startOfDay = slotCalendar.startOfDay(for: yesterday)
                lastHourOffset = 23

            default:
                startOfDay = slotCalendar.startOfDay(for: dateRange.dates.start)
                lastHourOffset = 23
            }

            // Defensive Untergrenze — sollte im normalen Flow nicht eintreten.
            let upperBound = max(0, lastHourOffset)

            for hourOffset in 0...upperBound {
                if let hourDate = slotCalendar.date(byAdding: .hour, value: hourOffset, to: startOfDay) {
                    let comps = slotCalendar.dateComponents([.year, .month, .day, .hour], from: hourDate)
                    let key = "\(comps.year!)-\(comps.month!)-\(comps.day!)-\(comps.hour!)"
                    let value = dataByComponent[key] ?? 0
                    result.append(TimeSeriesPoint(x: DateFormatters.iso8601.string(from: hourDate), y: value))
                }
            }
        } else {
            let dates = dateRange.dates
            var currentDate = slotCalendar.startOfDay(for: dates.start)
            let endDate = slotCalendar.startOfDay(for: dates.end)

            while currentDate <= endDate {
                let comps = slotCalendar.dateComponents([.year, .month, .day], from: currentDate)
                let key = "\(comps.year!)-\(comps.month!)-\(comps.day!)"
                let value = dataByComponent[key] ?? 0
                result.append(TimeSeriesPoint(x: DateFormatters.iso8601.string(from: currentDate), y: value))

                if let nextDay = slotCalendar.date(byAdding: .day, value: 1, to: currentDate) {
                    currentDate = nextDay
                } else {
                    break
                }
            }
        }

        return result.isEmpty ? data : result
    }

    private func loadTopPages(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getPages(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            topPages = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load top pages: \(error.localizedDescription)") }
        }
    }

    private func loadPageTitles(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getPageTitles(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            pageTitles = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load page titles: \(error.localizedDescription)") }
        }
    }

    private func loadReferrers(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getReferrers(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            referrers = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load referrers: \(error.localizedDescription)") }
        }
    }

    private func loadCountries(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getCountries(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            countries = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load countries: \(error.localizedDescription)") }
        }
    }

    private func loadRegions(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getRegions(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            regions = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load regions: \(error.localizedDescription)") }
        }
    }

    private func loadCities(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getCities(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            cities = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load cities: \(error.localizedDescription)") }
        }
    }

    private func loadDevices(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getDevices(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            devices = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load devices: \(error.localizedDescription)") }
        }
    }

    private func loadBrowsers(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getBrowsers(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            browsers = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load browsers: \(error.localizedDescription)") }
        }
    }

    private func loadOperatingSystems(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getOS(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            operatingSystems = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load operating systems: \(error.localizedDescription)") }
        }
    }

    private func loadLanguages(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getLanguages(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            languages = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load languages: \(error.localizedDescription)") }
        }
    }

    private func loadScreens(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getScreens(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            screens = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load screens: \(error.localizedDescription)") }
        }
    }

    private func loadEvents(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider else { return }
        do {
            let items = try await provider.getEvents(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            events = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load events: \(error.localizedDescription)") }
        }
    }

    private func loadEntryPages(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider,
              let plausible = provider as? PlausibleAPI else { return }
        do {
            let items = try await plausible.getEntryPages(websiteId: websiteId, dateRange: dateRange, filters: activeFilters)
            guard !Task.isCancelled else { return }
            entryPages = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load entry pages: \(error.localizedDescription)") }
        }
    }

    private func loadExitPages(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider,
              let plausible = provider as? PlausibleAPI else { return }
        do {
            let items = try await plausible.getExitPages(websiteId: websiteId, dateRange: dateRange, filters: activeFilters)
            guard !Task.isCancelled else { return }
            exitPages = items.map { MetricItem(x: $0.name, y: $0.value) }
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load exit pages: \(error.localizedDescription)") }
        }
    }

    private func loadGoals(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider,
              let plausible = provider as? PlausibleAPI else { return }
        do {
            let conversions = try await plausible.getGoalConversions(websiteId: websiteId, dateRange: dateRange, filters: activeFilters)
            guard !Task.isCancelled else { return }
            goals = conversions
        } catch {
            if !Task.isCancelled { Logger.ui.error("Failed to load goals: \(error.localizedDescription)") }
        }
    }

    /// Lädt die Vermerke für die Marken; ohne Unterstützung still nichts.
    private func loadAnnotations(dateRange: DateRange) async {
        guard let provider = AnalyticsManager.shared.currentProvider,
              let umami = provider as? UmamiAPI else {
            annotations = []
            return
        }
        guard await umami.supportsAnnotations(websiteId: websiteId) else {
            annotations = []
            return
        }
        do {
            let loaded = try await umami.getAnnotations(websiteId: websiteId, dateRange: dateRange)
            guard !Task.isCancelled else { return }
            annotations = loaded
        } catch {
            if !Task.isCancelled {
                Logger.ui.debug("Vermerke nicht geladen: \(error.localizedDescription)")
                annotations = []
            }
        }
    }

    /// Nimmt einen neuen Vermerk sofort in die Marken auf.
    func addAnnotationLocally(_ annotation: UmamiAnnotation) {
        annotations.append(annotation)
        annotations.sort { $0.date > $1.date }
    }

    func applyFilter(_ filter: PlausibleQueryFilter) {
        // Remove any existing filter for this dimension before adding new one
        activeFilters.removeAll { $0.dimension == filter.dimension }
        activeFilters.append(filter)
        // Sync to UmamiAPI actor so all API calls pick up the filter
        Task { await UmamiAPI.shared.setFilters(activeFilters) }
    }

    func removeFilter(dimension: String) {
        activeFilters.removeAll { $0.dimension == dimension }
        Task { await UmamiAPI.shared.setFilters(activeFilters) }
    }
}
