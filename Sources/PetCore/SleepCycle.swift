import Foundation

/// Порцию выбираем при подаче, даже если к концу еды перерыв уже закончился.
enum Portion {
    case snack
    case lunch(day: Int)
}

/// Дневные дремоты и ночной сон меняют одну и ту же фазу потребностей.
public struct SleepCycle: Codable, Sendable {
    // До M3 в сохранениях версии 1 расписания не было.
    private(set) var schedule: DaySchedule?
    private var nearby: [DaySchedule] = []
    public private(set) var dayShift: DayShift = .regular
    /// Сдвиг плана, по которому Сенека живёт сейчас. Выбор хозяина начинает действовать позже.
    var currentShift: DayShift { schedule?.activeShift ?? .regular }
    private(set) var zone: TimeZone?
    public private(set) var isSleeping: Bool
    private var baseMood: Mood
    private static let recoveryTime = 60.0
    private var upsetRemaining: TimeInterval?
    public var isRecovering: Bool { upsetRemaining != nil }
    private var phaseStart: Needs
    private var elapsed: TimeInterval = 0
    private(set) var lunch: Range<Date>?
    private(set) var lastLunchDay: Int?
    private(set) var lunchHintRemaining: TimeInterval?
    private var satietyChange: Needs.Change
    // После поглаживания только шкала настроения получает новую точку отсчёта.
    private var moodChange: Needs.Change?

    public init(needs: Needs = Needs()) {
        phaseStart = needs
        satietyChange = .init(at: 0, level: needs.satiety)
        baseMood = Mood(needs: needs)
        isSleeping = false
    }

    private enum CodingKeys: String, CodingKey {
        case schedule, nearby, dayShift, zone, isSleeping, phaseStart, elapsed, satietyChange,
            moodChange,
            upsetRemaining, lastLunchDay, lunchHintRemaining
        case baseMood = "mood"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isSleeping = try values.decode(Bool.self, forKey: .isSleeping)
        baseMood = try values.decode(Mood.self, forKey: .baseMood)
        if let seconds = try? values.decode(TimeInterval.self, forKey: .upsetRemaining),
            seconds > 0, seconds <= Self.recoveryTime
        {
            upsetRemaining = seconds
        }
        phaseStart = try values.decode(Needs.self, forKey: .phaseStart)
        elapsed = try values.decode(TimeInterval.self, forKey: .elapsed)
        lastLunchDay = try? values.decode(Int.self, forKey: .lastLunchDay)
        if let seconds = try? values.decode(TimeInterval.self, forKey: .lunchHintRemaining),
            seconds > 0, seconds <= Temperament().lunchHintInterval.upperBound
        {
            lunchHintRemaining = seconds
        }
        moodChange = try values.decodeIfPresent(Needs.Change.self, forKey: .moodChange)
        dayShift = (try? values.decode(DayShift.self, forKey: .dayShift)) ?? .regular
        // План можно выбрать заново. В первых сборках с расписанием пояс ещё не сохраняли.
        let savedZone = try? values.decode(TimeZone.self, forKey: .zone)
        if let plan = try? values.decode(DaySchedule.self, forKey: .schedule), plan.isValid,
            savedZone != nil || !values.contains(.zone)
        {
            schedule = plan
            zone = savedZone
            if let plans = try? values.decode([DaySchedule].self, forKey: .nearby),
                plans.count <= 4, plans.allSatisfy(\.isValid),
                Set(plans.map(\.day) + [plan.day]).count == plans.count + 1
            {
                nearby = plans.sorted { $0.day < $1.day }
            }
        }
        // Только в старом цикле 20/40 длительность фазы ограничивалась этими значениями.
        let legacy = !values.contains(.schedule) && !values.contains(.zone)
        let legacyLimit = isSleeping ? 2400.0 : 1200.0
        guard elapsed.isFinite, elapsed >= 0, !legacy || elapsed < legacyLimit else {
            throw DecodingError.dataCorruptedError(
                forKey: .elapsed, in: values, debugDescription: "Время вне текущей фазы сна")
        }
        if let change = try values.decodeIfPresent(Needs.Change.self, forKey: .satietyChange) {
            guard (0...elapsed).contains(change.at), (0...1).contains(change.level) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .satietyChange, in: values,
                    debugDescription: "Недопустимое время или значение сытости")
            }
            satietyChange = change
        } else {
            // До перекусов любая еда давала 100%. Сохраняем показания на момент выхода,
            // чтобы новая скорость убывания не вернула уже потраченную сытость.
            enum LegacyKeys: CodingKey { case fedAt }
            let old = try decoder.container(keyedBy: LegacyKeys.self)
            let fedAt = try old.decodeIfPresent(TimeInterval.self, forKey: .fedAt)
            if let fedAt, !(0...elapsed).contains(fedAt) {
                throw DecodingError.dataCorruptedError(
                    forKey: .fedAt, in: old, debugDescription: "Время еды вне прошедшей части фазы")
            }
            let start = fedAt == nil ? phaseStart.satiety : 1
            let level = start - 0.125 * ((elapsed - (fedAt ?? 0)) / 3600)
            satietyChange = .init(at: elapsed, level: max(0, level))
        }
        if let moodChange,
            !(0...elapsed).contains(moodChange.at) || !(0...1).contains(moodChange.level)
        {
            throw DecodingError.dataCorruptedError(
                forKey: .moodChange, in: values,
                debugDescription: "Недопустимое время или значение настроения")
        }
    }

    mutating func align(
        at time: LocalTime, changingShiftTo newShift: DayShift? = nil,
        using rng: inout some RandomNumberGenerator
    ) -> Date {
        zone = time.zone
        // После 06:00 план мог ещё не создаться, если таймер ждёт подъёма.
        // В таком случае сегодняшний день уже начался по прежней настройке.
        let phase = DaySchedule.phase(
            at: time, schedule: &schedule, nearby: &nearby, shift: dayShift, newShift: newShift,
            using: &rng)
        if let newShift { dayShift = newShift }
        lunch = phase.lunch
        if isSleeping != phase.sleeping {
            phaseStart = baseNeeds
            elapsed = 0
            satietyChange = .init(at: 0, level: phaseStart.satiety)
            moodChange = nil
            isSleeping = phase.sleeping
        }
        return phase.until
    }

    /// Считаем от начала фазы, чтобы частота тиков не влияла на достижение порогов.
    private var baseNeeds: Needs {
        var current = phaseStart
        current.advance(
            by: elapsed, sleeping: isSleeping, satietyChange: satietyChange, moodChange: moodChange)
        return current
    }

    /// Обида не меняет точку отсчёта шкалы и не складывается при повторной побудке.
    mutating func disturb() {
        upsetRemaining = Self.recoveryTime
    }

    public var needs: Needs {
        let current = baseNeeds
        guard let seconds = upsetRemaining else { return current }
        return Needs(
            satiety: current.satiety, energy: current.energy,
            mood: current.mood - 0.1 * (seconds / Self.recoveryTime))
    }

    // Временная эмоция не должна навсегда переключить состояние между двумя порогами.
    public var mood: Mood {
        var current = baseMood
        if isRecovering { current.update(for: needs) }
        return current
    }

    mutating func postponeLunchHint(for seconds: TimeInterval) {
        lunchHintRemaining = seconds
    }

    mutating func finishMeal(_ portion: Portion) {
        switch portion {
        case .snack:
            satietyChange = .init(at: elapsed, level: min(1, baseNeeds.satiety + 0.1))
        case .lunch(let day):
            satietyChange = .init(at: elapsed, level: 1)
            lastLunchDay = day
            lunchHintRemaining = nil
        }
        baseMood.update(for: baseNeeds)
    }

    mutating func pet(tooMuch: Bool = false) {
        let level = tooMuch ? max(0, baseNeeds.mood - 0.05) : min(1, baseNeeds.mood + 0.1)
        moodChange = .init(at: elapsed, level: level)
        baseMood.update(for: baseNeeds)
    }

    /// Один интервал без смены фазы. Границы по местному времени передаёт симуляция.
    mutating func advance(by seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        if let left = upsetRemaining {
            upsetRemaining = seconds >= left ? nil : left - seconds
        }
        if let left = lunchHintRemaining {
            lunchHintRemaining = seconds >= left ? nil : left - seconds
        }
        let end = elapsed + seconds
        // Во сне энергия растёт, а сытость и настроение падают. Все три шкалы могут
        // достичь порога безмятежности вместе лишь на короткое время внутри шага.
        if isSleeping {
            let crossing = phaseStart.sleepTimeToReachEnergy(Mood.sereneThreshold)
            if elapsed < crossing && crossing < end {
                elapsed = crossing
                baseMood.update(for: baseNeeds)
            }
        }
        elapsed = end
        baseMood.update(for: baseNeeds)
    }
}
