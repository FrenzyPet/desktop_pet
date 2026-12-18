/// Положение игрушки сообщает сцена. На лету и в руке хозяина её не забираем.
public enum BallState: Equatable, Sendable {
    package static let radius = 14.0  // В точках сцены.

    case stashed
    case held
    case moving(x: Double, height: Double = 0)
    case resting(x: Double)

    var x: Double? {
        switch self {
        case .moving(let x, _), .resting(let x): x
        case .held, .stashed: nil
        }
    }
}

/// Два толчка с погоней. До первого нужно найти мяч и встать так, чтобы было куда бежать.
struct SoloPlay {
    static let reach = 36.0  // От точки опоры до центра мячика под вытянутой лапой.
    let approach: Double
    private let carryTo: Double?
    let facesLeft: Bool

    init?(
        ball: BallState, stash: Double?, from x: Double,
        left: ClosedRange<Double>, right: ClosedRange<Double>
    ) {
        let runway = 240.0
        switch ball {
        case .stashed:
            guard let stash else { return nil }
            approach = stash
            facesLeft = stash > x
            let bounds = facesLeft ? left : right
            guard bounds.upperBound - bounds.lowerBound >= runway + 48 else { return nil }
            carryTo = facesLeft ? bounds.upperBound - 48 : bounds.lowerBound + 48
        case .resting(let ballX):
            let facingLeft = ballX + Self.reach
            let facingRight = ballX - Self.reach
            let leftRoom = left.contains(facingLeft) ? facingLeft - left.lowerBound : 0
            let rightRoom = right.contains(facingRight) ? right.upperBound - facingRight : 0
            guard max(leftRoom, rightRoom) >= runway else { return nil }
            facesLeft = leftRoom > rightRoom
            approach = facesLeft ? facingLeft : facingRight
            carryTo = nil
        case .held, .moving: return nil
        }
    }

    func duration(from x: Double, invite: Bool) -> Double {
        // Помимо ходьбы оставляем время на поиск, оба рывка и умывание.
        let distance = abs(approach - x) + abs((carryTo ?? approach) - approach)
        return distance / Walk.speed + 24 + (invite ? 5 : 0)
    }

    func activity(from x: Double, invite: Bool) -> Activity {
        var steps: [Activity.Step] = []
        if approach != x {
            steps += [.transition(from: .sit, to: .walk), .walk(Walk(from: x, to: approach))]
        }
        if let carryTo {
            steps += [
                .ball(.search), .ball(.carry(Walk(from: approach, to: carryTo))), .ball(.lower),
            ]
        }
        steps += [
            .ball(.ready), .ball(.tap), .ball(.chase), .ball(.pin),
        ]
        if invite { steps.append(.ball(.invite)) }
        steps += [
            .ball(.swing), .ball(.smack), .ball(.chase), .ball(.caught),
        ]
        return Activity(.play, steps[0], then: steps.dropFirst())
    }
}

/// Шаги одной игры. Хозяин может перехватить инициативу даже во время погони.
enum BallStep {
    case search
    case carry(Walk)
    case lower, ready, tap, chase, pin, invite, swing, smack, caught
    case track, spring, pursue, awaitLanding
    case caughtThrow, lift
    case fetch(cursorX: Double, turned: Bool)
    case delivered

    func action(at x: Double, facesLeft: Bool, bounds: ClosedRange<Double>) -> PetCommand.Ball? {
        let sign = facesLeft ? -1.0 : 1.0
        switch self {
        case .carry, .lower, .lift, .fetch: return .carry
        case .ready, .pin, .caught, .caughtThrow, .delivered:
            return .place(x: x + sign * SoloPlay.reach)
        case .tap: return .hit(dx: sign * 90, dy: 90)
        case .smack:
            // Оставляем у края место для разворота и следующей игры.
            let room = facesLeft ? x - bounds.lowerBound : bounds.upperBound - x
            return .hit(dx: sign * min(500, max(90, room - 92)), dy: 220)
        case .search, .chase, .invite, .swing, .track, .spring, .pursue, .awaitLanding: return nil
        }
    }

    var animation: PetCommand.Animation {
        switch self {
        case .search: .idleClip("searchBall")
        case .carry: .pose(.walk)
        case .lower: .idleClip("lowerBall")
        case .ready: .idleClip("watchBall")
        case .tap: .idleClip("tapBall")
        case .invite: .idleClip("inviteBall")
        case .track, .awaitLanding: .pose(.trackBall)
        case .spring: .idleClip("springBall")
        case .chase, .pursue: .pose(.chase)
        case .pin: .idleClip("pinBall")
        case .swing: .idleClip("swingPaw")
        case .smack: .idleClip("smackBall")
        case .caught: .idleClip("catchBall")
        case .caughtThrow: .idleClip("catchThrow")
        case .lift: .idleClip("liftBall")
        case .fetch: .pose(.fetch)
        case .delivered: .idleClip("deliverBall")
        }
    }
}
