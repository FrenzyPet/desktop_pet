import Foundation

/// Короткие дремоты чередуются с периодами бодрствования независимо от времени суток.
public struct SleepCycle: Sendable {
    private static let awakeDuration: TimeInterval = 20 * 60
    private static let napDuration: TimeInterval = 40 * 60

    public private(set) var isSleeping: Bool
    public private(set) var mood: Mood
    private var phaseStart: Needs
    private var elapsed: TimeInterval = 0

    public init(needs: Needs = Needs()) {
        phaseStart = needs
        mood = Mood(needs: needs)
        // Голод может скрывать сонливость в Mood, но уставшему коту всё равно нужен сон.
        isSleeping = needs.energy <= Mood.sleepyThreshold
    }

    private var phaseDuration: TimeInterval {
        isSleeping ? Self.napDuration : Self.awakeDuration
    }

    public var timeUntilTransition: TimeInterval { phaseDuration - elapsed }

    /// Считаем от начала фазы, чтобы частота тиков не влияла на достижение порогов.
    public var needs: Needs {
        var current = phaseStart
        current.advance(by: elapsed, sleeping: isSleeping)
        return current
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
