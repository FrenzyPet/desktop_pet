/// Наблюдение за симуляцией не меняет ни её состояние, ни последовательность случайных чисел.
public struct BehaviorSnapshot: Equatable, Sendable {
    public enum Candidate: Equatable, Sendable {
        case walk, settle
    }

    public struct Scores: Equatable, Sendable {
        public let walk, settle: Double
    }

    public enum Decision: Equatable, Sendable {
        case automatic(Candidate, scores: Scores, variation: Double)
        case manual(Candidate)
    }

    public enum Occupation: Equatable, Sendable {
        case idle, stroll, sleep, waking, lunch, meal, petting, pickup, play, hunt
    }

    public enum Blocker: Equatable, Sendable {
        case inactive, hidden, scripted, asleep, busy, noRoom
    }

    public let occupation: Occupation
    public let animation: PetCommand.Animation
    public let scores: Scores?
    public let lastDecision: Decision?
    public let blocker: Blocker?
}
