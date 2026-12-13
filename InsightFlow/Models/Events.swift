import Foundation

// MARK: - Event Data Models

struct EventDataResponse: Codable, Sendable {
    let data: [EventDataItem]
    let count: Int
    let page: Int
    let pageSize: Int
}

struct EventDataItem: Codable, Identifiable, Sendable {
    let id: String
    let websiteId: String
    let eventName: String
    let propertyName: String?
    let dataType: Int?
    let value: String?
    let createdAt: String
}

struct EventDataEvent: Codable, Identifiable, Sendable {
    let eventName: String
    let propertyName: String?
    let total: Int

    var id: String { "\(eventName)-\(propertyName ?? "")" }
}

struct EventDataField: Codable, Identifiable, Sendable {
    let propertyName: String
    let dataType: Int
    let total: Int

    var id: String { propertyName }
}

struct EventDataProperty: Codable, Identifiable, Sendable {
    let eventName: String
    let propertyName: String
    let total: Int

    var id: String { "\(eventName)-\(propertyName)" }
}

struct EventDataValue: Codable, Identifiable, Sendable {
    let value: String
    let total: Int
    /// Summe aller Werte vor der Begrenzung auf 100 (ab Umami 3.5.1), sonst `nil`.
    let grandTotal: Int?

    var id: String { value }

    enum CodingKeys: String, CodingKey {
        case value, total, grandTotal
    }

    init(value: String, total: Int, grandTotal: Int? = nil) {
        self.value = value
        self.total = total
        self.grandTotal = grandTotal
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = try container.decode(String.self, forKey: .value)
        total = try container.decode(Int.self, forKey: .total)
        grandTotal = container.flexibleInt(forKey: .grandTotal)
    }
}

/// Werte einer Eigenschaft mit Gesamtsumme und dem Rest jenseits der gelieferten Werte.
struct EventDataValueSummary: Sendable {
    let values: [EventDataValue]
    /// `grandTotal` des Servers, ohne ihn die Summe der gelieferten Werte.
    let total: Int
    /// Anteil, der in keinem gelieferten Wert steckt; 0, wenn alle Werte da sind.
    let others: Int

    init(values: [EventDataValue]) {
        self.values = values.sorted { $0.total > $1.total }
        let shown = values.reduce(0) { $0 + $1.total }
        let reported = values.compactMap(\.grandTotal).max() ?? 0
        total = max(shown, reported)
        others = total - shown
    }
}

struct EventDataStats: Codable, Sendable {
    let events: Int
    let properties: Int
    let records: Int
}
