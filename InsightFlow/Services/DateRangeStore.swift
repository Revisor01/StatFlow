import SwiftUI

/// Gemeinsamer Zeitraum aller Ansichten: wer ihn irgendwo wechselt, sieht ihn überall.
@MainActor
final class DateRangeStore: ObservableObject {
    static let shared = DateRangeStore()

    @Published var range: DateRange

    init(range: DateRange = .today) {
        self.range = range
    }
}
