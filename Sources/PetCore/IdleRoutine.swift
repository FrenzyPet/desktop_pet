/// Пауза в секундах от конца предыдущей вставки. Иногда Сенека долго смотрит в одну точку.
public struct IdleRoutine {
    private static let steps: [(clip: String, pause: ClosedRange<Double>)] = [
        ("blink", 3...4.5),
        ("tailTwitch", 4...6),
        ("blink", 8...11),
        ("blink", 2...3),
        ("tailTwitch", 12...16),
        ("blink", 4...7),
        ("blink", 9...13),
        ("tailTwitch", 3...5),
    ]
    private var index = 0

    public init() {}

    public mutating func next(using rng: inout some RandomNumberGenerator) -> (
        clip: String, pause: Double
    ) {
        let step = Self.steps[index]
        index = (index + 1) % Self.steps.count
        return (step.clip, Double.random(in: step.pause, using: &rng))
    }
}
