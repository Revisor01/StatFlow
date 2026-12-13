import Foundation

// MARK: - Trichter- und Zielauswertung (ab Umami 3.5.1)

/// Sitzungsmerkmal, nach dem Umami Trichter und Ziele aufschlüsselt (`BREAKDOWN_FIELDS` in 3.5.1).
enum UmamiBreakdownField: String, CaseIterable, Identifiable, Sendable {
    case device
    case browser
    case os
    case country

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .device: return String(localized: "conversion.breakdown.device")
        case .browser: return String(localized: "conversion.breakdown.browser")
        case .os: return String(localized: "conversion.breakdown.os")
        case .country: return String(localized: "conversion.breakdown.country")
        }
    }
}

/// Ein Zeitabschnitt aus `…/chart`: Sitzungen, die eingestiegen sind, und davon konvertierte.
struct UmamiConversionPoint: Decodable, Sendable, Equatable {
    let t: String
    let entered: Int
    let converted: Int

    enum CodingKeys: String, CodingKey {
        case t, entered, converted
    }

    init(t: String, entered: Int, converted: Int) {
        self.t = t
        self.entered = entered
        self.converted = converted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        t = try container.decode(String.self, forKey: .t)
        entered = container.flexibleInt(forKey: .entered) ?? 0
        converted = container.flexibleInt(forKey: .converted) ?? 0
    }

    /// Anteil der Konvertierten (0…1); ohne Einstieg 0.
    var rate: Double {
        guard entered > 0 else { return 0 }
        return Double(converted) / Double(entered)
    }

    /// Umami schreibt die Ortszeit der gesendeten Zeitzone mit `Z`, daher als Ortszeit lesen.
    var date: Date? {
        UmamiConversionPoint.parseLocal(t)
    }

    static func parseLocal(_ value: String) -> Date? {
        let trimmed = value.hasSuffix("Z") ? String(value.dropLast()) : value
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd HH", "yyyy-MM-dd", "yyyy-MM"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }
}

/// Antwort von `funnels/{id}/times`: Median in ganzen Sekunden, `nil` ohne Sitzung.
struct UmamiFunnelTimes: Decodable, Sendable, Equatable {
    /// Vom ersten bis zum letzten Schritt.
    let total: Double?
    /// Je Schritt die Zeit seit dem vorigen; Index 0 ist immer `nil`.
    let steps: [Double?]

    init(total: Double?, steps: [Double?]) {
        self.total = total
        self.steps = steps
    }
}

/// Zeile aus `funnels/{id}/breakdown`: Besucher*innen je Schritt für einen Merkmalswert.
struct UmamiFunnelBreakdownRow: Decodable, Sendable, Identifiable, Equatable {
    let name: String
    let visitors: [Int]

    var id: String { name }

    /// Anteil, der den letzten Schritt erreicht (0…1).
    var conversionRate: Double {
        guard let first = visitors.first, first > 0, let last = visitors.last else { return 0 }
        return Double(last) / Double(first)
    }
}

/// Antwort von `goals/{id}/summary`: alle Treffer und Median-Sekunden bis zum ersten Treffer.
struct UmamiGoalSummary: Decodable, Sendable, Equatable {
    let completions: Int
    let median: Double?

    enum CodingKeys: String, CodingKey {
        case completions, median
    }

    init(completions: Int, median: Double?) {
        self.completions = completions
        self.median = median
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        completions = container.flexibleInt(forKey: .completions) ?? 0
        median = try? container.decodeIfPresent(Double.self, forKey: .median)
    }
}

/// Zeile aus `goals/{id}/breakdown`: Besucher*innen und davon erreichte Ziele je Merkmalswert.
struct UmamiGoalBreakdownRow: Decodable, Sendable, Identifiable, Equatable {
    let name: String
    let visitors: Int
    let converted: Int

    var id: String { name }

    var conversionRate: Double {
        guard visitors > 0 else { return 0 }
        return Double(converted) / Double(visitors)
    }
}

/// Zusammenfassung eines Trichters aus den Schritten, unabhängig von der Serverversion.
struct FunnelConversionSummary: Sendable, Equatable {
    let entered: Int
    let converted: Int

    init(steps: [FunnelStep]) {
        entered = steps.first?.visitors ?? 0
        converted = steps.count > 1 ? (steps.last?.visitors ?? 0) : entered
    }

    var rate: Double {
        guard entered > 0 else { return 0 }
        return Double(converted) / Double(entered)
    }
}

/// Dauer in Sekunden kurz lesbar, z. B. „45 s“, „3 min 5 s“, „2 h 10 min“.
enum ConversionDurationFormatter {
    static func string(seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        if total < 3600 {
            let rest = total % 60
            return rest == 0 ? "\(total / 60) min" : "\(total / 60) min \(rest) s"
        }
        let minutes = (total % 3600) / 60
        return minutes == 0 ? "\(total / 3600) h" : "\(total / 3600) h \(minutes) min"
    }
}

extension KeyedDecodingContainer {
    /// Zahl als Int oder String; Umami liefert manche Zähler aus der Datenbank als Zeichenkette.
    func flexibleInt(forKey key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return Int(value) ?? Double(value).map { Int($0) }
        }
        return nil
    }
}
