/// Общий срок пряток идёт и во время выглядывания. За сценку отвечают концы клипов.
struct Hiding {
    private enum Clip: String {
        case peekEars, peek, duck, peekAgain, reachHigh, reachLow, retreat
    }

    private var remaining: Double
    private let peekWindow: Double
    private var untilPeek = Double.infinity
    private var clip: Clip?
    private var reach: Clip?
    private var lastDistanceSquared: Double?

    init(
        seconds: Double, reason: BehaviorSnapshot.HidingReason?, temperament: Temperament,
        using rng: inout some RandomNumberGenerator
    ) {
        remaining = seconds
        peekWindow = temperament.peekWindow
        if reason == .game || reason == nil {
            untilPeek = Double.random(in: temperament.firstPeek, using: &rng)
        }
    }

    var isOver: Bool { remaining == 0 }

    private func canPeek(before deadline: Double) -> Bool {
        clip == nil && untilPeek + peekWindow <= min(remaining, deadline)
    }

    func delay(untilPhaseChange: Double = .infinity) -> Double {
        canPeek(before: untilPhaseChange) ? untilPeek : min(remaining, untilPhaseChange)
    }

    var animation: PetCommand.Animation { clip.map { .idleClip($0.rawValue) } ?? .pose(.hide) }
    var watchesCursor: Bool { clip == .peekEars || clip == .peek || clip == .duck }
    var isDucking: Bool { clip == .duck }

    mutating func advance(by seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        remaining = max(0, remaining - seconds)
        if clip == nil { untilPeek = max(0, untilPeek - seconds) }
    }

    mutating func startPeekIfDue(
        untilPhaseChange: Double, temperament: Temperament,
        using rng: inout some RandomNumberGenerator
    ) {
        // Таймер мог опоздать. Если сценка уже не помещается, дожидаемся выхода с хвостом.
        guard canPeek(before: untilPhaseChange) else { return }
        untilPeek = Double.random(in: temperament.peekInterval, using: &rng)
        lastDistanceSquared = nil
        reach = nil
        clip = .peekEars
    }

    /// Расстояние от своего края и высота над полом в пикселях спрайта.
    mutating func moveCursor(inset: Double, height: Double, radius: Double) {
        guard watchesCursor else { return }
        let dy = height - 25
        let squared = inset >= 0 && dy.isFinite ? inset * inset + dy * dy : .infinity
        let approaching = lastDistanceSquared.map { squared < $0 } ?? false
        lastDistanceSquared = squared
        guard squared < radius * radius else {
            reach = nil
            return
        }
        // Если заметили курсор ещё на ушках, сначала успеваем показать мордочку.
        guard approaching || reach != nil || clip == .duck else { return }
        reach = dy >= 0 ? .reachHigh : .reachLow
        if clip == .peek { clip = .duck }
    }

    mutating func finishClip() {
        switch clip {
        case .peekEars: clip = reach == nil ? .peek : .duck
        case .duck: clip = reach ?? .peekAgain
        case .peek, .peekAgain, .reachHigh, .reachLow: clip = .retreat
        case .retreat: clip = nil
        case nil: break
        }
    }
}
