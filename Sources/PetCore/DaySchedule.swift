import Foundation

/// Местные часы для одного события. Длительность между событиями по-прежнему монотонная.
public struct LocalTime: Sendable {
    public let date: Date
    public let zone: TimeZone

    public init(date: Date, zone: TimeZone) {
        self.date = date
        self.zone = zone
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    public var hour: Int { calendar.component(.hour, from: date) }
}

/// Минуты от местной полуночи. Отбой в 00:30 записан как 1470 минут предыдущего дня.
struct DaySchedule: Codable, Equatable, Sendable {
    let day: Int
    let wake, lunch, lunchEnd, nap, eveningNap, bedtime, nextWake: Int

    private static let morning = 540...625  // 09:00–10:25
    private static let lunchStart = 770...790  // 12:50–13:10
    private static let lunchFinish = 830...850  // 13:50–14:10
    private static let afternoon = 870...900  // 14:30–15:00
    private static let evening = 1110...1140  // 18:30–19:00
    private static let night = 1380...1500  // 23:00–01:00
    private static let napMinutes = 30

    var isValid: Bool {
        Self.morning.contains(wake) && Self.morning.contains(nextWake)
            && Self.lunchStart.contains(lunch) && Self.lunchFinish.contains(lunchEnd)
            && Self.afternoon.contains(nap) && Self.evening.contains(eveningNap)
            && Self.night.contains(bedtime)
    }

    /// В первых сборках с распорядком окна были другими. Сохраняем выбранные минуты,
    /// а вышедшие за новые границы сдвигаем до ближайшей допустимой минуты.
    var migrated: DaySchedule? {
        guard (540...660).contains(wake), (540...660).contains(nextWake),
            (765...790).contains(lunch), (840...855).contains(lunchEnd),
            (855...900).contains(nap), (1080...1140).contains(eveningNap),
            Self.night.contains(bedtime)
        else { return nil }
        return DaySchedule(
            day: day, wake: min(wake, Self.morning.upperBound),
            lunch: max(lunch, Self.lunchStart.lowerBound),
            lunchEnd: min(lunchEnd, Self.lunchFinish.upperBound),
            nap: max(nap, Self.afternoon.lowerBound),
            eveningNap: max(eveningNap, Self.evening.lowerBound),
            bedtime: bedtime, nextWake: min(nextWake, Self.morning.upperBound))
    }

    /// Между последним возможным отбоем и самым ранним подъёмом кот точно спит.
    /// Обновляем план в этом промежутке, сохраняя уже выбранный утренний подъём.
    static func phase(
        at time: LocalTime, schedule: inout DaySchedule?,
        using rng: inout some RandomNumberGenerator
    ) -> (sleeping: Bool, until: Date) {
        let calendar = time.calendar
        // Номер дня нужен именно для местной даты. Полночь в UTC+2 ещё приходится
        // на предыдущую дату по UTC. Смещение берём для самого события, включая DST.
        let local =
            time.date.timeIntervalSinceReferenceDate
            + Double(time.zone.secondsFromGMT(for: time.date))
        let day = Int(floor((local - 6 * 3600) / 86400))
        let afterMidnight = time.hour < 6
        let plan: DaySchedule
        if let saved = schedule, saved.day == day {
            plan = saved
        } else {
            let wake = schedule.flatMap { $0.day == day - 1 ? $0.nextWake : nil }
            let nextWake = schedule.flatMap { $0.day == day + 1 ? $0.wake : nil }
            plan = DaySchedule(
                day: day,
                wake: wake ?? Int.random(in: morning, using: &rng),
                lunch: Int.random(in: lunchStart, using: &rng),
                lunchEnd: Int.random(in: lunchFinish, using: &rng),
                nap: Int.random(in: afternoon, using: &rng),
                eveningNap: Int.random(in: evening, using: &rng),
                bedtime: Int.random(in: night, using: &rng),
                nextWake: nextWake ?? Int.random(in: morning, using: &rng))
            schedule = plan
        }

        // При смене смещения между отбоем и подъёмом к полуночи нельзя просто прибавить секунды.
        func date(_ minutes: Int) -> Date {
            let offset = minutes / 1440 - (afterMidnight ? 1 : 0)
            let base = calendar.date(byAdding: .day, value: offset, to: time.date)!
            let moment = calendar.date(
                bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: base)!
            // Если после 22:59 сразу полночь, календарь ищет 23:xx уже в следующих сутках.
            return min(moment, calendar.dateInterval(of: .day, for: base)!.end)
        }
        // Сравниваем с тем же моментом, на который ставим таймер. При осеннем
        // повторе часа отбой в первые 23:15 уже прошёл, даже если на часах снова 23:00.
        let phases = [
            (plan.wake, true), (plan.nap, false), (plan.nap + napMinutes, true),
            (plan.eveningNap, false), (plan.eveningNap + napMinutes, true), (plan.bedtime, false),
        ]
        for (end, sleeping) in phases {
            let deadline = date(end)
            if time.date < deadline { return (sleeping, deadline) }
        }
        return (true, date(1440 + plan.nextWake))
    }
}
