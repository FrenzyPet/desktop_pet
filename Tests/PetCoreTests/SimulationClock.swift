import Foundation

@testable import PetCore

func utc(_ hour: Int, _ minute: Int = 0) -> LocalTime {
    LocalTime(
        date: Date(timeIntervalSinceReferenceDate: Double(hour * 3600 + minute * 60)), zone: .gmt)
}

extension LocalTime {
    func adding(_ seconds: TimeInterval) -> Self {
        Self(date: date.addingTimeInterval(seconds), zone: zone)
    }
}

extension PetSimulation {
    /// В сценариях без явной даты начинаем за 20 минут до первой дремоты.
    /// Выбор распорядка не расходует генератор проверяемого поведения.
    init(facesLeft: Bool = false, sleep: SleepCycle = SleepCycle(), offlineFor seconds: Double = 0)
    {
        var rng = TestRandom()
        var cycle = sleep
        let nap = cycle.align(at: utc(12), using: &rng)
        let saved = PetState(sleep: cycle, savedAt: nap.addingTimeInterval(-1200))
        self.init(
            facesLeft: facesLeft, saved: saved,
            at: LocalTime(date: saved.savedAt.addingTimeInterval(seconds), zone: .gmt), using: &rng)
    }

    mutating func handle(
        _ event: WorldEvent, elapsed: Double, systemSleep: Double = 0,
        using rng: inout some RandomNumberGenerator
    ) -> [PetCommand] {
        let time = localTime.adding(elapsed.isFinite && elapsed > 0 ? elapsed : 0)
        return handle(event, elapsed: elapsed, systemSleep: systemSleep, at: time, using: &rng)
    }
}
