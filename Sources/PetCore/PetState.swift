import Foundation

public enum PetSize: String, CaseIterable, Sendable {
    case small, regular, large

    /// Сколько точек рабочего стола занимает один пиксель пробного листа.
    package var scale: Double {
        switch self {
        case .small: 1
        case .regular: 2
        case .large: 3
        }
    }
}

/// Сохраняем ход сна, потребности и настройки. При запуске движение начинается заново.
public struct PetState: Codable, Sendable {
    public static let currentVersion = 1
    public let version: Int
    public let savedAt: Date
    public let sleep: SleepCycle
    // В ранних сохранениях версии 1 настроек внешности ещё нет.
    public let coat: String?
    public let eyes: String?
    public let soundEnabled: Bool?
    public let bowlSoundEnabled: Bool?
    public let meowEnabled: Bool?
    public let trillsEnabled: Bool?
    public let quietUntil: Date?
    public let journalEnabled: Bool?
    /// Экран, выбранный хозяином. Без выбора Сенека живёт на основном.
    public let display: String?

    private let sayings: String?
    public var sayingFrequency: SayingFrequency {
        sayings.flatMap(SayingFrequency.init(rawValue:)) ?? .regular
    }

    private let size: String?
    public var petSize: PetSize { size.flatMap(PetSize.init(rawValue:)) ?? .regular }

    public init(
        sleep: SleepCycle, savedAt: Date, coat: String? = nil, eyes: String? = nil,
        petSize: PetSize = .regular, soundEnabled: Bool = false, bowlSoundEnabled: Bool = false,
        meowEnabled: Bool = false, trillsEnabled: Bool = false, quietUntil: Date? = nil,
        sayingFrequency: SayingFrequency = .regular, journalEnabled: Bool = false,
        display: String? = nil
    ) {
        version = Self.currentVersion
        self.savedAt = savedAt
        self.sleep = sleep
        self.coat = coat
        self.eyes = eyes
        self.soundEnabled = soundEnabled
        self.bowlSoundEnabled = bowlSoundEnabled
        self.meowEnabled = meowEnabled
        self.trillsEnabled = trillsEnabled
        self.quietUntil = quietUntil
        self.journalEnabled = journalEnabled
        self.display = display
        sayings = sayingFrequency.rawValue
        size = petSize.rawValue
    }
}
