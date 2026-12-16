/// Наблюдение за симуляцией не меняет ни её состояние, ни последовательность случайных чисел.
public struct BehaviorSnapshot: Equatable, Sendable {
    public enum Candidate: Equatable, Sendable {
        case walk, settle, hide
    }

    public struct Scores: Equatable, Sendable {
        public let walk, settle: Double
    }

    public enum Decision: Equatable, Sendable {
        case automatic(Candidate, scores: Scores, variation: Double)
        case manual(Candidate)
        case hiding(HidingReason)
    }

    public enum HidingReason: Equatable, Sendable {
        case game, solitude, overstimulated
    }

    public enum Occupation: Equatable, Sendable {
        case idle, stroll, sleep, waking, lunch, meal, petting, pickup, play, hunt, hiding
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
}
