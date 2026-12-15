import Foundation

/// Дневные дремоты и ночной сон меняют одну и ту же фазу потребностей.
public struct SleepCycle: Codable, Sendable {
    // До M3 в сохранениях версии 1 расписания не было.
    private(set) var schedule: DaySchedule?
    private(set) var zone: TimeZone?
    public private(set) var isSleeping: Bool
    public private(set) var mood: Mood
    private var phaseStart: Needs
    private var elapsed: TimeInterval = 0
    // Время последней еды от начала фазы. До первого кормления ключа в JSON нет.
    private var fedAt: TimeInterval?
    // После поглаживания только шкала настроения получает новую точку отсчёта.
    private var moodChange: Needs.MoodChange?

    public init(needs: Needs = Needs()) {
        phaseStart = needs
        mood = Mood(needs: needs)
        isSleeping = false
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isSleeping = try values.decode(Bool.self, forKey: .isSleeping)
        mood = try values.decode(Mood.self, forKey: .mood)
        phaseStart = try values.decode(Needs.self, forKey: .phaseStart)
        elapsed = try values.decode(TimeInterval.self, forKey: .elapsed)
        fedAt = try values.decodeIfPresent(TimeInterval.self, forKey: .fedAt)
        moodChange = try values.decodeIfPresent(Needs.MoodChange.self, forKey: .moodChange)
        // План можно выбрать заново. В первых сборках с расписанием пояс ещё не сохраняли.
        let savedZone = try? values.decode(TimeZone.self, forKey: .zone)
        if let plan = try? values.decode(DaySchedule.self, forKey: .schedule), plan.isValid,
            savedZone != nil || !values.contains(.zone)
        {
            schedule = plan
            zone = savedZone
        }
        // Только в старом цикле 20/40 длительность фазы ограничивалась этими значениями.
        let legacy = !values.contains(.schedule) && !values.contains(.zone)
        let legacyLimit = isSleeping ? 2400.0 : 1200.0
        guard elapsed.isFinite, elapsed >= 0, !legacy || elapsed < legacyLimit else {
            throw DecodingError.dataCorruptedError(
                forKey: .elapsed, in: values, debugDescription: "Время вне текущей фазы сна")
        }
        if let fedAt, !(0...elapsed).contains(fedAt) {
            throw DecodingError.dataCorruptedError(
                forKey: .fedAt, in: values, debugDescription: "Время еды вне прошедшей части фазы")
        }
        if let moodChange,
            !(0...elapsed).contains(moodChange.at) || !(0...1).contains(moodChange.level)
        {
            throw DecodingError.dataCorruptedError(
                forKey: .moodChange, in: values,
                debugDescription: "Недопустимое время или значение настроения")
        }
    }

    mutating func align(at time: LocalTime, using rng: inout some RandomNumberGenerator) -> Date {
        zone = time.zone
        let phase = DaySchedule.phase(at: time, schedule: &schedule, using: &rng)
        if isSleeping != phase.sleeping {
            phaseStart = needs
            elapsed = 0
            fedAt = nil
            moodChange = nil
            isSleeping = phase.sleeping
        }
        return phase.until
    }

    /// Считаем от начала фазы, чтобы частота тиков не влияла на достижение порогов.
    public var needs: Needs {
        var current = phaseStart
        current.advance(
            by: elapsed, sleeping: isSleeping, fedAt: fedAt, moodChange: moodChange)
        return current
    }

    mutating func finishMeal() {
        fedAt = elapsed
        mood.update(for: needs)
    }

    mutating func pet(tooMuch: Bool = false) {
        let level = tooMuch ? max(0, needs.mood - 0.05) : min(1, needs.mood + 0.1)
        moodChange = .init(at: elapsed, level: level)
        mood.update(for: needs)
    }

    /// Один интервал без смены фазы. Границы по местному времени передаёт симуляция.
    mutating func advance(by seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        let end = elapsed + seconds
        // Во сне энергия растёт, а сытость и настроение падают. Все три шкалы могут
        // достичь порога безмятежности вместе лишь на короткое время внутри шага.
        if isSleeping {
            let crossing = phaseStart.sleepTimeToReachEnergy(Mood.sereneThreshold)
            if elapsed < crossing && crossing < end {
                elapsed = crossing
                mood.update(for: needs)
            }
        }
        elapsed = end
        mood.update(for: needs)
    }
}
