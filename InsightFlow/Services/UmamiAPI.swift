import Foundation
import os

actor UmamiAPI: AnalyticsProvider {
    static let shared = UmamiAPI()

    private var _baseURL: URL?
    private var _token: String?

    /// Umami Cloud per API-Key; die Basis `…/v1` enthält `api` schon, daher kein `api/`-Präfix.
    private var _isCloud: Bool = false

    /// Basis der Umami-Cloud-API, die Region folgt aus dem Schlüssel.
    static let cloudBaseURL = "https://api.umami.is/v1"

    /// Erkennt Umami Cloud an der Adresse, auch an der Weboberfläche `cloud.umami.is`.
    static func isCloudURL(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return false }
        return host == "api.umami.is" || host == "cloud.umami.is"
    }

    /// Active filters set by the ViewModel — applied to all data-fetching calls.
    var activeFilters: [PlausibleQueryFilter] = []

    func setFilters(_ filters: [PlausibleQueryFilter]) {
        activeFilters = filters
    }

    /// Zeitzone des Geräts, damit Umami wie das Widget einteilt.
    private var timezoneQueryItem: URLQueryItem {
        URLQueryItem(name: "timezone", value: TimeZone.current.identifier)
    }

    /// Segment-UUID, die an alle Datenabfragen angehängt wird (v3).
    var activeSegmentId: String?

    /// Cohort-UUID, die an alle Datenabfragen angehängt wird (v3).
    var activeCohortId: String?

    /// Verknüpfung mehrerer Filter: `all` (UND) oder `any` (ODER).
    var filterMatch: UmamiFilterMatch?

    /// Nur Sessions ohne Bounce berücksichtigen (v3-Parameter `excludeBounce`).
    var excludeBounce: Bool = false

    func setSegment(_ segmentId: String?) {
        activeSegmentId = segmentId
    }

    func setCohort(_ cohortId: String?) {
        activeCohortId = cohortId
    }

    func setFilterMatch(_ match: UmamiFilterMatch?) {
        filterMatch = match
    }

    func setExcludeBounce(_ exclude: Bool) {
        excludeBounce = exclude
    }

    /// Filter als Query-Parameter im v3-Format `<operator>.<value>`, mehrfache Dimensionen mit Suffix, dazu segment/cohort/match/excludeBounce.
    private var filterQueryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        var seen: [String: Int] = [:]

        for filter in activeFilters {
            guard let dimension = Self.umamiFilterName(for: filter.dimension) else { continue }
            guard !filter.values.isEmpty else { continue }

            let op = Self.umamiOperator(for: filter.operator_)
            let encodedValue: String
            if op == "eq" || op == "neq" {
                // Gleichheitsoperatoren akzeptieren eine Werteliste.
                encodedValue = "\(op).\(filter.values.joined(separator: ","))"
            } else {
                encodedValue = "\(op).\(filter.values[0])"
            }

            let count = (seen[dimension] ?? 0) + 1
            seen[dimension] = count
            // Der erste Filter je Dimension bleibt unsuffigiert.
            let name = count == 1 ? dimension : "\(dimension)\(count)"
            items.append(URLQueryItem(name: name, value: encodedValue))
        }

        if let activeSegmentId {
            items.append(URLQueryItem(name: "segment", value: activeSegmentId))
        }
        if let activeCohortId {
            items.append(URLQueryItem(name: "cohort", value: activeCohortId))
        }
        if let filterMatch {
            items.append(URLQueryItem(name: "match", value: filterMatch.rawValue))
        }
        if excludeBounce {
            items.append(URLQueryItem(name: "excludeBounce", value: "true"))
        }

        return items
    }

    /// Erlaubte Filterspalten laut `filterParams` in Umami v3.
    private static let umamiFilterNames: Set<String> = [
        "path", "referrer", "title", "query", "os", "browser", "device",
        "country", "region", "city", "tag", "hostname", "distinctId",
        "language", "event", "utmSource", "utmMedium", "utmCampaign",
        "utmContent", "utmTerm"
    ]

    /// Mappt Plausible-Dimensionsnamen auf Umami-Spalten.
    private static func umamiFilterName(for dimension: String) -> String? {
        if umamiFilterNames.contains(dimension) { return dimension }

        let mapping: [String: String] = [
            "visit:source": "referrer",
            "visit:referrer": "referrer",
            "visit:country": "country",
            "visit:region": "region",
            "visit:city": "city",
            "visit:device": "device",
            "visit:browser": "browser",
            "visit:os": "os",
            "visit:utm_source": "utmSource",
            "visit:utm_medium": "utmMedium",
            "visit:utm_campaign": "utmCampaign",
            "visit:utm_content": "utmContent",
            "visit:utm_term": "utmTerm",
            "event:page": "path",
            "event:name": "event",
            "event:hostname": "hostname",
            "event:props:title": "title"
        ]
        return mapping[dimension]
    }

    /// Übersetzt die Plausible-Operatoren in Umamis Kurzform (`OPERATORS`).
    private static func umamiOperator(for op: PlausibleFilterOperator) -> String {
        switch op {
        case .is_: return "eq"
        case .isNot: return "neq"
        case .contains: return "c"
        case .doesNotContain: return "dnc"
        case .matches, .matchesWildcard: return "re"
        case .matchesNot, .matchesWildcardNot: return "nre"
        }
    }

    // MARK: - AnalyticsProvider Protocol

    nonisolated let providerType: AnalyticsProviderType = .umami

    nonisolated var serverURL: String {
        KeychainService.load(for: .serverURL) ?? ""
    }

    nonisolated var isAuthenticated: Bool {
        KeychainService.load(for: .token) != nil
    }

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)

            let formatters = [
                ISO8601DateFormatter(),
                {
                    let f = ISO8601DateFormatter()
                    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    return f
                }()
            ]

            for formatter in formatters {
                if let date = formatter.date(from: dateString) {
                    return date
                }
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Cannot decode date: \(dateString)"
            )
        }
        return decoder
    }()

    func configure(baseURL: URL, token: String) {
        self._baseURL = baseURL
        self._token = token
        self._isCloud = Self.isCloudURL(baseURL.absoluteString)
        self._hasFeatureRoutes = nil
        self._hasConversionRoutes = nil
    }

    func clearConfiguration() {
        self._baseURL = nil
        self._token = nil
        self._isCloud = false
        self._hasFeatureRoutes = nil
        self._hasConversionRoutes = nil
    }

    /// Reconfigure from Keychain - called when switching accounts
    func reconfigureFromKeychain() {
        if let serverURL = KeychainService.load(for: .serverURL),
           let url = URL(string: serverURL),
           let token = KeychainService.load(for: .token) {
            self._baseURL = url
            self._token = token
            self._isCloud = Self.isCloudURL(serverURL)
        } else {
            self._baseURL = nil
            self._token = nil
            self._isCloud = false
        }
        // Die Erkennung gehört zum Server, nicht zur App: bei jedem Wechsel neu.
        self._hasFeatureRoutes = nil
        self._hasConversionRoutes = nil
    }

    // MARK: - Routenwahl (Umami 3.4)

    /// Ob der Server die 3.4-Routen kennt (nil = ungeprüft); ältere liefern dort 404 mit HTML.
    private var _hasFeatureRoutes: Bool?

    /// Verhindert doppelte Erkennungsanfragen.
    private var featureRouteProbe: Task<Bool, Never>?

    /// Prüft je Server an `performance/stats`, ob die 3.4-Routen da sind; nur JSON oder 404 wird gemerkt.
    private func hasFeatureRoutes(websiteId: String) async -> Bool {
        if let known = _hasFeatureRoutes { return known }
        if let probe = featureRouteProbe { return await probe.value }

        let probe = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            return await self.probeFeatureRoutes(websiteId: websiteId)
        }
        featureRouteProbe = probe
        let result = await probe.value
        featureRouteProbe = nil
        return result
    }

    private func probeFeatureRoutes(websiteId: String) async -> Bool {
        let now = Date()
        let start = now.addingTimeInterval(-3600)

        do {
            _ = try await request(
                endpoint: "api/websites/\(websiteId)/performance/stats",
                queryItems: [
                    URLQueryItem(name: "startAt", value: String(Int(start.timeIntervalSince1970 * 1000))),
                    URLQueryItem(name: "endAt", value: String(Int(now.timeIntervalSince1970 * 1000)))
                ]
            )
            _hasFeatureRoutes = true
            Logger.api.debug("Umami: Auswertungs-Routen aus 3.4 vorhanden")
            return true
        } catch APIError.serverError(404) {
            _hasFeatureRoutes = false
            Logger.api.debug("Umami: älterer Server, Report-Routen werden verwendet")
            return false
        } catch {
            // Unklar — nicht merken, damit die nächste Abfrage erneut prüft.
            Logger.api.debug("Umami: Routenerkennung nicht möglich (\(error.localizedDescription)), Report-Routen werden verwendet")
            return false
        }
    }

    /// Zeitraum als Millisekunden-Paar, wie die 3.4-Routen es erwarten.
    private func featureRouteDateItems(_ dateRange: DateRange) -> [URLQueryItem] {
        let dates = dateRange.dates
        return [
            URLQueryItem(name: "startAt", value: String(Int(dates.start.timeIntervalSince1970 * 1000))),
            URLQueryItem(name: "endAt", value: String(Int(dates.end.timeIntervalSince1970 * 1000)))
        ]
    }

    // MARK: - AnalyticsProvider - Authentication

    nonisolated func authenticate(serverURL: String, credentials: AnalyticsCredentials) async throws {
        // Umami Cloud: der API-Key ist das Bearer-Token, `POST /api/auth/login` gibt 404.
        if case .umamiCloud(let apiKey) = credentials {
            let cloudURL = Self.cloudBaseURL
            guard let url = URL(string: cloudURL) else {
                throw APIError.invalidURL
            }

            try await verifyAPIKey(baseURL: url, apiKey: apiKey, isCloud: true)

            try KeychainService.save(cloudURL, for: .serverURL)
            try KeychainService.save(apiKey, for: .token)
            try KeychainService.save(AnalyticsProviderType.umami.rawValue, for: .providerType)

            await configure(baseURL: url, token: apiKey)
            return
        }

        // Eigene Instanz mit API-Schlüssel (ab 3.4) als Bearer, ohne zweiten Faktor und ohne Ablauf.
        if case .umamiSelfHostedKey(let apiKey) = credentials {
            guard let url = URL(string: serverURL) else {
                throw APIError.invalidURL
            }

            // Die Cloud hat eine feste Basis, hier landete man auf einem fehlenden Pfad.
            if Self.isCloudURL(serverURL) {
                throw APIError.umamiCloudRequiresAPIKey
            }

            try await verifyAPIKey(baseURL: url, apiKey: apiKey, isCloud: false)

            try KeychainService.save(serverURL, for: .serverURL)
            try KeychainService.save(apiKey, for: .token)
            try KeychainService.save(AnalyticsProviderType.umami.rawValue, for: .providerType)

            await configure(baseURL: url, token: apiKey)
            return
        }

        guard case .umami(let username, let password) = credentials else {
            throw APIError.authenticationFailed
        }

        guard let url = URL(string: serverURL) else {
            throw APIError.invalidURL
        }

        // Sonst erschiene nur ein generisches „Anmeldung fehlgeschlagen“ wie bei einem Tippfehler.
        if Self.isCloudURL(serverURL) {
            throw APIError.umamiCloudRequiresAPIKey
        }

        // Ohne Rückfrage: ein zweiter Faktor braucht die Login-Ansicht.
        guard case .token(let session) = try await login(
            baseURL: url,
            username: username,
            password: password
        ) else {
            throw APIError.twoFactorRequired
        }

        try KeychainService.save(serverURL, for: .serverURL)
        try KeychainService.save(session.token, for: .token)
        try KeychainService.save(username, for: .username)
        try KeychainService.save(AnalyticsProviderType.umami.rawValue, for: .providerType)

        await configure(baseURL: url, token: session.token)
    }

    /// Prüft einen API-Schlüssel gegen eine echte Route; die Cloud antwortet ohne Schlüssel 400, mit ungültigem 401.
    private nonisolated func verifyAPIKey(baseURL: URL, apiKey: String, isCloud: Bool) async throws {
        let path = isCloud ? "websites" : "api/websites"
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        switch httpResponse.statusCode {
        case 200...299:
            return
        case 400, 401, 403:
            throw APIError.invalidAPIKey
        default:
            throw APIError.serverError(httpResponse.statusCode)
        }
    }

    // MARK: - AnalyticsProvider - Websites

    func getAnalyticsWebsites() async throws -> [AnalyticsWebsite] {
        let websites = try await getAllAccessibleWebsites()
        return websites.map { website in
            AnalyticsWebsite(
                id: website.id,
                name: website.name,
                domain: website.domain ?? website.name,
                shareId: website.shareId,
                provider: .umami,
                teamName: website.teamName
            )
        }
    }

    // MARK: - AnalyticsProvider - Stats

    func getAnalyticsStats(websiteId: String, dateRange: DateRange) async throws -> AnalyticsStats {
        let stats = try await getStats(websiteId: websiteId, dateRange: dateRange)
        return AnalyticsStats(
            visitors: StatValue(value: stats.visitors.value, change: stats.visitors.change),
            pageviews: StatValue(value: stats.pageviews.value, change: stats.pageviews.change),
            visits: StatValue(value: stats.visits.value, change: stats.visits.change),
            bounces: StatValue(value: stats.bounces.value, change: stats.bounces.change),
            totaltime: StatValue(value: stats.totaltime.value, change: stats.totaltime.change)
        )
    }

    func getPageviewsData(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsChartPoint] {
        let data = try await getPageviews(websiteId: websiteId, dateRange: dateRange)
        return data.pageviews.map { point in
            AnalyticsChartPoint(date: point.date, value: point.value)
        }
    }

    func getVisitorsData(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsChartPoint] {
        let data = try await getPageviews(websiteId: websiteId, dateRange: dateRange)
        return data.sessions.map { point in
            AnalyticsChartPoint(date: point.date, value: point.value)
        }
    }

    // MARK: - AnalyticsProvider - Realtime

    func getRealtimeData(websiteId: String) async throws -> AnalyticsRealtimeData {
        let realtime = try await getRealtime(websiteId: websiteId)
        let pageviewEvents = realtime.events.filter { $0.isPageview }
        let customEvents = realtime.events.filter { !$0.isPageview && !$0.isSession }
        return AnalyticsRealtimeData(
            activeVisitors: realtime.totals?.visitors ?? 0,
            pageviews: pageviewEvents.map { pv in
                AnalyticsPageview(
                    url: pv.urlPath ?? "",
                    referrer: pv.referrerDomain,
                    timestamp: pv.createdDate,
                    country: pv.country,
                    city: nil
                )
            },
            events: customEvents.map { ev in
                AnalyticsEvent(
                    name: ev.eventName ?? "",
                    url: ev.urlPath ?? "",
                    timestamp: ev.createdDate
                )
            }
        )
    }

    // MARK: - AnalyticsProvider - Metrics

    func getPages(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .path)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getReferrers(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .referrer)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getCountries(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .country)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getDevices(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .device)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getBrowsers(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .browser)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getOS(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let metrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .os)
        return metrics.map { AnalyticsMetricItem(name: $0.name, value: $0.value) }
    }

    func getRegions(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .region)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getCities(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .city)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getPageTitles(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .title, limit: 50)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getLanguages(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .language)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getScreens(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .screen)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getEvents(websiteId: String, dateRange: DateRange) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .event)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getRealtimeTopPages(websiteId: String, limit: Int = 10) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: .today, type: .path, limit: limit)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getRealtimeCountries(websiteId: String, limit: Int = 10) async throws -> [AnalyticsMetricItem] {
        let items = try await getMetrics(websiteId: websiteId, dateRange: .today, type: .country, limit: limit)
        return items.map { AnalyticsMetricItem(name: $0.name, value: $0.y) }
    }

    func getRealtimePageviews(websiteId: String) async throws -> Int {
        return try await getActiveVisitors(websiteId: websiteId)
    }

    // MARK: - Authentication

    /// Ergebnis eines Logins; ab 3.3 kommt bei Zwei-Faktor statt Token ein `partialToken` für `api/2fa/verify`.
    enum LoginResult: Sendable {
        case token(UmamiLoginSession)
        case twoFactorRequired(partialToken: String)
    }

    nonisolated func login(baseURL: URL, username: String, password: String) async throws -> LoginResult {
        let loginURL = baseURL.appendingPathComponent("api/auth/login")

        var request = URLRequest(url: loginURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        // Die Cloud erwartet "email", self-hosted nimmt beide, also beide senden.
        let body = ["username": username, "email": username, "password": password]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            throw APIError.authenticationFailed
        }

        let loginResponse = try JSONDecoder().decode(UmamiAuthResponse.self, from: data)

        if let token = loginResponse.token {
            try await ensureSessionUsable(baseURL: baseURL, token: token)
            return .token(UmamiLoginSession(token: token, passwordChangeRequired: loginResponse.passwordChangeRequired))
        }

        if loginResponse.requiresTwoFactor == true, let partialToken = loginResponse.partialToken {
            return .twoFactorRequired(partialToken: partialToken)
        }

        throw APIError.invalidResponse
    }

    /// Schließt einen Zwei-Faktor-Login mit TOTP- oder Backup-Code ab (`POST api/2fa/verify`, ab 3.3).
    nonisolated func verifyTwoFactor(
        baseURL: URL,
        partialToken: String,
        code: String,
        isBackupCode: Bool = false
    ) async throws -> UmamiLoginSession {
        let verifyURL = baseURL.appendingPathComponent("api/2fa/verify")

        var request = URLRequest(url: verifyURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(partialToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        // Das Schema akzeptiert exakt eines der beiden Felder, keine Kombination.
        let body = isBackupCode ? ["backupCode": code] : ["token": code]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        // Falscher Code gibt 400, Sperre nach Fehlversuchen 429.
        guard httpResponse.statusCode == 200 else {
            struct ErrorResponse: Codable {
                struct Body: Codable {
                    let code: String?
                    let lockedUntil: Double?
                }
                let error: Body?
            }

            let parsed = try? JSONDecoder().decode(ErrorResponse.self, from: data)

            if httpResponse.statusCode == 429 {
                throw APIError.twoFactorLocked(until: parsed?.error?.lockedUntil)
            }

            switch parsed?.error?.code {
            case "two-factor-error-invalid-code",
                 "two-factor-error-invalid-backup-code",
                 "two-factor-error-code-used":
                throw APIError.twoFactorInvalidCode
            default:
                throw APIError.authenticationFailed
            }
        }

        let verifyResponse = try JSONDecoder().decode(UmamiAuthResponse.self, from: data)
        guard let token = verifyResponse.token else {
            throw APIError.invalidResponse
        }
        try await ensureSessionUsable(baseURL: baseURL, token: token)
        return UmamiLoginSession(token: token, passwordChangeRequired: verifyResponse.passwordChangeRequired)
    }

    /// Umami ab 3.5 stellt bei erzwungener, nicht eingerichteter 2FA ein Token aus, das jede Datenroute mit 403 ablehnt.
    nonisolated func ensureSessionUsable(baseURL: URL, token: String) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/me"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        // Nur das eindeutige Signal bricht ab, sonst bliebe der Login an älteren Servern hängen.
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            return
        }
        guard let httpResponse = result.1 as? HTTPURLResponse else { return }

        if Self.isTwoFactorSetupRequired(statusCode: httpResponse.statusCode, data: result.0) {
            throw APIError.twoFactorSetupRequired
        }
    }

    /// Erkennt `two-factor-error-setup-required`, verschachtelt unter `error` wie in `forbidden()` oder flach.
    static func isTwoFactorSetupRequired(statusCode: Int, data: Data) -> Bool {
        guard statusCode == 403 else { return false }
        return errorCode(in: data) == "two-factor-error-setup-required"
    }

    static func errorCode(in data: Data) -> String? {
        struct Body: Decodable { let code: String? }
        struct Envelope: Decodable {
            let error: Body?
            let code: String?
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        return envelope.error?.code ?? envelope.code
    }

    /// Übersetzt eine Fehlerantwort der Datenrouten in einen `APIError`.
    static func apiError(statusCode: Int, data: Data, sentCohort: Bool = false) -> APIError {
        if statusCode == 401 {
            return .unauthorized
        }
        if isTwoFactorSetupRequired(statusCode: statusCode, data: data) {
            return .twoFactorSetupRequired
        }
        if isRetiredCohortError(statusCode: statusCode, data: data, sentCohort: sentCohort) {
            return .cohortNeedsUpdate
        }
        return .serverError(statusCode)
    }

    /// Umami ab 3.5 wirft bei Kohorten mit abgeschaffter Aktion einen unbehandelten Fehler, die Antwort ist ein 500 ohne Code.
    static func isRetiredCohortError(statusCode: Int, data: Data, sentCohort: Bool) -> Bool {
        guard sentCohort, (500...599).contains(statusCode) else { return false }
        return statusCode == 500 || String(decoding: data, as: UTF8.self).contains("retired action")
    }

    // MARK: - Websites

    /// Eigene Websites, paginiert, weil Umami ohne `pageSize` nur 20 liefert.
    func getWebsites() async throws -> [Website] {
        try await fetchAllPages(endpoint: "api/websites") { data in
            try self.decoder.decode(WebsiteResponse.self, from: data).websites
        }
    }

    /// Eigene und Team-Websites (Teams ab 3.0); scheitert der Team-Abruf, bleiben die eigenen.
    func getAllAccessibleWebsites() async throws -> [Website] {
        try await getAllAccessibleWebsitesResult().websites
    }

    /// `teamsComplete` ist false, wenn Team-Websites fehlen könnten, dann nicht cachen.
    struct AccessibleWebsites: Sendable {
        let websites: [Website]
        let teamsComplete: Bool
    }

    func getAllAccessibleWebsitesResult() async throws -> AccessibleWebsites {
        let personal = try await getWebsites()

        let teams: [Team]
        do {
            teams = try await getMyTeams()
        } catch {
            // Bei Umami 2.x fehlt die Route, das ist kein Fehler; andere Ursachen bleiben im Log.
            Logger.api.debug("Teams nicht abrufbar, nutze nur eigene Websites: \(String(describing: error))")
            return AccessibleWebsites(websites: personal, teamsComplete: false)
        }

        guard !teams.isEmpty else {
            return AccessibleWebsites(websites: personal, teamsComplete: true)
        }

        // Teams parallel, ein fehlschlagendes reißt die übrigen nicht mit.
        var teamWebsites: [Website] = []
        var complete = true

        await withTaskGroup(of: (sites: [Website], ok: Bool).self) { group in
            for team in teams {
                group.addTask {
                    do {
                        let sites = try await self.getTeamWebsites(teamId: team.id)
                        return (sites.map { site in
                            var tagged = site
                            tagged.teamName = team.name
                            return tagged
                        }, true)
                    } catch {
                        Logger.api.error("Websites des Teams \(team.name) nicht abrufbar: \(String(describing: error))")
                        return ([], false)
                    }
                }
            }

            for await result in group {
                teamWebsites.append(contentsOf: result.sites)
                if !result.ok { complete = false }
            }
        }

        return AccessibleWebsites(
            websites: Self.merge(personal: personal, teamWebsites: teamWebsites),
            teamsComplete: complete
        )
    }

    /// Führt eigene und Team-Websites zusammen, bei doppelter ID gewinnt die eigene.
    static func merge(personal: [Website], teamWebsites: [Website]) -> [Website] {
        var seen = Set(personal.map(\.id))
        var combined = personal

        for site in teamWebsites where !seen.contains(site.id) {
            seen.insert(site.id)
            combined.append(site)
        }

        return combined
    }

    func getWebsite(websiteId: String) async throws -> Website {
        let data = try await request(endpoint: "api/websites/\(websiteId)")
        return try decoder.decode(Website.self, from: data)
    }

    // MARK: - Teams

    /// Teams des Kontos über `api/me/teams`, `api/admin/teams` ist Administratoren vorbehalten.
    func getMyTeams() async throws -> [Team] {
        try await fetchAllPages(endpoint: "api/me/teams") { data in
            try self.decoder.decode(TeamsResponse.self, from: data).data
        }
    }

    /// Websites eines Teams; anders als `includeTeams=1` genügt jede Mitgliedschaft.
    func getTeamWebsites(teamId: String) async throws -> [Website] {
        try await fetchAllPages(endpoint: "api/teams/\(teamId)/websites") { data in
            try self.decoder.decode(WebsiteResponse.self, from: data).websites
        }
    }

    /// Holt alle Seiten einer Liste, immer mit `orderBy`, sonst verschieben sich Team-Listen zwischen den Seiten.
    private func fetchAllPages<T>(
        endpoint: String,
        pageSize: Int = 100,
        orderBy: String = "name",
        decode: @escaping (Data) throws -> [T]
    ) async throws -> [T] {
        var all: [T] = []
        var page = 1

        // Obergrenze, falls ein Server immer volle Seiten liefert.
        while page <= 50 {
            let data = try await request(
                endpoint: endpoint,
                queryItems: [
                    URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "pageSize", value: String(pageSize)),
                    URLQueryItem(name: "orderBy", value: orderBy),
                    URLQueryItem(name: "sortDescending", value: "false"),
                ]
            )

            let items = try decode(data)
            all.append(contentsOf: items)

            if items.count < pageSize { break }
            page += 1
        }

        return all
    }

    // MARK: - Stats

    func getActiveVisitors(websiteId: String) async throws -> Int {
        let data = try await request(endpoint: "api/websites/\(websiteId)/active")
        let response = try decoder.decode(ActiveVisitorsResponse.self, from: data)
        return response.count
    }

    func getStats(websiteId: String, dateRange: DateRange) async throws -> WebsiteStats {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/stats",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                timezoneQueryItem
            ] + filterQueryItems
        )
        let response = try decoder.decode(WebsiteStatsResponse.self, from: data)
        return WebsiteStats(from: response)
    }

    func getPageviews(websiteId: String, dateRange: DateRange) async throws -> PageviewsData {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/pageviews",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "unit", value: dateRange.unit),
                timezoneQueryItem
            ] + filterQueryItems
        )
        return try decoder.decode(PageviewsData.self, from: data)
    }

    func getRealtime(websiteId: String) async throws -> RealtimeData {
        let data = try await request(endpoint: "api/realtime/\(websiteId)")
        return try decoder.decode(RealtimeData.self, from: data)
    }

    /// Maximale Anzahl Websites pro Batch-Charts-Anfrage (Server-Limit).
    static let batchChartsLimit = 20

    /// Ergebnis einer Batch-Charts-Abfrage.
    struct BatchCharts: Sendable {
        /// Verlaufsdaten je Website-ID.
        let charts: [String: [AnalyticsChartPoint]]
        /// true, wenn der Server die angefragte Auflösung statt 12-Stunden-Blöcken geliefert hat.
        let honoredUnit: Bool
    }

    /// Verlauf mehrerer Websites in einer Anfrage (`api/websites/charts`, ab 3.3), Sitzungen statt Aufrufe.
    func getWebsiteListCharts(
        websiteIds: [String],
        dateRange: DateRange
    ) async throws -> BatchCharts {
        guard !websiteIds.isEmpty else { return BatchCharts(charts: [:], honoredUnit: false) }

        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)
        let unit = dateRange.unit

        // Sekunden je Bucket; Monate sind ungleich lang und werden kalendarisch bestimmt.
        let stepSeconds: Double = unit == "hour" ? 3600 : 86400

        // So viele Werte müssen zurückkommen, damit die Auflösung stimmt.
        let expected = Self.expectedBucketCount(dateRange: dateRange)

        var result: [String: [AnalyticsChartPoint]] = [:]
        var honored = true

        // Höchstens 20 IDs je Anfrage, größere Listen in Blöcken.
        for chunk in stride(from: 0, to: websiteIds.count, by: Self.batchChartsLimit).map({
            Array(websiteIds[$0..<min($0 + Self.batchChartsLimit, websiteIds.count)])
        }) {
            let data = try await request(
                endpoint: "api/websites/charts",
                queryItems: [
                    URLQueryItem(name: "ids", value: chunk.joined(separator: ",")),
                    URLQueryItem(name: "startAt", value: String(startAt)),
                    URLQueryItem(name: "endAt", value: String(endAt)),
                    URLQueryItem(name: "unit", value: unit),
                    timezoneQueryItem
                ]
            )

            struct ChartsResponse: Codable {
                struct Entry: Codable {
                    let values: [Int]
                    let total: Int
                }
                let data: [String: Entry]
            }

            let response = try decoder.decode(ChartsResponse.self, from: data)

            for (websiteId, entry) in response.data {
                // Weicht die Anzahl ab, hat der Server `unit` ignoriert.
                if let expected, abs(entry.values.count - expected) > 1 {
                    honored = false
                }

                result[websiteId] = entry.values.enumerated().map { index, value in
                    let date: Date
                    if unit == "month" {
                        date = Calendar.current.date(
                            byAdding: .month, value: index, to: dates.start
                        ) ?? dates.start
                    } else {
                        date = dates.start.addingTimeInterval(Double(index) * stepSeconds)
                    }
                    return AnalyticsChartPoint(date: date, value: value)
                }
            }
        }

        return BatchCharts(charts: result, honoredUnit: honored)
    }

    /// Erwartete Bucket-Anzahl, nil bei Monatsauflösung.
    static func expectedBucketCount(dateRange: DateRange) -> Int? {
        let dates = dateRange.dates
        let span = dates.end.timeIntervalSince(dates.start)

        switch dateRange.unit {
        case "hour":
            return max(1, Int(ceil(span / 3600)))
        case "day":
            return max(1, Int(ceil(span / 86400)))
        default:
            return nil
        }
    }

    // MARK: - Events

    func getEventsDetail(websiteId: String, dateRange: DateRange, page: Int = 1, pageSize: Int = 20) async throws -> EventsResponse {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/events",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize))
            ]
        )
        return try decoder.decode(EventsResponse.self, from: data)
    }

    func getEventsStats(websiteId: String, dateRange: DateRange) async throws -> EventStatsResponse {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/event-data/stats",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt))
            ]
        )
        return try decoder.decode(EventStatsResponse.self, from: data)
    }

    /// Ereignis-Kennzahlen mit Vorperiode; die Nutzdaten liegen unter `data`.
    func getEventMetricStats(websiteId: String, dateRange: DateRange) async throws -> UmamiEventStats {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/events/stats",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                timezoneQueryItem
            ] + filterQueryItems
        )
        return try decoder.decode(UmamiEventStatsResponse.self, from: data).data
    }

    /// Ereignisse im Zeitverlauf; ohne `timezone` antwortet der Server 400.
    func getEventSeries(websiteId: String, dateRange: DateRange, unit: String? = nil) async throws -> [UmamiEventSeriesPoint] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        var queryItems = [
            URLQueryItem(name: "startAt", value: String(startAt)),
            URLQueryItem(name: "endAt", value: String(endAt)),
            timezoneQueryItem
        ]
        // Ohne Angabe die zum Zeitraum passende Auflösung verwenden.
        queryItems.append(URLQueryItem(name: "unit", value: unit ?? dateRange.unit))

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/events/series",
            queryItems: queryItems + filterQueryItems
        )
        return try decoder.decode([UmamiEventSeriesPoint].self, from: data)
    }

    // MARK: - Werte je Feld

    /// Werteliste eines Feldes mit Häufigkeit — für Filter-Vorschläge.
    func getFieldValues(websiteId: String, dateRange: DateRange, field: UmamiValueField) async throws -> [UmamiFieldValue] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/values",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "type", value: field.rawValue),
                timezoneQueryItem
            ] + filterQueryItems
        )
        return try decoder.decode([UmamiFieldValue].self, from: data)
    }

    // MARK: - Verfügbarer Datenzeitraum

    /// Zeitraum mit Daten, ohne Zeitraum- oder Filterparameter.
    func getDataDateRange(websiteId: String) async throws -> UmamiDataDateRange {
        let data = try await request(endpoint: "api/websites/\(websiteId)/daterange")
        let response = try decoder.decode(DateRangeResponse.self, from: data)
        return UmamiDataDateRange(from: response)
    }

    // MARK: - Event Data

    func getEventDataFields(websiteId: String, dateRange: DateRange, eventName: String? = nil) async throws -> [EventDataField] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        var queryItems = [
            URLQueryItem(name: "startAt", value: String(startAt)),
            URLQueryItem(name: "endAt", value: String(endAt))
        ]
        // Auf ein Ereignis begrenzen, die Route erwartet den Parameter `event`.
        if let eventName {
            queryItems.append(URLQueryItem(name: "event", value: eventName))
        }

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/event-data/fields",
            queryItems: queryItems
        )
        // The fields endpoint returns { propertyName, dataType, total } — no `value` field.
        return try decoder.decode([EventDataField].self, from: data)
    }

    func getEventDataValues(websiteId: String, dateRange: DateRange, eventName: String, propertyName: String) async throws -> [EventDataValue] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/event-data/values",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                // Umami's route expects the query param `event`, not `eventName`.
                URLQueryItem(name: "event", value: eventName),
                URLQueryItem(name: "propertyName", value: propertyName)
            ]
        )
        return try decoder.decode([EventDataValue].self, from: data)
    }

    // MARK: - Sessions

    func getSessions(websiteId: String, dateRange: DateRange, page: Int = 1, pageSize: Int = 20) async throws -> SessionsResponse {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/sessions",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize))
            ]
        )
        return try decoder.decode(SessionsResponse.self, from: data)
    }

    func getSessionActivity(websiteId: String, sessionId: String, dateRange: DateRange) async throws -> [SessionActivity] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/sessions/\(sessionId)/activity",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt))
            ]
        )
        return try decoder.decode([SessionActivity].self, from: data)
    }

    func getSession(websiteId: String, sessionId: String) async throws -> Session {
        let data = try await request(endpoint: "api/websites/\(websiteId)/sessions/\(sessionId)")
        return try decoder.decode(Session.self, from: data)
    }

    // MARK: - Website Management

    func createWebsite(name: String, domain: String, teamId: String? = nil) async throws -> Website {
        var body: [String: Any] = [
            "name": name,
            "domain": domain
        ]
        if let teamId = teamId {
            body["teamId"] = teamId
        }
        let data = try await postRequest(endpoint: "api/websites", body: body)
        return try decoder.decode(Website.self, from: data)
    }

    func updateWebsite(websiteId: String, name: String? = nil, domain: String? = nil, shareId: String? = nil, clearShareId: Bool = false) async throws -> Website {
        var body: [String: Any] = [:]
        if let name = name { body["name"] = name }
        if let domain = domain { body["domain"] = domain }
        if clearShareId {
            body["shareId"] = NSNull() // Sends null to API to disable share link
        } else if let shareId = shareId {
            body["shareId"] = shareId
        }
        // Note: teamId assignment is not supported via API, use Umami web UI instead

        let data = try await postRequest(endpoint: "api/websites/\(websiteId)", body: body)
        return try decoder.decode(Website.self, from: data)
    }

    func deleteWebsite(websiteId: String) async throws {
        _ = try await deleteRequest(endpoint: "api/websites/\(websiteId)")
    }

    // MARK: - Teams

    func getTeams() async throws -> [Team] {
        let data = try await request(endpoint: "api/admin/teams")
        let response = try decoder.decode(TeamsResponse.self, from: data)
        return response.data
    }

    func createTeam(name: String) async throws -> Team {
        let body: [String: Any] = ["name": name]
        let data = try await postRequest(endpoint: "api/teams", body: body)

        // API returns array with [Team, TeamMembership] - parse manually since they have different structures
        if let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           let teamJson = jsonArray.first,
           let id = teamJson["id"] as? String,
           let teamName = teamJson["name"] as? String {
            let accessCode = teamJson["accessCode"] as? String
            var createdAt: Date?
            if let dateString = teamJson["createdAt"] as? String {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                createdAt = formatter.date(from: dateString)
            }
            return Team(
                id: id,
                name: teamName,
                accessCode: accessCode,
                createdAt: createdAt,
                members: nil
            )
        }

        if let teamResponse = try? decoder.decode(TeamCreateResponse.self, from: data) {
            return Team(
                id: teamResponse.id,
                name: teamResponse.name,
                accessCode: teamResponse.accessCode,
                createdAt: teamResponse.createdAt,
                members: nil
            )
        }

        if let jsonString = String(data: data, encoding: .utf8) {
            Logger.api.debug("Team create response: \(jsonString)")
        }

        throw APIError.invalidResponse
    }

    func deleteTeam(teamId: String) async throws {
        _ = try await deleteRequest(endpoint: "api/teams/\(teamId)")
    }

    func getTeamMembers(teamId: String) async throws -> [TeamMember] {
        let data = try await request(endpoint: "api/teams/\(teamId)/users")
        let response = try decoder.decode(TeamMembersResponse.self, from: data)
        return response.data
    }

    func addTeamMember(teamId: String, userId: String, role: String = "team-member") async throws -> TeamMember {
        let body: [String: Any] = ["userId": userId, "role": role]
        let data = try await postRequest(endpoint: "api/teams/\(teamId)/users", body: body)
        return try decoder.decode(TeamMember.self, from: data)
    }

    func removeTeamMember(teamId: String, userId: String) async throws {
        _ = try await deleteRequest(endpoint: "api/teams/\(teamId)/users/\(userId)")
    }

    // MARK: - Users (Admin)

    func getUsers() async throws -> [UmamiUser] {
        let data = try await request(endpoint: "api/admin/users")
        let response = try decoder.decode(UsersResponse.self, from: data)
        return response.data
    }

    func createUser(username: String, password: String, role: String = "user") async throws -> UmamiUser {
        let body: [String: Any] = [
            "username": username,
            "password": password,
            "role": role
        ]
        let data = try await postRequest(endpoint: "api/users", body: body)
        return try decoder.decode(UmamiUser.self, from: data)
    }

    func deleteUser(userId: String) async throws {
        _ = try await deleteRequest(endpoint: "api/users/\(userId)")
    }

    // MARK: - Journey Report

    /// Format date as ISO8601 for report parameters — Umami requires full timestamps, not yyyy-MM-dd
    private func isoDate(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    func getJourneyReport(websiteId: String, dateRange: DateRange, steps: Int = 5) async throws -> [JourneyPath] {
        // Ab 3.4 `GET …/journeys`; `steps` ist hier eine Zahl, keine JSON-Liste.
        if await hasFeatureRoutes(websiteId: websiteId) {
            let data = try await request(
                endpoint: "api/websites/\(websiteId)/journeys",
                queryItems: featureRouteDateItems(dateRange) + [
                    URLQueryItem(name: "steps", value: String(steps))
                ] + filterQueryItems
            )
            return try decoder.decode([JourneyPath].self, from: data)
        }

        let dates = dateRange.dates

        let body: [String: Any] = [
            "websiteId": websiteId,
            "type": "journey",
            "filters": [:],
            "parameters": [
                "startDate": isoDate(dates.start),
                "endDate": isoDate(dates.end),
                "steps": steps
            ]
        ]

        let data = try await postRequest(endpoint: "api/reports/journey", body: body)
        return try decoder.decode([JourneyPath].self, from: data)
    }

    // MARK: - Reports

    func getRetention(websiteId: String, dateRange: DateRange) async throws -> [RetentionRow] {
        // Ab 3.4 `GET …/retention`, Tagesgrenzen nach Gerätezeitzone statt UTC.
        if await hasFeatureRoutes(websiteId: websiteId) {
            let data = try await request(
                endpoint: "api/websites/\(websiteId)/retention",
                queryItems: featureRouteDateItems(dateRange) + [timezoneQueryItem] + filterQueryItems
            )
            return try decoder.decode([RetentionRow].self, from: data)
        }

        let dates = dateRange.dates

        let body: [String: Any] = [
            "websiteId": websiteId,
            "type": "retention",
            "filters": [:],
            "parameters": [
                "startDate": isoDate(dates.start),
                "endDate": isoDate(dates.end)
            ]
        ]

        let data = try await postRequest(endpoint: "api/reports/retention", body: body)
        return try decoder.decode([RetentionRow].self, from: data)
    }

    func getReports(websiteId: String, page: Int = 1, pageSize: Int = 20) async throws -> ReportListResponse {
        let data = try await request(
            endpoint: "api/reports",
            queryItems: [
                URLQueryItem(name: "websiteId", value: websiteId),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize))
            ]
        )
        return try decoder.decode(ReportListResponse.self, from: data)
    }

    /// `strict` nur bei Servern ab 3.5.1 setzen; ältere verwerfen den Parameter stumm.
    func getFunnelReport(websiteId: String, dateRange: DateRange, steps: [[String: String]], window: Int = 60, strict: Bool? = nil) async throws -> [FunnelStep] {
        // Ab 3.4 `GET …/funnels/stats`, die Schritte als JSON-Zeichenkette im Parameter.
        if await hasFeatureRoutes(websiteId: websiteId),
           let stepsData = try? JSONSerialization.data(withJSONObject: steps),
           let stepsJSON = String(data: stepsData, encoding: .utf8) {
            var items = featureRouteDateItems(dateRange) + [
                URLQueryItem(name: "steps", value: stepsJSON),
                URLQueryItem(name: "window", value: String(window))
            ]
            if let strict {
                items.append(URLQueryItem(name: "strict", value: strict ? "true" : "false"))
            }
            let data = try await request(
                endpoint: "api/websites/\(websiteId)/funnels/stats",
                queryItems: items + filterQueryItems
            )
            return try decoder.decode([FunnelStep].self, from: data)
        }

        let dates = dateRange.dates

        let body: [String: Any] = [
            "websiteId": websiteId,
            "type": "funnel",
            "filters": [:],
            "parameters": [
                "startDate": isoDate(dates.start),
                "endDate": isoDate(dates.end),
                "steps": steps,
                "window": window
            ]
        ]

        let data = try await postRequest(endpoint: "api/reports/funnel", body: body)
        if let jsonString = String(data: data, encoding: .utf8) {
            Logger.api.debug("getFunnelReport: \(jsonString.prefix(500))")
        }
        return try decoder.decode([FunnelStep].self, from: data)
    }

    func getUTMReport(websiteId: String, dateRange: DateRange) async throws -> [UTMReportItem] {
        // Umami stores UTM data in query metrics — parse utm_ params from query strings
        let queryMetrics = try await getMetrics(websiteId: websiteId, dateRange: dateRange, type: .query, limit: 100)

        // Nach dem UTM-Tupel zusammenfassen, sonst erscheinen Kampagnen mit anderen Parametern doppelt.
        var aggregated: [String: UTMReportItem] = [:]
        for metric in queryMetrics {
            let query = metric.name
            guard query.contains("utm_") else { continue }

            // Parse query string into UTM components
            let components = URLComponents(string: "?\(query)")
            let params = components?.queryItems ?? []

            let source = params.first(where: { $0.name == "utm_source" })?.value
            let medium = params.first(where: { $0.name == "utm_medium" })?.value
            let campaign = params.first(where: { $0.name == "utm_campaign" })?.value
            let content = params.first(where: { $0.name == "utm_content" })?.value
            let term = params.first(where: { $0.name == "utm_term" })?.value

            // Key on the full UTM tuple so only genuine duplicates are merged.
            let key = [source, medium, campaign, content, term]
                .map { $0 ?? "" }
                .joined(separator: "|")

            if let existing = aggregated[key] {
                aggregated[key] = UTMReportItem(
                    source: existing.source,
                    medium: existing.medium,
                    campaign: existing.campaign,
                    content: existing.content,
                    term: existing.term,
                    visitors: existing.visitors + metric.value
                )
            } else {
                aggregated[key] = UTMReportItem(
                    source: source,
                    medium: medium,
                    campaign: campaign,
                    content: content,
                    term: term,
                    visitors: metric.value
                )
            }
        }

        let items = Array(aggregated.values)
        Logger.api.debug("getUTMReport: parsed \(items.count) aggregated UTM entries from query metrics")
        return items
    }

    func getGoalReport(websiteId: String, dateRange: DateRange, goalType: String, goalValue: String) async throws -> GoalReportResult {
        // Ab 3.4 `GET …/goals/stats`, gegen 3.4.0 gleiche Werte wie der Report.
        if await hasFeatureRoutes(websiteId: websiteId) {
            let data = try await request(
                endpoint: "api/websites/\(websiteId)/goals/stats",
                queryItems: featureRouteDateItems(dateRange) + [
                    URLQueryItem(name: "type", value: goalType),
                    URLQueryItem(name: "value", value: goalValue)
                ] + filterQueryItems
            )
            return try decoder.decode(GoalReportResult.self, from: data)
        }

        let dates = dateRange.dates

        let body: [String: Any] = [
            "websiteId": websiteId,
            "type": "goal",
            "filters": [:],
            "parameters": [
                "startDate": isoDate(dates.start),
                "endDate": isoDate(dates.end),
                "type": goalType,
                "value": goalValue
            ]
        ]

        let data = try await postRequest(endpoint: "api/reports/goal", body: body)
        if let jsonString = String(data: data, encoding: .utf8) {
            Logger.api.debug("getGoalReport(\(goalType):\(goalValue)): \(jsonString.prefix(500))")
        }
        return try decoder.decode(GoalReportResult.self, from: data)
    }

    // MARK: - Gespeicherte Trichter und Ziele (Umami 3.5.1)

    /// Ob der Server die Trichter- und Zielauswertungen aus 3.5.1 kennt (nil = ungeprüft).
    private var _hasConversionRoutes: Bool?

    /// Fehlt die Route (älterer Server), antwortet Next.js mit 404 und HTML; ein fehlendes Objekt gibt 404 mit JSON.
    nonisolated static func conversionRouteMissing(statusCode: Int, data: Data) -> Bool {
        guard statusCode == 404 else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) == nil
    }

    /// Wie `request`, merkt sich aber eine fehlende Route und fragt danach nicht mehr nach.
    private func conversionRequest(endpoint: String, queryItems: [URLQueryItem]) async throws -> Data {
        if _hasConversionRoutes == false { throw APIError.serverError(404) }
        let (data, statusCode) = try await rawRequest(endpoint: endpoint, queryItems: queryItems)
        if Self.conversionRouteMissing(statusCode: statusCode, data: data) {
            _hasConversionRoutes = false
        }
        guard (200...299).contains(statusCode) else {
            throw Self.apiError(
                statusCode: statusCode,
                data: data,
                sentCohort: queryItems.contains { $0.name == "cohort" }
            )
        }
        _hasConversionRoutes = true
        return data
    }

    private func conversionQueryItems(_ dateRange: DateRange, unit: Bool = false) -> [URLQueryItem] {
        var items = featureRouteDateItems(dateRange) + [timezoneQueryItem]
        if unit {
            items.append(URLQueryItem(name: "unit", value: dateRange.unit))
        }
        return items + filterQueryItems
    }

    /// Konversion des gespeicherten Trichters im Zeitverlauf.
    func getSavedFunnelChart(websiteId: String, funnelId: String, dateRange: DateRange) async throws -> [UmamiConversionPoint] {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/funnels/\(funnelId)/chart",
            queryItems: conversionQueryItems(dateRange, unit: true)
        )
        return try decoder.decode([UmamiConversionPoint].self, from: data)
    }

    /// Median-Zeiten zwischen den Schritten des gespeicherten Trichters.
    func getSavedFunnelTimes(websiteId: String, funnelId: String, dateRange: DateRange) async throws -> UmamiFunnelTimes {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/funnels/\(funnelId)/times",
            queryItems: conversionQueryItems(dateRange)
        )
        return try decoder.decode(UmamiFunnelTimes.self, from: data)
    }

    /// Schritte des gespeicherten Trichters je Wert eines Sitzungsmerkmals.
    func getSavedFunnelBreakdown(websiteId: String, funnelId: String, dateRange: DateRange, field: UmamiBreakdownField) async throws -> [UmamiFunnelBreakdownRow] {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/funnels/\(funnelId)/breakdown",
            queryItems: conversionQueryItems(dateRange) + [URLQueryItem(name: "field", value: field.rawValue)]
        )
        return try decoder.decode([UmamiFunnelBreakdownRow].self, from: data)
    }

    /// Erreichte Ziele im Zeitverlauf.
    func getSavedGoalChart(websiteId: String, goalId: String, dateRange: DateRange) async throws -> [UmamiConversionPoint] {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/goals/\(goalId)/chart",
            queryItems: conversionQueryItems(dateRange, unit: true)
        )
        return try decoder.decode([UmamiConversionPoint].self, from: data)
    }

    /// Treffer insgesamt und Median-Zeit bis zum ersten Treffer.
    func getSavedGoalSummary(websiteId: String, goalId: String, dateRange: DateRange) async throws -> UmamiGoalSummary {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/goals/\(goalId)/summary",
            queryItems: conversionQueryItems(dateRange)
        )
        return try decoder.decode(UmamiGoalSummary.self, from: data)
    }

    /// Ziel je Wert eines Sitzungsmerkmals.
    func getSavedGoalBreakdown(websiteId: String, goalId: String, dateRange: DateRange, field: UmamiBreakdownField) async throws -> [UmamiGoalBreakdownRow] {
        let data = try await conversionRequest(
            endpoint: "api/websites/\(websiteId)/goals/\(goalId)/breakdown",
            queryItems: conversionQueryItems(dateRange) + [URLQueryItem(name: "field", value: field.rawValue)]
        )
        return try decoder.decode([UmamiGoalBreakdownRow].self, from: data)
    }

    func getAttributionReport(websiteId: String, dateRange: DateRange, model: String = "last-click", type: String = "path", step: String = "/") async throws -> [AttributionItem] {
        let data: Data

        // Ab 3.4 `GET …/attribution`, Antwortform unverändert.
        if await hasFeatureRoutes(websiteId: websiteId) {
            data = try await request(
                endpoint: "api/websites/\(websiteId)/attribution",
                queryItems: featureRouteDateItems(dateRange) + [
                    URLQueryItem(name: "model", value: model),
                    URLQueryItem(name: "type", value: type),
                    URLQueryItem(name: "step", value: step)
                ] + filterQueryItems
            )
        } else {
            let dates = dateRange.dates

            let body: [String: Any] = [
                "websiteId": websiteId,
                "type": "attribution",
                "filters": [:],
                "parameters": [
                    "startDate": isoDate(dates.start),
                    "endDate": isoDate(dates.end),
                    "model": model,
                    "type": type,
                    "step": step
                ]
            ]

            data = try await postRequest(endpoint: "api/reports/attribution", body: body)
        }

        let response = try decoder.decode(AttributionResponse.self, from: data)

        // Referrer, Paid Ads und alle UTM-Dimensionen, sonst bleibt der Report bei UTM-Kampagnen leer.
        var items: [AttributionItem] = []
        func append(_ entries: [AttributionEntry]?, category: String, kind: AttributionItem.Kind) {
            for entry in entries ?? [] {
                items.append(AttributionItem(category: category, kind: kind, name: entry.name, count: entry.value))
            }
        }
        append(response.referrer, category: String(localized: "attribution.category.referrer"), kind: .referrer)
        append(response.paidAds, category: String(localized: "attribution.category.paidAds"), kind: .paidAds)
        append(response.utm_source, category: String(localized: "attribution.category.utmSource"), kind: .utm)
        append(response.utm_medium, category: String(localized: "attribution.category.utmMedium"), kind: .utm)
        append(response.utm_campaign, category: String(localized: "attribution.category.utmCampaign"), kind: .utm)
        append(response.utm_content, category: String(localized: "attribution.category.utmContent"), kind: .utm)
        append(response.utm_term, category: String(localized: "attribution.category.utmTerm"), kind: .utm)

        return items
    }

    func getMetrics(websiteId: String, dateRange: DateRange, type: MetricType, limit: Int = 10) async throws -> [MetricItem] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/metrics",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "type", value: type.rawValue),
                URLQueryItem(name: "unit", value: dateRange.unit),
                URLQueryItem(name: "limit", value: String(limit)),
                timezoneQueryItem
            ] + filterQueryItems
        )
        if let jsonString = String(data: data, encoding: .utf8) {
            Logger.api.debug("getMetrics(\(type.rawValue)): \(jsonString.prefix(500))")
        }
        return try decoder.decode([MetricItem].self, from: data)
    }

    // MARK: - Vermerke (Annotations, ab Umami 3.4)

    /// Ob der Server Vermerke kennt, erkannt wie die 3.4-Routen.
    func supportsAnnotations(websiteId: String) async -> Bool {
        await hasFeatureRoutes(websiteId: websiteId)
    }

    /// Vermerke einer Website, neueste zuerst; liest Paged-Envelope und nacktes Array.
    func getAnnotations(
        websiteId: String,
        dateRange: DateRange? = nil,
        page: Int = 1,
        pageSize: Int = 100
    ) async throws -> [UmamiAnnotation] {
        var queryItems = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(pageSize))
        ]
        if let dateRange {
            queryItems += featureRouteDateItems(dateRange)
        }

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/annotations",
            queryItems: queryItems
        )

        if let response = try? decoder.decode(UmamiAnnotationsResponse.self, from: data) {
            return response.data
        }
        return try decoder.decode([UmamiAnnotation].self, from: data)
    }

    /// Legt einen Vermerk an; leer oder über 500 Zeichen gibt HTTP 400.
    @discardableResult
    func createAnnotation(
        websiteId: String,
        date: Date,
        note: String,
        allDay: Bool = true
    ) async throws -> UmamiAnnotation {
        let data = try await postRequest(
            endpoint: "api/websites/\(websiteId)/annotations",
            body: [
                "date": isoDate(date),
                "allDay": allDay,
                "note": note
            ]
        )
        return try decoder.decode(UmamiAnnotation.self, from: data)
    }

    /// Ändert einen Vermerk per POST auf die ID-Adresse, mit allen drei Feldern.
    @discardableResult
    func updateAnnotation(
        websiteId: String,
        annotationId: String,
        date: Date,
        note: String,
        allDay: Bool
    ) async throws -> UmamiAnnotation {
        let data = try await postRequest(
            endpoint: "api/websites/\(websiteId)/annotations/\(annotationId)",
            body: [
                "date": isoDate(date),
                "allDay": allDay,
                "note": note
            ]
        )
        return try decoder.decode(UmamiAnnotation.self, from: data)
    }

    func deleteAnnotation(websiteId: String, annotationId: String) async throws {
        _ = try await deleteRequest(endpoint: "api/websites/\(websiteId)/annotations/\(annotationId)")
    }

    // MARK: - Segments (v3)

    /// Segmente bzw. Cohorts einer Website. `type` ist serverseitig Pflicht.
    func getSegments(websiteId: String, type: UmamiSegmentType = .segment, search: String? = nil) async throws -> [UmamiSegment] {
        var queryItems = [URLQueryItem(name: "type", value: type.rawValue)]
        if let search, !search.isEmpty {
            queryItems.append(URLQueryItem(name: "search", value: search))
        }

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/segments",
            queryItems: queryItems
        )
        // Umamis pagedQuery liefert einen Envelope; ältere Builds ein nacktes Array.
        if let response = try? decoder.decode(UmamiSegmentsResponse.self, from: data) {
            return response.data
        }
        return try decoder.decode([UmamiSegment].self, from: data)
    }

    func getCohorts(websiteId: String, search: String? = nil) async throws -> [UmamiSegment] {
        try await getSegments(websiteId: websiteId, type: .cohort, search: search)
    }

    // MARK: - Performance / Web Vitals (v3)

    /// POST `api/reports/performance` mit ISO-Zeitstempeln; `metric` steuert nur die Zeitreihe.
    func getPerformanceReport(
        websiteId: String,
        dateRange: DateRange,
        metric: UmamiWebVitalMetric = .lcp
    ) async throws -> UmamiPerformanceReport {
        // Ab 3.4 auf drei Routen verteilt, die Aufschlüsselungen laufen parallel.
        if await hasFeatureRoutes(websiteId: websiteId) {
            return try await featureRoutePerformanceReport(
                websiteId: websiteId,
                dateRange: dateRange,
                metric: metric
            )
        }

        let dates = dateRange.dates

        let body: [String: Any] = [
            "websiteId": websiteId,
            "type": "performance",
            "filters": umamiFilterBody(dateRange: dateRange),
            "parameters": [
                "startDate": isoDate(dates.start),
                "endDate": isoDate(dates.end),
                "unit": dateRange.unit,
                "timezone": TimeZone.current.identifier,
                "metric": metric.rawValue
            ]
        ]

        let data = try await postRequest(endpoint: "api/reports/performance", body: body)
        return try decoder.decode(UmamiPerformanceReport.self, from: data)
    }

    /// Setzt den Ladezeiten-Report aus den Einzelrouten von Umami 3.4 zusammen.
    private func featureRoutePerformanceReport(
        websiteId: String,
        dateRange: DateRange,
        metric: UmamiWebVitalMetric
    ) async throws -> UmamiPerformanceReport {
        let dateItems = featureRouteDateItems(dateRange)
        let filters = filterQueryItems

        let statsData = try await request(
            endpoint: "api/websites/\(websiteId)/performance/stats",
            queryItems: dateItems + filters
        )
        let summary = try decoder.decode(UmamiPerformanceSummary.self, from: statsData)

        let chartData = try await request(
            endpoint: "api/websites/\(websiteId)/performance/chart",
            queryItems: dateItems + [
                URLQueryItem(name: "metric", value: metric.rawValue),
                URLQueryItem(name: "unit", value: dateRange.unit),
                timezoneQueryItem
            ] + filters
        )
        struct ChartResponse: Decodable { let chart: [UmamiPerformanceChartPoint]? }
        let chart = (try? decoder.decode(ChartResponse.self, from: chartData).chart) ?? []

        // Die vier Aufschlüsselungen unterscheiden sich nur im `type`.
        func breakdown(_ type: String) async -> [UmamiPerformanceMetric] {
            do {
                let data = try await request(
                    endpoint: "api/websites/\(websiteId)/performance/metrics",
                    queryItems: dateItems + [
                        URLQueryItem(name: "metric", value: metric.rawValue),
                        URLQueryItem(name: "type", value: type)
                    ] + filters
                )
                return try decoder.decode([UmamiPerformanceMetric].self, from: data)
            } catch {
                // Eine fehlende Aufschlüsselung kippt den Report nicht.
                Logger.api.debug("performance/metrics type=\(type) fehlgeschlagen: \(error.localizedDescription)")
                return []
            }
        }

        async let pages = breakdown("path")
        async let pageTitles = breakdown("title")
        async let devices = breakdown("device")
        async let browsers = breakdown("browser")

        return UmamiPerformanceReport(
            chart: chart,
            summary: summary,
            pages: await pages,
            pageTitles: await pageTitles,
            devices: await devices,
            browsers: await browsers
        )
    }

    // MARK: - Revenue (v3)

    /// `revenue/stats` mit Vergleich; `currency` ist Pflicht.
    func getRevenueStats(
        websiteId: String,
        dateRange: DateRange,
        currency: String,
        compare: UmamiCompareMode? = nil
    ) async throws -> UmamiRevenueStats {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        var queryItems = [
            URLQueryItem(name: "startAt", value: String(startAt)),
            URLQueryItem(name: "endAt", value: String(endAt)),
            URLQueryItem(name: "currency", value: currency.uppercased()),
            timezoneQueryItem
        ]
        if let compare {
            queryItems.append(URLQueryItem(name: "compare", value: compare.rawValue))
        }

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/revenue/stats",
            queryItems: queryItems + filterQueryItems
        )
        return try decoder.decode(UmamiRevenueStats.self, from: data)
    }

    /// GET `api/websites/{id}/revenue/chart` → `{ "chart": [...] }`.
    func getRevenueChart(
        websiteId: String,
        dateRange: DateRange,
        currency: String
    ) async throws -> [UmamiRevenueChartPoint] {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/revenue/chart",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                URLQueryItem(name: "currency", value: currency.uppercased()),
                URLQueryItem(name: "unit", value: dateRange.unit),
                timezoneQueryItem
            ] + filterQueryItems
        )
        return try decoder.decode(UmamiRevenueChartResponse.self, from: data).chart
    }

    // MARK: - Session Stats (v3)

    /// GET `api/websites/{id}/sessions/stats`.
    func getSessionStats(websiteId: String, dateRange: DateRange) async throws -> UmamiSessionStats {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/sessions/stats",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                // Ohne Zeitzone rechnet Umami in UTC und die Zahlen passen nicht zur Heatmap.
                timezoneQueryItem
            ] + filterQueryItems
        )
        return try decoder.decode(UmamiSessionStats.self, from: data)
    }

    /// GET `api/websites/{id}/sessions/weekly` — 7×24-Matrix (Tag × Stunde).
    func getWeeklyTraffic(websiteId: String, dateRange: DateRange) async throws -> UmamiWeeklyTraffic {
        let dates = dateRange.dates
        let startAt = Int(dates.start.timeIntervalSince1970 * 1000)
        let endAt = Int(dates.end.timeIntervalSince1970 * 1000)

        let data = try await request(
            endpoint: "api/websites/\(websiteId)/sessions/weekly",
            queryItems: [
                URLQueryItem(name: "startAt", value: String(startAt)),
                URLQueryItem(name: "endAt", value: String(endAt)),
                timezoneQueryItem
            ] + filterQueryItems
        )
        return UmamiWeeklyTraffic(days: try decoder.decode([[Int]].self, from: data))
    }

    // MARK: - Private

    /// Filter-Objekt für POST-Reports mit `startAt`/`endAt`, sonst greifen Segment- und Cohort-Filter nicht.
    private func umamiFilterBody(dateRange: DateRange? = nil) -> [String: Any] {
        var body: [String: Any] = [:]
        for item in filterQueryItems {
            body[item.name] = item.value
        }
        if let dateRange {
            let dates = dateRange.dates
            body["startAt"] = Int(dates.start.timeIntervalSince1970 * 1000)
            body["endAt"] = Int(dates.end.timeIntervalSince1970 * 1000)
            body["timezone"] = TimeZone.current.identifier
        }
        return body
    }

    /// Passt einen self-hosted-Pfad an die Basis an, sonst entstünde `/v1/api/websites`.
    private func normalized(_ endpoint: String) -> String {
        guard _isCloud, endpoint.hasPrefix("api/") else { return endpoint }
        return String(endpoint.dropFirst("api/".count))
    }

    private func request(endpoint: String, queryItems: [URLQueryItem] = []) async throws -> Data {
        let (data, statusCode) = try await rawRequest(endpoint: endpoint, queryItems: queryItems)
        guard (200...299).contains(statusCode) else {
            throw Self.apiError(
                statusCode: statusCode,
                data: data,
                sentCohort: queryItems.contains { $0.name == "cohort" }
            )
        }
        return data
    }

    /// GET ohne Auswertung des Status, für Aufrufer, die den Fehlerkörper brauchen.
    private func rawRequest(endpoint: String, queryItems: [URLQueryItem]) async throws -> (Data, Int) {
        guard let baseURL = _baseURL, let token = _token else {
            throw APIError.notConfigured
        }

        guard var components = URLComponents(url: baseURL.appendingPathComponent(normalized(endpoint)), resolvingAgainstBaseURL: true) else {
            throw APIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        return (data, httpResponse.statusCode)
    }

    private func postRequest(endpoint: String, body: [String: Any]) async throws -> Data {
        guard let baseURL = _baseURL, let token = _token else {
            throw APIError.notConfigured
        }

        let url = baseURL.appendingPathComponent(normalized(endpoint))

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let filters = body["filters"] as? [String: Any]
            throw Self.apiError(
                statusCode: httpResponse.statusCode,
                data: data,
                sentCohort: body["cohort"] != nil || filters?["cohort"] != nil
            )
        }

        return data
    }

    private func deleteRequest(endpoint: String) async throws -> Data {
        guard let baseURL = _baseURL, let token = _token else {
            throw APIError.notConfigured
        }

        let url = baseURL.appendingPathComponent(endpoint)

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw Self.apiError(statusCode: httpResponse.statusCode, data: data)
        }

        return data
    }
}

/// Antwort von `api/auth/login` und `api/2fa/verify`; `passwordChangeRequired` senden erst Server ab 3.5.
struct UmamiAuthResponse: Decodable, Sendable {
    let token: String?
    let requiresTwoFactor: Bool?
    let partialToken: String?
    let user: User?

    struct User: Decodable, Sendable {
        let id: String?
        let username: String?
        let passwordChangeRequired: Bool?
    }

    var passwordChangeRequired: Bool {
        user?.passwordChangeRequired == true
    }
}

/// Vollständige Anmeldung nach Login oder Code-Bestätigung.
struct UmamiLoginSession: Sendable, Equatable {
    let token: String
    let passwordChangeRequired: Bool
}

/// Verknüpfung mehrerer Filter (`match`-Parameter in Umami v3).
enum UmamiFilterMatch: String, Sendable, CaseIterable {
    case all
    case any
}

/// Vergleichszeitraum (`compare`-Parameter in Umami v3).
enum UmamiCompareMode: String, Sendable, CaseIterable {
    /// Unmittelbar vorangehender Zeitraum gleicher Länge.
    case previous = "prev"
    /// Gleicher Zeitraum im Vorjahr.
    case yearOverYear = "yoy"
}

enum APIError: LocalizedError, Sendable {
    case notConfigured
    case invalidURL
    case invalidResponse
    case authenticationFailed
    case unauthorized
    case serverError(Int)
    case twoFactorInvalidCode
    case twoFactorLocked(until: Double?)
    case twoFactorRequired
    case umamiCloudRequiresAPIKey
    case invalidAPIKey
    case twoFactorSetupRequired
    case cohortNeedsUpdate

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return String(localized: "error.api.notConfigured")
        case .invalidURL:
            return String(localized: "error.api.invalidURL")
        case .invalidResponse:
            return String(localized: "error.api.invalidResponse")
        case .authenticationFailed:
            return String(localized: "error.api.authenticationFailed")
        case .unauthorized:
            return String(localized: "error.api.unauthorized")
        case .serverError(let code):
            return String(localized: "error.api.server \(code)")
        case .twoFactorInvalidCode:
            return String(localized: "error.api.twoFactorInvalidCode")
        case .twoFactorLocked:
            return String(localized: "error.api.twoFactorLocked")
        case .twoFactorRequired:
            return String(localized: "error.api.twoFactorRequired")
        case .umamiCloudRequiresAPIKey:
            return String(localized: "error.api.umamiCloudRequiresAPIKey")
        case .invalidAPIKey:
            return String(localized: "error.api.invalidAPIKey")
        case .twoFactorSetupRequired:
            return String(localized: "error.twoFactorSetupRequired")
        case .cohortNeedsUpdate:
            return String(localized: "error.cohortNeedsUpdate")
        }
    }
}
