import Foundation

/// Короткие дремоты чередуются с периодами бодрствования независимо от времени суток.
public struct SleepCycle: Codable, Sendable {
    private static let awakeDuration: TimeInterval = 20 * 60
    private static let napDuration: TimeInterval = 40 * 60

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
        // Голод может скрывать сонливость в Mood, но уставшему коту всё равно нужен сон.
        isSleeping = needs.energy <= Mood.sleepyThreshold
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isSleeping = try values.decode(Bool.self, forKey: .isSleeping)
        mood = try values.decode(Mood.self, forKey: .mood)
        phaseStart = try values.decode(Needs.self, forKey: .phaseStart)
        elapsed = try values.decode(TimeInterval.self, forKey: .elapsed)
        fedAt = try values.decodeIfPresent(TimeInterval.self, forKey: .fedAt)
        moodChange = try values.decodeIfPresent(Needs.MoodChange.self, forKey: .moodChange)
        guard (0..<phaseDuration).contains(elapsed) else {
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

    private var phaseDuration: TimeInterval {
        isSleeping ? Self.napDuration : Self.awakeDuration
    }

    public var timeUntilTransition: TimeInterval { phaseDuration - elapsed }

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

    public mutating func advance(by seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        var remaining = seconds
        while remaining > 0 {
            let step = min(remaining, timeUntilTransition)
            remaining -= step
            advancePhase(to: elapsed + step)
            guard elapsed >= phaseDuration else { return }
            phaseStart = needs
            fedAt = nil
            moodChange = nil
            elapsed = 0
            isSleeping.toggle()

            // После насыщения шкал полные циклы повторяются без изменений.
            if !isSleeping && phaseStart == Needs(satiety: 0, energy: 1, mood: 0) {
                remaining.formTruncatingRemainder(dividingBy: Self.awakeDuration + Self.napDuration)
            }
        }
    }

    private mutating func advancePhase(to end: TimeInterval) {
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
