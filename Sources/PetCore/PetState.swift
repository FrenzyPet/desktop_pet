import Foundation

/// Сохраняем ход сна, потребности и внешность. При запуске движение начинается заново.
public struct PetState: Codable, Sendable {
    public static let currentVersion = 1
    public let version: Int
    public let savedAt: Date
    public let sleep: SleepCycle
    // В ранних сохранениях версии 1 ключей палитры ещё нет.
    public let coat: String?
    public let eyes: String?

    public init(sleep: SleepCycle, savedAt: Date, coat: String? = nil, eyes: String? = nil) {
        version = Self.currentVersion
        self.savedAt = savedAt
        self.sleep = sleep
        self.coat = coat
        self.eyes = eyes
    }
}
