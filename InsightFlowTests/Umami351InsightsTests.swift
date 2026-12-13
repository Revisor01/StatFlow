import XCTest
@testable import InsightFlow

/// Antwortformen aus Umami 3.5.1, geprüft gegen eine eigene Instanz am 13.12.2026; Namen ersetzt, Zahlen echt.
final class Umami351InsightsTests: XCTestCase {

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: - Gespeicherte Trichter

    func testFunnelChartDecodesAndReadsLocalTime() throws {
        let points = try decode([UmamiConversionPoint].self, """
        [{"t":"2026-11-13T00:00:00Z","entered":8,"converted":0},
         {"t":"2026-11-30T00:00:00Z","entered":19,"converted":2}]
        """)

        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points[1].entered, 19)
        XCTAssertEqual(points[1].converted, 2)
        XCTAssertEqual(points[1].rate, 2.0 / 19.0, accuracy: 0.0001)
        XCTAssertEqual(points[0].rate, 0)

        let date = try XCTUnwrap(points[0].date)
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour], from: date)
        XCTAssertEqual(parts.year, 2026)
        XCTAssertEqual(parts.month, 11)
        XCTAssertEqual(parts.day, 13)
        XCTAssertEqual(parts.hour, 0, "Umami schreibt die Ortszeit mit Z, sie darf nicht verschoben werden")
    }

    func testFunnelChartWithoutEntriesHasZeroRate() {
        XCTAssertEqual(UmamiConversionPoint(t: "2026-12-01", entered: 0, converted: 0).rate, 0)
    }

    func testFunnelTimesKeepNullAsNoData() throws {
        let times = try decode(UmamiFunnelTimes.self, """
        {"total":null,"steps":[null,12,null,null,null]}
        """)

        XCTAssertNil(times.total)
        XCTAssertEqual(times.steps.count, 5)
        XCTAssertNil(times.steps[0])
        XCTAssertEqual(times.steps[1], 12)
        XCTAssertNil(times.steps[2])
    }

    func testFunnelTimesWithTotal() throws {
        let times = try decode(UmamiFunnelTimes.self, """
        {"total":95,"steps":[null,12,83]}
        """)

        XCTAssertEqual(times.total, 95)
        XCTAssertEqual(times.steps, [nil, 12, 83])
    }

    func testFunnelBreakdownDecodesVisitorsPerStep() throws {
        let rows = try decode([UmamiFunnelBreakdownRow].self, """
        [{"name":"mobile","visitors":[103,18,0,0,0]},
         {"name":"laptop","visitors":[74,15,0,0,0]},
         {"name":"desktop","visitors":[22,8,0,0,0]}]
        """)

        XCTAssertEqual(rows.map(\.name), ["mobile", "laptop", "desktop"])
        XCTAssertEqual(rows[0].visitors, [103, 18, 0, 0, 0])
        XCTAssertEqual(rows[0].conversionRate, 0)
    }

    func testFunnelBreakdownRateUsesFirstAndLastStep() throws {
        let rows = try decode([UmamiFunnelBreakdownRow].self, """
        [{"name":"DE","visitors":[169,39]},{"name":"","visitors":[0,0]}]
        """)

        XCTAssertEqual(rows[0].conversionRate, 39.0 / 169.0, accuracy: 0.0001)
        XCTAssertEqual(rows[1].conversionRate, 0, "Ohne Einstieg keine Division durch null")
    }

    func testFunnelSummaryFromSteps() throws {
        let steps = try decode([FunnelStep].self, """
        [{"type":"path","value":"/","visitors":199,"previous":0,"dropped":0,"dropoff":null,"remaining":1},
         {"type":"event","value":"schritt-b","visitors":41,"previous":199,"dropped":158,"dropoff":0.7939698492462312,"remaining":0.20603015075376885},
         {"type":"event","value":"schritt-c","visitors":7,"previous":41,"dropped":34,"dropoff":0.829,"remaining":0.035}]
        """)

        let summary = FunnelConversionSummary(steps: steps)
        XCTAssertEqual(summary.entered, 199)
        XCTAssertEqual(summary.converted, 7)
        XCTAssertEqual(summary.rate, 7.0 / 199.0, accuracy: 0.0001)
        XCTAssertEqual(FunnelConversionSummary(steps: []).rate, 0)
    }

    // MARK: - Gespeicherte Ziele

    func testGoalSummaryDecodes() throws {
        let summary = try decode(UmamiGoalSummary.self, """
        {"completions":13,"median":34}
        """)

        XCTAssertEqual(summary.completions, 13)
        XCTAssertEqual(summary.median, 34)
    }

    func testGoalSummaryWithoutConversionHasNoMedian() throws {
        let summary = try decode(UmamiGoalSummary.self, """
        {"completions":0,"median":null}
        """)

        XCTAssertEqual(summary.completions, 0)
        XCTAssertNil(summary.median)
    }

    func testGoalSummaryAcceptsCountAsString() throws {
        let summary = try decode(UmamiGoalSummary.self, """
        {"completions":"68","median":13}
        """)

        XCTAssertEqual(summary.completions, 68)
    }

    func testGoalChartDecodes() throws {
        let points = try decode([UmamiConversionPoint].self, """
        [{"t":"2026-11-13T00:00:00Z","entered":9,"converted":1},
         {"t":"2026-11-22T00:00:00Z","entered":21,"converted":6}]
        """)

        XCTAssertEqual(points.map(\.entered), [9, 21])
        XCTAssertEqual(points.map(\.converted), [1, 6])
    }

    func testGoalBreakdownDecodes() throws {
        let rows = try decode([UmamiGoalBreakdownRow].self, """
        [{"name":"chrome","visitors":148,"converted":21},
         {"name":"ios","visitors":46,"converted":6},
         {"name":"android","visitors":1,"converted":0}]
        """)

        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].visitors, 148)
        XCTAssertEqual(rows[0].converted, 21)
        XCTAssertEqual(rows[0].conversionRate, 21.0 / 148.0, accuracy: 0.0001)
        XCTAssertEqual(rows[2].conversionRate, 0)
    }

    // MARK: - strict im gespeicherten Trichter

    func testReportParametersReadStrict() throws {
        let report = try decode(Report.self, """
        {"id":"r1","userId":"u1","websiteId":"w1","type":"funnel","name":"Funnel","description":"",
         "parameters":{"steps":[{"type":"path","value":"/"},{"type":"event","value":"schritt-b"}],"window":60,"strict":true},
         "createdAt":"2026-12-01T10:00:00.000Z","updatedAt":"2026-12-01T10:00:00.000Z"}
        """)

        XCTAssertEqual(report.parameters?.strict, true)
        XCTAssertEqual(report.parameters?.window, 60)
        XCTAssertEqual(report.parameters?.steps?.count, 2)
    }

    func testReportParametersWithoutStrictStayNil() throws {
        let report = try decode(Report.self, """
        {"id":"r1","userId":"u1","websiteId":"w1","type":"funnel","name":"Funnel","description":"",
         "parameters":{"steps":[{"type":"path","value":"/"},{"type":"event","value":"schritt-b"}],"window":60},
         "createdAt":"2026-12-01T10:00:00.000Z","updatedAt":null}
        """)

        XCTAssertNil(report.parameters?.strict)
    }

    // MARK: - Versionsweiche

    func testMissingRouteIsHTML404() {
        let html = Data("<!DOCTYPE html><html lang=\"en\"><head></head><body>404</body></html>".utf8)

        XCTAssertTrue(UmamiAPI.conversionRouteMissing(statusCode: 404, data: html))
    }

    func testMissingObjectIsNotMissingRoute() {
        let json = Data("""
        {"error":{"message":"Not found","code":"not-found","status":404}}
        """.utf8)

        XCTAssertFalse(UmamiAPI.conversionRouteMissing(statusCode: 404, data: json))
    }

    func testOtherStatusIsNotMissingRoute() {
        let html = Data("<html>error</html>".utf8)

        XCTAssertFalse(UmamiAPI.conversionRouteMissing(statusCode: 200, data: Data("[]".utf8)))
        XCTAssertFalse(UmamiAPI.conversionRouteMissing(statusCode: 500, data: html))
        XCTAssertFalse(UmamiAPI.conversionRouteMissing(statusCode: 401, data: html))
    }

    // MARK: - Ereignisdaten mit grandTotal

    func testEventDataValuesDecodeGrandTotal() throws {
        let values = try decode([EventDataValue].self, """
        [{"value":"0-10s","total":164,"grandTotal":294},{"value":"10-30s","total":56,"grandTotal":294}]
        """)

        XCTAssertEqual(values[0].grandTotal, 294)
        XCTAssertEqual(values[1].total, 56)
    }

    func testEventDataValuesBefore351HaveNoGrandTotal() throws {
        let values = try decode([EventDataValue].self, """
        [{"value":"25","total":119},{"value":"50","total":80}]
        """)

        XCTAssertNil(values[0].grandTotal)
        let summary = EventDataValueSummary(values: values)
        XCTAssertEqual(summary.total, 199)
        XCTAssertEqual(summary.others, 0)
    }

    func testSummaryUsesGrandTotalAndShowsOthers() {
        let values = [
            EventDataValue(value: "a", total: 50, grandTotal: 1000),
            EventDataValue(value: "b", total: 150, grandTotal: 1000)
        ]

        let summary = EventDataValueSummary(values: values)
        XCTAssertEqual(summary.total, 1000)
        XCTAssertEqual(summary.others, 800)
        XCTAssertEqual(summary.values.map(\.value), ["b", "a"])
    }

    func testSummaryWithoutRestHasNoOthers() {
        let values = [
            EventDataValue(value: "a", total: 130, grandTotal: 294),
            EventDataValue(value: "b", total: 164, grandTotal: 294)
        ]

        let summary = EventDataValueSummary(values: values)
        XCTAssertEqual(summary.total, 294)
        XCTAssertEqual(summary.others, 0)
    }

    func testSummaryNeverGoesBelowShownValues() {
        let values = [EventDataValue(value: "a", total: 10, grandTotal: 4)]

        let summary = EventDataValueSummary(values: values)
        XCTAssertEqual(summary.total, 10)
        XCTAssertEqual(summary.others, 0)
    }

    // MARK: - Ladezeiten ohne Messung

    func testPerformanceChartNullIsNoMeasurement() throws {
        struct ChartResponse: Decodable { let chart: [UmamiPerformanceChartPoint] }
        let chart = try decode(ChartResponse.self, """
        {"chart":[{"t":"2026-11-18T00:00:00Z","p50":1493,"p75":1712,"p95":2599.1999999999994},
                  {"t":"2026-11-19T00:00:00Z","p50":null,"p75":null,"p95":null},
                  {"t":"2026-11-20T00:00:00Z","p50":1860,"p75":1860,"p95":1860}]}
        """).chart

        XCTAssertTrue(chart[0].hasMeasurement)
        XCTAssertFalse(chart[1].hasMeasurement)
        XCTAssertEqual(chart[2].p75, 1860)
    }

    @MainActor
    func testChartPointsLeaveGapForMissingDay() throws {
        struct ChartResponse: Decodable { let chart: [UmamiPerformanceChartPoint] }
        let chart = try decode(ChartResponse.self, """
        {"chart":[{"t":"2026-11-17T00:00:00Z","p50":1286.5,"p75":2418.25,"p95":4395.6},
                  {"t":"2026-11-18T00:00:00Z","p50":1493,"p75":1712,"p95":2599.2},
                  {"t":"2026-11-19T00:00:00Z","p50":null,"p75":null,"p95":null},
                  {"t":"2026-11-20T00:00:00Z","p50":1860,"p75":1860,"p95":1860}]}
        """).chart

        let points = WebVitalsViewModel.chartPoints(from: chart)
        XCTAssertEqual(points.count, 3, "Der Tag ohne Messung ist kein Punkt mit 0")
        XCTAssertFalse(points.contains { $0.p75 == 0 })
        XCTAssertEqual(points.map(\.segment), [0, 0, 1])
    }

    func testPerformanceMetricWithCountZeroIsNoMeasurement() throws {
        let metrics = try decode([UmamiPerformanceMetric].self, """
        [{"name":"/a/","p50":null,"p75":null,"p95":null,"count":0},
         {"name":"/b/","p50":796,"p75":1436,"p95":3147.6,"count":135}]
        """)

        XCTAssertFalse(metrics[0].hasMeasurement)
        XCTAssertTrue(metrics[1].hasMeasurement)
        XCTAssertEqual(metrics[1].count, 135)
    }

    @MainActor
    func testUnmeasuredPagesComeLast() throws {
        let metrics = try decode([UmamiPerformanceMetric].self, """
        [{"name":"/ohne/","p50":null,"p75":null,"p95":null,"count":0},
         {"name":"/langsam/","p50":1210.5,"p75":1523.75,"p95":3498,"count":118},
         {"name":"/auch-ohne/","p50":null,"p75":null,"p95":null,"count":0},
         {"name":"/schnell/","p50":796,"p75":1436,"p95":3147.6,"count":135}]
        """)

        let pages = WebVitalsViewModel.topPages(from: metrics)
        XCTAssertEqual(pages.map(\.name), ["/langsam/", "/schnell/", "/ohne/", "/auch-ohne/"])

        let limited = WebVitalsViewModel.topPages(from: metrics, limit: 2)
        XCTAssertEqual(limited.map(\.name), ["/langsam/", "/schnell/"])
    }

    // MARK: - Sitzung und Datenzeitraum

    func testSessionDecodesCountersAsStrings() throws {
        let session = try decode(Session.self, """
        {"id":"s1","websiteId":"w1","browser":"ios","os":"iOS","device":"mobile","screen":"390x844",
         "language":"de-DE","country":"DE","region":"DE-SH","city":"Kiel","referrerDomain":null,
         "firstAt":"2026-12-12T09:00:00.000Z","lastAt":"2026-12-12T09:00:15.000Z",
         "visits":1,"views":"2","events":"5","totaltime":"15","canDelete":true,"distinctIds":[],"stitchedSessionCount":1}
        """)

        XCTAssertEqual(session.visits, 1)
        XCTAssertEqual(session.views, 2)
        XCTAssertEqual(session.events, 5)
        XCTAssertEqual(session.totaltime, 15)
    }

    func testSessionDecodesCountersAsNumbers() throws {
        let session = try decode(Session.self, """
        {"id":"s1","websiteId":"w1","visits":3,"views":7,"createdAt":"2026-12-12T09:00:00.000Z"}
        """)

        XCTAssertEqual(session.visits, 3)
        XCTAssertEqual(session.views, 7)
        XCTAssertNil(session.events)
        XCTAssertNil(session.totaltime)
    }

    func testDateRangeOfWebsiteWithoutData() throws {
        let response = try decode(DateRangeResponse.self, """
        {"startDate":null,"endDate":null}
        """)

        let range = UmamiDataDateRange(from: response)
        XCTAssertNil(range.startDate)
        XCTAssertNil(range.endDate)
        XCTAssertFalse(range.contains(Date()))
    }

    func testDateRangeWithData() throws {
        let response = try decode(DateRangeResponse.self, """
        {"startDate":"2026-03-01T08:15:00.000Z","endDate":"2026-12-12T21:40:00.000Z"}
        """)

        let range = UmamiDataDateRange(from: response)
        XCTAssertNotNil(range.startDate)
        XCTAssertNotNil(range.endDate)
    }

    // MARK: - Dauer

    func testDurationFormatting() {
        XCTAssertEqual(ConversionDurationFormatter.string(seconds: 12), "12 s")
        XCTAssertEqual(ConversionDurationFormatter.string(seconds: 60), "1 min")
        XCTAssertEqual(ConversionDurationFormatter.string(seconds: 185), "3 min 5 s")
        XCTAssertEqual(ConversionDurationFormatter.string(seconds: 7800), "2 h 10 min")
        XCTAssertEqual(ConversionDurationFormatter.string(seconds: 3600), "1 h")
    }
}
