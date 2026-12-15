import Foundation

/// Потребности питомца. Каждое значение в диапазоне 0...1, где 1 — полностью удовлетворено.
public struct Needs: Equatable, Codable, Sendable {
    struct Change: Codable, Sendable {
        let at: TimeInterval
        let level: Double
    }

    private static let hourlyDecay = (satiety: 0.025, energy: 0.10, mood: 0.05)
    private static let hourlyRecovery = 0.20

    public private(set) var satiety: Double
    public private(set) var energy: Double
    public private(set) var mood: Double

    public init(satiety: Double = 1, energy: Double = 1, mood: Double = 1) {
        self.satiety = Self.clamp(satiety)
        self.energy = Self.clamp(energy)
        self.mood = Self.clamp(mood)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            satiety: values.decode(Double.self, forKey: .satiety),
            energy: values.decode(Double.self, forKey: .energy),
            mood: values.decode(Double.self, forKey: .mood)
        )
    }

    /// Изменение шкал за один интервал сна или бодрствования в секундах.
    mutating func advance(
        by seconds: TimeInterval, sleeping: Bool, satietyChange: Change? = nil,
        moodChange: Change? = nil
    ) {
        guard seconds.isFinite, seconds >= 0 else { return }
        let hours = seconds / 3600
        let energyRate = sleeping ? Self.hourlyRecovery : -Self.hourlyDecay.energy
        let satietyHours = (seconds - (satietyChange?.at ?? 0)) / 3600
        satiety = Self.clamp(
            (satietyChange?.level ?? satiety) - Self.hourlyDecay.satiety * satietyHours)
        energy = Self.clamp(energy + energyRate * hours)
        let moodHours = (seconds - (moodChange?.at ?? 0)) / 3600
        mood = Self.clamp((moodChange?.level ?? mood) - Self.hourlyDecay.mood * moodHours)
    }

    func sleepTimeToReachEnergy(_ target: Double) -> TimeInterval {
        max(0, target - energy) / Self.hourlyRecovery * 3600
    }

    private static func clamp(_ value: Double) -> Double {
        value.isNaN ? 0 : min(1, max(0, value))
    }
}
