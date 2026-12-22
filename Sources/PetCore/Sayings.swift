/// Реплики из локального каталога. Условия одной записи должны совпасть одновременно.
public struct Saying: Decodable, Sendable {
    enum Tone: String, Decodable { case stoic, ironic, philosophical }

    enum Period: String, Decodable {
        case morning, day, evening, night

        init(hour: Int) {
            switch hour {
            case 6..<12: self = .morning
            case 12..<18: self = .day
            case 18..<23: self = .evening
            default: self = .night
            }
        }
    }

    enum Event: String, Decodable {
        case loaf, game, solitude, overstimulated, disturbed, missed, invited, delivered
        case wash, stretch, yawn, scratch
        case contemplate, slowBlink, longLook, observe, greeting
    }

    let text: String
    let tone: Tone
    let occupation: BehaviorSnapshot.Occupation
    var event: Event?
    var mood: Mood?
    var period: Period?
}

public enum SayingFrequency: String, CaseIterable, Sendable {
    case off, rare, regular

    /// Пауза после реплики в секундах.
    var pause: ClosedRange<Double>? {
        switch self {
        case .off: nil
        case .rare: (45 * 60)...(90 * 60)
        case .regular: (15 * 60)...(30 * 60)
        }
    }
}

struct Sayings {
    private static let memory = 5

    struct Moment {
        let occupation: BehaviorSnapshot.Occupation
        var event: Saying.Event?
    }

    let lines: [Saying]
    var frequency = SayingFrequency.regular {
        didSet {
            // Иначе после перехода с редких реплик на обычные Сенека молчал бы до полутора часов.
            if let pause = frequency.pause { remaining = min(remaining, pause.upperBound) }
        }
    }
    /// Последние фразы от давних к недавним, без повторов.
    private(set) var recent: [String] = []
    private(set) var remaining = 120.0

    mutating func advance(by seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        remaining = max(0, remaining - seconds)
    }

    mutating func choose(
        for moment: Moment, mood: Mood, hour: Int, manual: Bool,
        present: @autoclosure () -> Bool, using rng: inout some RandomNumberGenerator
    ) -> String? {
        guard let pause = frequency.pause, manual || (remaining == 0 && present()) else {
            return nil
        }
        // Моргания случаются каждые несколько секунд. Оставляем шанс более редким сценкам.
        if !manual && moment.event == nil {
            switch moment.occupation {
            case .idle where Int.random(in: 0..<30, using: &rng) != 0: return nil
            case .stroll where Int.random(in: 0..<4, using: &rng) != 0: return nil
            default: break
            }
        }
        let period = Saying.Period(hour: hour)
        let matches = lines.filter {
            $0.occupation == moment.occupation && $0.event == moment.event
                && ($0.mood == nil || $0.mood == mood)
                && ($0.period == nil || $0.period == period)
                && $0.text != recent.last
        }
        let fresh = matches.filter { !recent.contains($0.text) }
        guard
            let text = fresh.randomElement(using: &rng)?.text
                ?? recent.first(where: { text in matches.contains { $0.text == text } })
        else { return nil }
        recent.removeAll { $0 == text }
        recent.append(text)
        if recent.count > Self.memory { recent.removeFirst() }
        remaining = Double.random(in: pause, using: &rng)
        return text
    }
}
