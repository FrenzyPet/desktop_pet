/// Пауза в секундах от конца предыдущей вставки. Иногда Сенека долго смотрит в одну точку.
struct IdleRoutine {
    static let steps: [(clip: String, pause: ClosedRange<Double>)] = [
        ("blink", 3...4.5),
        ("tailTwitch", 4...6),
        ("blink", 8...11),
        ("earTwitch", 2...3),
        ("tailTwitch", 12...16),
        ("blink", 4...7),
        ("blink", 9...13),
        ("tailTwitch", 3...5),
    ]
    private var index = 0

    func pause(using rng: inout some RandomNumberGenerator) -> Double {
        Double.random(in: Self.steps[index].pause, using: &rng)
    }

    mutating func nextClip() -> String {
        let clip = Self.steps[index].clip
        index = (index + 1) % Self.steps.count
        return clip
    }
}
