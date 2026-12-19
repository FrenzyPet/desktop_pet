/// Пауза в секундах от конца предыдущей вставки. Иногда Сенека долго смотрит в одну точку.
package struct IdleRoutine {
    enum Gesture {
        case gaze, blink, tailTwitch, earTwitch

        func clip(for mood: Mood) -> String {
            switch self {
            case .gaze where mood == .hungry: "hungry_stare"
            case .gaze where mood == .aloof: "aloof"
            case .gaze, .blink: "blink"
            case .tailTwitch: "tailTwitch"
            case .earTwitch: "earTwitch"
            }
        }
    }

    static let steps: [(gesture: Gesture, pause: ClosedRange<Double>)] = [
        (.gaze, 3...4.5),
        (.tailTwitch, 4...6),
        (.blink, 8...11),
        (.earTwitch, 2...3),
        (.tailTwitch, 12...16),
        (.gaze, 4...7),
        (.blink, 9...13),
        (.tailTwitch, 3...5),
    ]
    private var index = 0

    package init() {}

    package func pause(using rng: inout some RandomNumberGenerator) -> Double {
        Double.random(in: Self.steps[index].pause, using: &rng)
    }

    package mutating func nextClip(for mood: Mood) -> String {
        let clip = Self.steps[index].gesture.clip(for: mood)
        index = (index + 1) % Self.steps.count
        return clip
    }
}
