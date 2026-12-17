/// Общее состояние Сенеки. Числовое настроение Needs.mood — одна из трёх его составляющих.
public enum Mood: String, Codable, Sendable {
    case serene, content, bored, hungry, sleepy, aloof

    public enum Tail: String, Sendable {
        case raised, relaxed, drooping, hooked, resting, stiff
    }

    public var tail: Tail {
        switch self {
        case .serene: .raised
        case .content: .relaxed
        case .bored: .drooping
        case .hungry: .hooked
        case .sleepy: .resting
        case .aloof: .stiff
        }
    }

    static let hungryThreshold = 0.30
    static let boredThreshold = 0.40
    static let sleepyThreshold = 0.30
    static let sereneThreshold = 0.80

    public init(needs: Needs) {
        self = .content
        update(for: needs)
    }

    /// После изменения потребностей обновляем текущее состояние, чтобы учесть порог выхода.
    public mutating func update(for needs: Needs) {
        // Более важное состояние может прервать текущее даже до достижения порога выхода.
        if isLow(needs.mood, for: .aloof, enter: 0.15, exit: 0.25) {
            self = .aloof
        } else if isLow(needs.satiety, for: .hungry, enter: Self.hungryThreshold, exit: 0.40) {
            self = .hungry
        } else if isLow(needs.energy, for: .sleepy, enter: Self.sleepyThreshold, exit: 0.40) {
            self = .sleepy
        } else if isLow(needs.mood, for: .bored, enter: Self.boredThreshold, exit: 0.50) {
            self = .bored
        } else {
            let lowest = min(needs.satiety, needs.energy, needs.mood)
            let serene = self == .serene ? lowest > 0.70 : lowest >= Self.sereneThreshold
            self = serene ? .serene : .content
        }
    }

    private func isLow(_ level: Double, for state: Mood, enter: Double, exit: Double) -> Bool {
        self == state ? level < exit : level <= enter
    }
}
