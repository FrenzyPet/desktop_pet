/// Положение игрушки сообщает сцена. На лету и в руке хозяина её не забираем.
public enum BallState: Equatable, Sendable {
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

extension PetSize {
    // Под вытянутой лапой центр мячика на 18 пикселей впереди и на 7 выше опоры.
    var ballReach: Double { 18 * scale }
    package var ballRadius: Double { 7 * scale }
}

extension BehaviorSnapshot.BallGame {
    /// Запас на поиск, укладку, удары и передышки. Дорогу и приглашение считаем отдельно.
    var duration: Double {
        switch self {
        case .lazy: 14
        case .classic: 24
        case .kitten: 27
        }
    }
}

/// До первого удара нужно найти мяч и встать так, чтобы было куда бежать.
struct SoloPlay {
    /// В этих границах Сенека может встать с любой стороны мячика, не задевая стену хвостом.
    static func ballLimits(left: ClosedRange<Double>, right: ClosedRange<Double>, reach: Double)
        -> (min: Double, max: Double)
    {
        (right.lowerBound + reach, left.upperBound - reach)
    }

    let approach: Double
    private let carryTo: Double?
    let facesLeft: Bool
    let canRun: Bool
    let approachTime: Double

    init?(
        ball: BallState, stash: Double?, from x: Double,
        left: ClosedRange<Double>, right: ClosedRange<Double>, size: PetSize = .regular
    ) {
        let runway: Double
        switch ball {
        case .stashed:
            guard let stash else { return nil }
            approach = stash
            facesLeft = stash > x
            let bounds = facesLeft ? left : right
            runway = bounds.upperBound - bounds.lowerBound - 48
            guard runway >= 144 else { return nil }
            carryTo = facesLeft ? bounds.upperBound - 48 : bounds.lowerBound + 48
        case .resting(let ballX):
            let limits = Self.ballLimits(left: left, right: right, reach: size.ballReach)
            // Даже из середины должно оставаться хотя бы 20 точек для короткого толчка.
            guard limits.max - limits.min >= 40, ballX >= limits.min, ballX <= limits.max else {
                return nil
            }
            let facingLeft = ballX + size.ballReach
            let facingRight = ballX - size.ballReach
            let leftRoom = facingLeft - left.lowerBound
            let rightRoom = right.upperBound - facingRight
            runway = max(leftRoom, rightRoom)
            facesLeft = leftRoom > rightRoom
            approach = facesLeft ? facingLeft : facingRight
            carryTo = nil
        case .held, .moving: return nil
        }
        canRun = runway >= 240
        let distance = abs(approach - x) + abs((carryTo ?? approach) - approach)
        approachTime = distance / Walk.speed
    }

    func activity(_ game: BehaviorSnapshot.BallGame, from x: Double, invite: Bool) -> Activity {
        var steps: [Activity.Step] = []
        if approach != x {
            steps += [.transition(from: .sit, to: .walk), .walk(Walk(from: x, to: approach))]
        }
        if let carryTo {
            steps += [
                .ball(.search), .ball(.carry(Walk(from: approach, to: carryTo))), .ball(.lower()),
            ]
        }
        steps.append(.ball(.ready))
        switch game {
        case .lazy:
            steps += [.ball(.nudge), .ball(.chase(running: false)), .ball(.stop)]
        case .classic:
            steps += [.ball(.tap), .ball(.chase(running: true)), .ball(.pin)]
        case .kitten:
            steps += [.ball(.bat), .ball(.chase(running: true)), .ball(.quickPin)]
        }
        if invite { steps.append(.ball(.invite)) }
        switch game {
        case .lazy: break
        case .classic:
            steps += [.ball(.swing), .ball(.smack), .ball(.chase(running: true)), .ball(.caught)]
        case .kitten:
            steps += [
                .ball(.quickSwing), .ball(.bat), .ball(.chase(running: true)), .ball(.quickPin),
                .ball(.quickSwing), .ball(.smack), .ball(.chase(running: true)), .ball(.caught),
            ]
        }
        return Activity(.play, steps[0], then: steps.dropFirst())
    }
}

/// Шаги одной игры. Хозяин может перехватить инициативу даже во время погони.
enum BallStep {
    case search
    case carry(Walk)
    case lower(cursorX: Double? = nil)
    case ready, tap
    case chase(running: Bool)
    case pin, invite, swing, smack, caught
    case nudge, stop, bat, quickPin, quickSwing
    case track, spring, pursue, awaitLanding
    case caughtThrow, lift
    case fetch(cursorX: Double, turned: Bool)
    case delivered

    func action(
        at x: Double, facesLeft: Bool, left: ClosedRange<Double>, right: ClosedRange<Double>,
        size: PetSize = .regular
    ) -> PetCommand.Ball? {
        let sign = facesLeft ? -1.0 : 1.0
        let room = facesLeft ? x - left.lowerBound : right.upperBound - x
        let limits = SoloPlay.ballLimits(left: left, right: right, reach: size.ballReach)
        let ballX = x + sign * size.ballReach
        let travel = max(0, facesLeft ? ballX - limits.min : limits.max - ballX)
        switch self {
        case .carry, .lower, .lift, .fetch: return .carry
        case .ready, .pin, .stop, .quickPin, .caught, .caughtThrow, .delivered, .invite, .swing,
            .quickSwing:
            return .place(x: ballX)
        case .nudge: return .hit(dx: sign * min(40, travel), dy: 0)
        case .bat:
            // Два коротких рывка оставляют место для последнего сильного удара.
            return .hit(dx: sign * min(240, room * 0.32), dy: 130)
        case .tap: return .hit(dx: sign * 90, dy: 90)
        case .smack:
            // На коротком пути до поимки проходит 0,46 с клипа smackBall и ещё
            // несколько кадров погони. Оставляем запас даже при 12 кадрах в секунду.
            let catchTime = 0.65
            let speed = min(500, max(90, room - 92), travel / catchTime)
            return .hit(dx: sign * speed, dy: 220)
        case .search, .chase, .track, .spring, .pursue, .awaitLanding:
            return nil
        }
    }

    var animation: PetCommand.Animation {
        switch self {
        case .search: .idleClip("searchBall")
        case .carry: .pose(.walk)
        case .lower: .idleClip("lowerBall")
        case .ready: .idleClip("watchBall")
        case .nudge: .idleClip("nudgeBall")
        case .stop: .idleClip("stopBall")
        case .bat: .idleClip("batBall")
        case .quickPin: .idleClip("quickPin")
        case .quickSwing: .idleClip("quickSwing")
        case .tap: .idleClip("tapBall")
        case .invite: .idleClip("inviteBall")
        case .track, .awaitLanding: .pose(.trackBall)
        case .spring: .idleClip("springBall")
        case .chase(let running): .pose(running ? .chase : .walk)
        case .pursue: .pose(.chase)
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
