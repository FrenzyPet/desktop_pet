/// Координаты точки опоры и движение питомца. Ось Y направлена вверх.
struct PetMotion {
    private enum State {
        case sitting
        case curlingUp
        case sleeping
        indirect case wakingUp(then: State)
        case idleClip(String)
        case purring
        case standingUp(Walk)
        case walking(Walk)
        case eating
        case held(offsetX: Double, offsetY: Double)
        case falling(Fall)
        case sittingDown(from: PetCommand.Pose)
    }

    private(set) var x = 0.0
    private(set) var y = 0.0
    private(set) var facesLeft: Bool
    private var state = State.sitting
    private var idle = IdleRoutine()
    private var wanderer: Wanderer?
    private var left = 0.0...0.0
    private var right = 0.0...0.0
    private var vertical = 0.0...0.0
    private var placed = false
    private var mealTarget: Double?

    init(facesLeft: Bool = false) {
        self.facesLeft = facesLeft
    }

    var animation: PetCommand.Animation {
        switch state {
        case .sitting: .pose(.sit)
        case .curlingUp: .transition(from: .sit, to: .sleep)
        case .sleeping: .pose(.sleep)
        case .wakingUp: .transition(from: .sleep, to: .sit)
        case .idleClip(let name): .idleClip(name)
        case .purring: .idleClip("purr")
        case .standingUp: .transition(from: .sit, to: .walk)
        case .walking: .pose(.walk)
        case .eating: .eat
        case .held: .pose(.held)
        case .falling: .pose(.fall)
        case .sittingDown(let from): .transition(from: from, to: .sit)
        }
    }

    /// При запуске и после паузы сразу показываем актуальную позу.
    /// Еда, перенос, прогулка и разовые клипы сначала завершаются сами.
    mutating func syncSleep(_ sleeping: Bool, immediately: Bool) {
        switch state {
        case .sitting where sleeping:
            wanderer?.reset()
            state = immediately ? .sleeping : .curlingUp
        case .sleeping where !sleeping:
            state = immediately ? .sitting : .wakingUp(then: .sitting)
        case .curlingUp where immediately, .wakingUp(then: .sitting) where immediately:
            state = sleeping ? .sleeping : .sitting
        default: break
        }
    }

    func nextTick(
        untilPhaseChange: Double = .infinity, using rng: inout some RandomNumberGenerator
    ) -> PetCommand.Tick {
        switch state {
        case .walking, .falling: .frame
        case .sitting: .after(min(untilPhaseChange, idle.pause(using: &rng)))
        case .sleeping: .after(untilPhaseChange)
        case .idleClip, .purring, .standingUp, .sittingDown, .held, .eating, .curlingUp, .wakingUp:
            .none
        }
    }

    private var horizontal: ClosedRange<Double> { facesLeft ? left : right }

    var canPet: Bool {
        guard placed else { return false }
        switch state {
        case .sitting, .sleeping, .idleClip: return true
        default: return false
        }
    }

    private mutating func beginCare(_ next: State) {
        if case .sleeping = state {
            state = .wakingUp(then: next)
        } else {
            state = next
        }
    }

    mutating func purr() {
        wanderer?.reset()
        beginCare(.purring)
    }

    mutating func walkAway() {
        wanderer?.reset()
        let target = turnAndTarget(distance: 144)
        // Поглаживание может прервать микродвижение. Если места нет, остаёмся сидеть.
        beginCare(target == x ? .sitting : .standingUp(Walk(from: x, to: target)))
    }

    var canFeed: Bool {
        guard placed, mealTarget == nil else { return false }
        switch state {
        case .sitting, .sleeping, .idleClip, .purring, .standingUp, .walking: return true
        case .held, .falling, .sittingDown, .eating, .curlingUp, .wakingUp: return false
        }
    }

    var bowl: PetCommand.Bowl? {
        guard let mealTarget else { return nil }
        if case .eating = state { return .init(x: x, y: y, facesLeft: facesLeft) }
        let target = min(max(mealTarget, horizontal.lowerBound), horizontal.upperBound)
        return .init(x: target, y: vertical.lowerBound, facesLeft: facesLeft)
    }

    private mutating func turnAndTarget(distance: Double) -> Double {
        // Если впереди тесно, выбираем сторону, где больше места после поворота.
        let leftRoom = min(x, left.upperBound) - left.lowerBound
        let rightRoom = right.upperBound - max(x, right.lowerBound)
        if (facesLeft ? leftRoom : rightRoom) < distance && leftRoom != rightRoom {
            facesLeft = leftRoom > rightRoom
        }
        clampPosition()
        return facesLeft ? max(left.lowerBound, x - distance) : min(right.upperBound, x + distance)
    }

    mutating func feed() {
        guard canFeed else { return }
        wanderer?.reset()
        let target = turnAndTarget(distance: 120)
        mealTarget = target
        guard target != x else {
            beginCare(.eating)
            return
        }
        let path = Walk(from: x, to: target)
        if case .walking = state {
            state = .walking(path)
        } else {
            beginCare(.standingUp(path))
        }
    }

    /// Оболочка рассчитывает допустимые координаты лап для обоих направлений.
    mutating func place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double
    ) {
        left = facingLeft
        right = facingRight
        self.vertical = vertical
        if !placed {
            x = center
            placed = true
        }
        switch state {
        case .held, .falling: break
        default: y = vertical.lowerBound
        }
        clampPosition()
    }

    private mutating func clampPosition() {
        x = min(max(x, horizontal.lowerBound), horizontal.upperBound)
        y = min(max(y, vertical.lowerBound), vertical.upperBound)
    }

    mutating func start(walkingTo target: Double?) {
        if let target {
            wanderer = nil
            walk(to: target)
        } else {
            wanderer = Wanderer()
        }
    }

    mutating func walk(to target: Double) {
        guard case .sitting = state, target.isFinite, target != x else { return }
        let path = Walk(from: x, to: target)
        facesLeft = path.facesLeft
        clampPosition()
        guard !path.advance(from: x, by: 0, within: horizontal).arrived else { return }
        state = .standingUp(path)
    }

    mutating func pickUp(atX cursorX: Double, y cursorY: Double) {
        mealTarget = nil
        wanderer?.reset()
        state = .held(offsetX: cursorX - x, offsetY: cursorY - y)
    }

    mutating func drag(toX cursorX: Double, y cursorY: Double) {
        guard case .held(let dx, let dy) = state else { return }
        x = cursorX - dx
        y = cursorY - dy
        clampPosition()
    }

    mutating func release() {
        guard case .held = state else { return }
        state = y <= vertical.lowerBound ? .sittingDown(from: .fall) : .falling(Fall())
    }

    mutating func advance(by seconds: Double) {
        switch state {
        case .walking(let walk):
            let step = walk.advance(from: x, by: seconds, within: horizontal)
            x = step.x
            if step.arrived { state = mealTarget == nil ? .sittingDown(from: .walk) : .eating }
        case .falling(var fall):
            let step = fall.advance(from: y, by: seconds, floor: vertical.lowerBound)
            y = step.y
            state = step.landed ? .sittingDown(from: .fall) : .falling(fall)
        default:
            break
        }
    }

    mutating func animationFinished(_ completed: PetCommand.Animation) {
        guard completed == animation else { return }
        switch state {
        case .standingUp(let walk): state = .walking(walk)
        case .curlingUp: state = .sleeping
        case .wakingUp(let next): state = next
        case .eating:
            mealTarget = nil
            state = .sitting
        case .sittingDown, .idleClip, .purring: state = .sitting
        default: break
        }
    }

    mutating func idlePauseFinished(mood: Mood, using rng: inout some RandomNumberGenerator) {
        guard case .sitting = state else { return }
        if let target = wanderer?.target(from: x, facingLeft: left, facingRight: right, using: &rng)
        {
            walk(to: target)
        } else {
            state = .idleClip(idle.nextClip(for: mood))
        }
    }
}
