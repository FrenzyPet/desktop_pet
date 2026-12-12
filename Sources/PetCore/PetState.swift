import Foundation

/// Сохраняем ход сна и потребности. При запуске движение начинается заново.
public struct PetState: Codable, Sendable {
    public static let currentVersion = 1
    public let version: Int
    public let savedAt: Date
    public let sleep: SleepCycle

    public init(sleep: SleepCycle, savedAt: Date) {
        version = Self.currentVersion
        self.savedAt = savedAt
        self.sleep = sleep
    }
}
