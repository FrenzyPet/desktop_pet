import Foundation

/// На сколько хозяин попросил Сенеку не беспокоить.
public enum QuietPeriod: CaseIterable, Sendable {
    case hour, tomorrow, indefinite

    /// «Завтра» наступает в 06:00, как и в распорядке. Ночью это ближайшее утро.
    public func end(after time: LocalTime) -> Date {
        switch self {
        case .hour: time.date.addingTimeInterval(3600)
        case .tomorrow:
            time.calendar.nextDate(
                after: time.date, matching: DateComponents(hour: 6, minute: 0),
                matchingPolicy: .nextTime)!
        case .indefinite: .distantFuture
        }
    }
}
