/// Наблюдение за симуляцией не меняет ни её состояние, ни последовательность случайных чисел.
public struct BehaviorSnapshot: Equatable, Sendable {
    public enum Habit: String, CaseIterable, Sendable {
        case wash, stretch, yawn, scratch
    }

    public enum Sage: String, CaseIterable, Sendable {
        case contemplate, slowBlink, longLook, observe, request

        var approachesCursor: Bool { self == .observe || self == .request }
    }

    public enum BallGame: CaseIterable, Sendable {
        case lazy, classic, kitten
    }

    public enum Candidate: Equatable, Sendable {
        case walk, settle, hide
        case habit(Habit)
        case sage(Sage)
        case zoomies
        case ball(BallGame)
    }

    public struct Scores: Equatable, Sendable {
        public let walk, settle: Double
    }

    public enum Decision: Equatable, Sendable {
        case automatic(Candidate, scores: Scores, variation: Double)
        case spontaneous(Candidate)
        case manual(Candidate)
        case hiding(HidingReason)
        case cursorDart, sharedBall, typing, greeting
        case appSwitch(visiting: Bool)
    }

    public enum HidingReason: Equatable, Sendable {
        case game, solitude, overstimulated
    }

    public enum Occupation: String, Decodable, CaseIterable, Sendable {
        case idle, stroll, sleep, waking, lunch, meal, petting, pickup, play, hunt, hiding
        case habit, zoomies, sage
    }

    public enum Blocker: Equatable, Sendable {
        case inactive, hidden, scripted, asleep, busy, noRoom
    }

    public let occupation: Occupation
    public let animation: PetCommand.Animation
    public let scores: Scores?
    public let lastDecision: Decision?
    package let decisionCount: Int
    public let blocker: Blocker?
    public let canSay: Bool
    public let canHide: Bool
    public let canRun: Bool
    public let canPlayBall: Bool
    let canChaseBall: Bool

    public func canStart(_ choice: Candidate) -> Bool {
        switch choice {
        case .habit, .sage: blocker == nil || blocker == .noRoom
        case .zoomies: canRun
        case .ball(.lazy): canPlayBall
        case .ball: canChaseBall
        case .hide: canHide
        case .walk, .settle: blocker == nil
        }
    }
}
