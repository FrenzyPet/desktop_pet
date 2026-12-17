/// Наблюдение за симуляцией не меняет ни её состояние, ни последовательность случайных чисел.
public struct BehaviorSnapshot: Equatable, Sendable {
    public enum Habit: String, CaseIterable, Sendable {
        case wash, stretch, yawn, scratch
    }

    public enum Candidate: Equatable, Sendable {
        case walk, settle, hide
        case habit(Habit)
        case zoomies
    }

    public struct Scores: Equatable, Sendable {
        public let walk, settle: Double
    }

    public enum Decision: Equatable, Sendable {
        case automatic(Candidate, scores: Scores, variation: Double)
        case spontaneous(Candidate)
        case manual(Candidate)
        case hiding(HidingReason)
    }

    public enum HidingReason: Equatable, Sendable {
        case game, solitude, overstimulated
    }

    public enum Occupation: Equatable, Sendable {
        case idle, stroll, sleep, waking, lunch, meal, petting, pickup, play, hunt, hiding
        case habit, zoomies
    }

    public enum Blocker: Equatable, Sendable {
        case inactive, hidden, scripted, asleep, busy, noRoom
    }

    public let occupation: Occupation
    public let animation: PetCommand.Animation
    public let scores: Scores?
    public let lastDecision: Decision?
    public let blocker: Blocker?
    public let canHide: Bool
    public let canRun: Bool

    public func canStart(_ choice: Candidate) -> Bool {
        switch choice {
        case .habit: blocker == nil || blocker == .noRoom
        case .zoomies: canRun
        case .hide: canHide
        case .walk, .settle: blocker == nil
        }
    }
}
