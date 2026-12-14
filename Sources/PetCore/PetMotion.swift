/// Координаты точки опоры и движение питомца. Ось Y направлена вверх.
struct PetMotion {
    private enum State {
        case sitting
        case curlingUp
        case sleeping
        case wakingUp
        case acting(Activity)
        case held(offsetX: Double, offsetY: Double)
        case falling(Fall)

        static var landing: State { .acting(Activity(.transition(from: .fall, to: .sit))) }
    }

    private(set) var x = 0.0
    private(set) var y = 0.0
    private(set) var facesLeft: Bool
    private var state = State.sitting
    private var idle = IdleRoutine()
    private var brain: Brain?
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
        case .acting(let activity): activity.step.animation
        case .held: .pose(.held)
        case .falling: .pose(.fall)
        }
    }

    private var step: Activity.Step? {
        guard case .acting(let activity) = state else { return nil }
        return activity.step
    }

    private mutating func finishStep() {
        guard case .acting(let activity) = state else { return }
        if case .eat = activity.step {
            mealTarget = nil
            brain?.reset(after: .meal)
        }
        state = activity.next.map(State.acting) ?? .sitting
        // Прогулку могут прервать до того, как Сенека действительно уляжется.
        if case .loaf = step { brain?.reset(after: .settled) }
    }

    /// При запуске и после паузы сразу показываем актуальную позу.
    /// Еда, перенос, прогулка и разовые клипы сначала завершаются сами.
    mutating func syncSleep(_ sleeping: Bool, immediately: Bool) {
        switch state {
        case .sitting where sleeping:
            brain?.reset(after: nil)
            state = immediately ? .sleeping : .curlingUp
        case .sleeping where !sleeping:
            state = immediately ? .sitting : .wakingUp
        case .curlingUp where immediately, .wakingUp where immediately:
            state = sleeping ? .sleeping : .sitting
        case .acting where sleeping:
            guard case .loaf = step else { return }
            // Из буханки сначала садимся. После показа сразу спим.
            brain?.reset(after: nil)
            if immediately { state = .sleeping } else { finishStep() }
        default: break
        }
    }

    func nextTick(
        untilPhaseChange: Double = .infinity, using rng: inout some RandomNumberGenerator
    ) -> PetCommand.Tick {
        switch state {
        case .falling: .frame
        case .sitting: .after(min(untilPhaseChange, idle.pause(using: &rng)))
        case .sleeping: .after(untilPhaseChange)
        case .acting(let activity):
            switch activity.step {
            case .walk: .frame
            case .loaf(let seconds): .after(min(untilPhaseChange, seconds))
            default: .none
            }
        case .held, .curlingUp, .wakingUp: .none
        }
    }

    private var horizontal: ClosedRange<Double> { facesLeft ? left : right }

    private var carePose: PetCommand.Pose {
        if case .pose(let pose) = animation { return pose }
        return .sit
    }

    var canPet: Bool {
        guard placed else { return false }
        switch state {
        case .sitting, .sleeping: return true
        default: break
        }
        switch step {
        case .idleClip, .loaf: return true
        default: return false
        }
    }

    mutating func purr() {
        brain?.reset()
        state = .acting(.care(from: carePose, ending: .purr))
    }

    mutating func walkAway() {
        brain?.reset()
        let target = turnAndTarget(distance: 144)
        guard target != x else {
            let pose = carePose
            state = pose == .sit ? .sitting : .acting(Activity(.transition(from: pose, to: .sit)))
            return
        }
        state = .acting(
            .care(
                from: carePose, path: Walk(from: x, to: target),
                ending: .transition(from: .walk, to: .sit)))
    }

    var canFeed: Bool {
        guard placed, mealTarget == nil else { return false }
        if canPet { return true }
        switch step {
        case .purr, .walk, .transition(from: .sit, to: .walk): return true
        default: return false
        }
    }

    var bowl: PetCommand.Bowl? {
        guard let mealTarget else { return nil }
        if case .eat = step { return .init(x: x, y: y, facesLeft: facesLeft) }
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
        brain?.reset()
        let target = turnAndTarget(distance: 120)
        mealTarget = target
        let path = target == x ? nil : Walk(from: x, to: target)
        state = .acting(.care(from: carePose, path: path, ending: .eat))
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
            brain = nil
            walk(to: target)
        } else {
            brain = Brain()
        }
    }

    mutating func walk(to target: Double, loafFor seconds: Double? = nil) {
        guard case .sitting = state, target.isFinite, target != x else { return }
        let path = Walk(from: x, to: target)
        facesLeft = path.facesLeft
        clampPosition()
        guard !path.advance(from: x, by: 0, within: horizontal).arrived else { return }
        state = .acting(.stroll(path, loafFor: seconds))
    }

    mutating func pickUp(atX cursorX: Double, y cursorY: Double) {
        mealTarget = nil
        brain?.reset()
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
        state = y <= vertical.lowerBound ? .landing : .falling(Fall())
    }

    mutating func advance(by seconds: Double) {
        switch state {
        case .acting:
            guard case .walk(let walk) = step else { return }
            let movement = walk.advance(from: x, by: seconds, within: horizontal)
            x = movement.x
            if movement.arrived { finishStep() }
        case .falling(var fall):
            let movement = fall.advance(from: y, by: seconds, floor: vertical.lowerBound)
            y = movement.y
            state = movement.landed ? .landing : .falling(fall)
        default:
            break
        }
    }

    mutating func animationFinished(_ completed: PetCommand.Animation, sleeping: Bool = false) {
        guard completed == animation else { return }
        switch state {
        case .curlingUp: state = .sleeping
        case .wakingUp: state = .sitting
        case .acting(let activity):
            switch activity.step {
            case .walk, .loaf: break
            case .transition(from: .walk, to: .sit) where sleeping:
                // Пока шли, пришло время сна. Из посадки сразу сворачиваемся клубком.
                state = .sitting
            default: finishStep()
            }
        default: break
        }
    }

    mutating func idlePauseFinished(
        sleep: SleepCycle, localHour: Int, using rng: inout some RandomNumberGenerator
    ) {
        if case .loaf = step {
            finishStep()
            return
        }
        guard case .sitting = state else { return }
        if let plan = brain?.choose(
            from: x, facingLeft: left, facingRight: right, needs: sleep.needs, mood: sleep.mood,
            localHour: localHour, using: &rng)
        {
            walk(to: plan.target, loafFor: plan.loafFor)
        } else {
            state = .acting(Activity(.idleClip(idle.nextClip(for: sleep.mood))))
        }
    }
}
