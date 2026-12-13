import XCTest
@testable import InsightFlow

/// Gemeinsamer Zeitraum und Zeitraumwechsel ohne Werte des vorigen Zeitraums.
@MainActor
final class GemeinsamerZeitraumTests: XCTestCase {

    private var tempDir: URL!
    private var cache: AnalyticsCacheService!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        cache = AnalyticsCacheService(cacheDirectoryOverride: tempDir)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        cache = nil
        tempDir = nil
    }

    // MARK: - Cache-Schlüssel

    func testCacheIdOfPresetIsRawValue() {
        XCTAssertEqual(DateRange.today.cacheId, "today")
        XCTAssertEqual(DateRange.last7Days.cacheId, "7d")
        XCTAssertEqual(DateRange.thisWeek.cacheId, "week")
    }

    func testCacheIdOfCustomRangeCarriesDates() {
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        let end = Date(timeIntervalSince1970: 1_765_500_000)
        XCTAssertEqual(DateRange.custom(start: start, end: end).cacheId, "custom_1765000000_1765500000")
    }

    func testDifferentCustomRangesDoNotShareCache() {
        let a = DateRange.custom(start: Date(timeIntervalSince1970: 1_000), end: Date(timeIntervalSince1970: 2_000))
        let b = DateRange.custom(start: Date(timeIntervalSince1970: 1_000), end: Date(timeIntervalSince1970: 3_000))
        XCTAssertNotEqual(a.cacheId, b.cacheId)
    }

    // MARK: - Gemeinsamer Zeitraum

    func testStoreStartsWithToday() {
        XCTAssertEqual(DateRangeStore().range, .today)
    }

    func testSharedStoreCarriesRangeAcrossReaders() {
        let saved = DateRangeStore.shared.range
        defer { DateRangeStore.shared.range = saved }

        DateRangeStore.shared.range = .thisWeek
        XCTAssertEqual(DateRangeStore.shared.range, .thisWeek)
    }

    // MARK: - Dashboard

    func testDashboardShowsCachedValuesOfNewRangeOnly() {
        let viewModel = DashboardViewModel(cache: cache)
        viewModel.websites = [website("a"), website("b")]
        // Werte des vorigen Zeitraums (gestern, stündlich).
        viewModel.stats = ["a": stats(visitors: 22).toWebsiteStats(), "b": stats(visitors: 16).toWebsiteStats()]
        viewModel.sparklineData = ["a": hourlyPoints(), "b": hourlyPoints()]

        cache.saveStats(CachedStats(from: stats(visitors: 140)), websiteId: "a", dateRangeId: DateRange.last7Days.cacheId)
        cache.saveSparkline(dailyChartPoints(days: 7, value: 20).toCached(), websiteId: "a", dateRangeId: DateRange.last7Days.cacheId)

        viewModel.showCachedValues(for: .last7Days)

        XCTAssertEqual(viewModel.stats["a"]?.visitors.value, 140)
        XCTAssertNil(viewModel.stats["b"], "ohne Cache keine Zahl des vorigen Zeitraums")
        XCTAssertEqual(viewModel.sparklineData["a"]?.count, 7, "eine Kurve mit sieben Tageswerten")
        XCTAssertEqual(viewModel.sparklineData["a"]?.map(\.y), Array(repeating: 20, count: 7))
        XCTAssertNil(viewModel.sparklineData["b"], "ohne Cache keine Stundenwerte in Tagesbalken")
        XCTAssertEqual(viewModel.shownRangeId, "7d")
    }

    func testDashboardKeepsFreshValuesWhenRangeIsUnchanged() {
        let viewModel = DashboardViewModel(cache: cache)
        viewModel.websites = [website("a")]
        viewModel.showCachedValues(for: .thisWeek)

        viewModel.stats["a"] = stats(visitors: 9).toWebsiteStats()
        viewModel.showCachedValues(for: .thisWeek)

        XCTAssertEqual(viewModel.stats["a"]?.visitors.value, 9)
    }

    // MARK: - Detail

    func testDetailClearsValuesOfPreviousRangeWithoutCache() {
        let viewModel = WebsiteDetailViewModel(websiteId: "a", cache: cache)
        viewModel.stats = stats(visitors: 22).toWebsiteStats()
        viewModel.pageviewsData = hourlyPoints()
        viewModel.sessionsData = hourlyPoints()

        viewModel.showCachedValues(for: .thisWeek)

        XCTAssertNil(viewModel.stats)
        XCTAssertEqual(viewModel.totalVisitors, 0)
        XCTAssertTrue(viewModel.pageviewsData.isEmpty)
        XCTAssertTrue(viewModel.sessionsData.isEmpty)
    }

    func testDetailShowsCachedValuesOfNewRange() {
        let viewModel = WebsiteDetailViewModel(websiteId: "a", cache: cache)
        viewModel.pageviewsData = hourlyPoints()
        let daily = dailyChartPoints(days: 7, value: 5).map {
            TimeSeriesPoint(x: DateFormatters.iso8601.string(from: $0.date), y: $0.value)
        }
        cache.saveStats(CachedStats(from: stats(visitors: 31)), websiteId: "a", dateRangeId: "7d")
        cache.saveChart(CachedChart(pageviews: daily, visitors: daily), websiteId: "a", dateRangeId: "7d")

        viewModel.showCachedValues(for: .last7Days)

        XCTAssertEqual(viewModel.stats?.visitors.value, 31)
        XCTAssertEqual(viewModel.totalVisitors, 31)
        XCTAssertEqual(viewModel.pageviewsData, daily)
        XCTAssertEqual(viewModel.sessionsData, daily)
    }

    // MARK: - Helfer

    private func website(_ id: String) -> Website {
        Website(id: id, name: id, domain: "\(id).de", shareId: nil, teamId: nil, resetAt: nil, createdAt: nil)
    }

    private func stats(visitors: Int) -> AnalyticsStats {
        AnalyticsStats(
            visitors: StatValue(value: visitors, change: 0),
            pageviews: StatValue(value: visitors * 2, change: 0),
            visits: StatValue(value: visitors, change: 0),
            bounces: StatValue(value: 0, change: 0),
            totaltime: StatValue(value: 0, change: 0)
        )
    }

    private func hourlyPoints() -> [TimeSeriesPoint] {
        let start = Calendar.current.startOfDay(for: Date().addingTimeInterval(-86_400))
        return (0..<24).map { hour in
            TimeSeriesPoint(x: DateFormatters.iso8601.string(from: start.addingTimeInterval(Double(hour) * 3600)), y: 3)
        }
    }

    private func dailyChartPoints(days: Int, value: Int) -> [AnalyticsChartPoint] {
        let start = DateRange.last7Days.dates.start
        return (0..<days).map { day in
            AnalyticsChartPoint(date: Calendar.current.date(byAdding: .day, value: day, to: start)!, value: value)
        }
    }
}
