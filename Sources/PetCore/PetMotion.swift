/// Координаты точки опоры и движение питомца. Ось Y направлена вверх.
struct PetMotion {
    private static let lunchHintClip = "bowlTap"

    private enum State {
        case sitting
        case curlingUp
        case sleeping
        case wakingUp
        case acting(Activity)
        case held(offsetX: Double, offsetY: Double)
        case falling(Fall)
        case landing
    }

    private(set) var x = 0.0
    private(set) var y = 0.0
    private(set) var facesLeft: Bool
    private var state = State.sitting
    private var idle = IdleRoutine()
    private(set) var brain: Brain?
    private var left = 0.0...0.0
    private var right = 0.0...0.0
    private var vertical = 0.0...0.0
    private var placed = false
    // У пустой миски есть цель, но ещё нет порции.
    private var meal: (target: Double, portion: Portion?)?
    private var wokeOnPickup = false

    var isWaitingForLunch: Bool { meal != nil && meal?.portion == nil }
    var isAtEmptyBowl: Bool { isWaitingForLunch && meal?.target == x }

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
        case .landing: .transition(from: .fall, to: .sit)
        }
    }

    private var step: Activity.Step? {
        guard case .acting(let activity) = state else { return nil }
        return activity.step
    }

    var occupation: BehaviorSnapshot.Occupation {
        if isWaitingForLunch { return .lunch }
        switch state {
        case .sitting: return .idle
        case .curlingUp, .sleeping: return .sleep
        case .wakingUp: return .waking
        case .held, .falling, .landing: return .pickup
        case .acting(let activity):
            switch activity.priority {
            case .meal: return .meal
            case .petting: return .petting
            case .pickup: return .pickup
            case .play: return .play
            case .hunt: return .hunt
            case .quiet:
                if case .wake = activity.step { return .waking }
                if case .idleClip = activity.step { return .idle }
                return .stroll
            }
        }
    }

    private var walkSpace: WalkSpace? {
        WalkSpace(from: x, left: left, right: right)
    }

    var manualWalkBlocker: BehaviorSnapshot.Blocker? {
        guard placed else { return .inactive }
        guard brain != nil else { return .scripted }
        guard !isWaitingForLunch, canStart(.quiet) else { return .busy }
        return walkSpace == nil ? .noRoom : nil
    }

    mutating func manualWalk(
        _ candidate: BehaviorSnapshot.Candidate, using rng: inout some RandomNumberGenerator
    ) {
        guard let space = walkSpace,
            let plan = brain?.manualWalk(candidate, in: space, using: &rng)
        else { return }
        walk(to: plan.target, loafFor: plan.loafFor)
    }

    private mutating func finishStep() {
        guard case .acting(let activity) = state else { return }
        state = activity.next.map(State.acting) ?? .sitting
        // Прогулку могут прервать до того, как Сенека действительно уляжется.
        if case .loaf = step { brain?.reset(after: .settled) }
    }

    mutating func sleepPhaseChanged(wasSleeping: Bool) {
        wokeOnPickup = false
        if !wasSleeping { brain?.reset(after: nil) }
    }

    /// При запуске и после паузы сразу показываем актуальную позу.
    /// Пропущенное пробуждение не доигрываем. Еда, перенос и прогулка сохраняются.
    mutating func syncRoutine(sleeping: Bool, lunch: Bool, immediately: Bool) {
        if immediately && animation == .idleClip(Self.lunchHintClip) { state = .sitting }
        if isWaitingForLunch && !lunch {
            meal = nil
            // После паузы не доигрываем подход к исчезнувшей миске.
            if case .acting(let activity) = state, activity.priority == .quiet {
                state = .sitting
            }
        }
        syncSleep(sleeping, immediately: immediately)
        guard lunch, placed, meal == nil else { return }
        if case .loaf = step { finishStep() }
        guard case .sitting = state else { return }
        brain?.reset()
        let target = turnAndTarget(distance: 120)
        meal = (target, nil)
        if target != x { state = .acting(.stroll(Walk(from: x, to: target))) }
    }

    private mutating func syncSleep(_ sleeping: Bool, immediately: Bool) {
        switch state {
        case .sitting where sleeping:
            brain?.reset(after: nil)
            state = immediately ? .sleeping : .curlingUp
        case .sleeping where !sleeping:
            state = immediately ? .sitting : .wakingUp
        case .curlingUp where immediately, .wakingUp where immediately:
            state = sleeping ? .sleeping : .sitting
        case .acting(let activity):
            if case .wake = activity.step, immediately {
                state = sleeping ? .sleeping : .sitting
                return
            }
            guard sleeping, case .loaf = activity.step else { return }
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
        case .held, .landing, .curlingUp, .wakingUp: .none
        }
    }

    private var horizontal: ClosedRange<Double> { facesLeft ? left : right }

    private var carePose: PetCommand.Pose {
        if case .pose(let pose) = animation { return pose }
        return .sit
    }

    /// Общая проверка до смены цели, появления миски или начисления награды.
    private func canStart(_ request: Activity.Priority) -> Bool {
        switch state {
        case .sitting: true
        case .acting(let activity): activity.canBeInterrupted(by: request)
        case .sleeping: request == .petting || request == .pickup
        case .curlingUp, .wakingUp, .falling, .landing: request == .pickup
        case .held: false
        }
    }

    var canPet: Bool { placed && canStart(.petting) }
    var canFeed: Bool { placed && canStart(.meal) }

    mutating func pet(tooMuch: Bool) -> Bool {
        guard canPet else { return false }
        brain?.reset()
        if tooMuch {
            meal = nil
            walkAway()
        } else {
            state = .acting(.care(.purr, from: carePose))
        }
        return true
    }

    private mutating func walkAway() {
        let target = turnAndTarget(distance: 144)
        guard target != x else {
            let pose = carePose
            state =
                pose == .sit
                ? .sitting : .acting(Activity(.petting, .transition(from: pose, to: .sit)))
            return
        }
        state = .acting(.care(.walkAway(Walk(from: x, to: target)), from: carePose))
    }

    var bowl: PetCommand.Bowl? {
        guard let meal else { return nil }
        let target = min(max(meal.target, horizontal.lowerBound), horizontal.upperBound)
        return .init(
            x: target, y: vertical.lowerBound, facesLeft: facesLeft, isEmpty: isWaitingForLunch)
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

    mutating func feed(_ portion: Portion) {
        guard canFeed else { return }
        brain?.reset()
        let target = bowl?.x ?? turnAndTarget(distance: 120)
        meal = (target, portion)
        let path = target == x ? nil : Walk(from: x, to: target)
        state = .acting(.care(.meal(path), from: carePose))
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
        let atBowl = meal?.target == x
        clampPosition()
        if atBowl { meal?.target = x }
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
        guard canStart(.quiet), target.isFinite, target != x else { return }
        let path = Walk(from: x, to: target)
        facesLeft = path.facesLeft
        clampPosition()
        guard !path.advance(from: x, by: 0, within: horizontal).arrived else { return }
        state = .acting(.stroll(path, loafFor: seconds))
    }

    mutating func pickUp(atX cursorX: Double, y cursorY: Double) {
        guard canStart(.pickup) else { return }
        // Если перехватили на лету, всё ещё ждём первого приземления.
        if case .sleeping = state { wokeOnPickup = true }
        meal = nil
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
            if movement.arrived {
                // Новые границы экрана могли сократить путь. Оставляем миску у лап.
                meal?.target = x
                finishStep()
            }
        case .falling(var fall):
            let movement = fall.advance(from: y, by: seconds, floor: vertical.lowerBound)
            y = movement.y
            state = movement.landed ? .landing : .falling(fall)
        default:
            break
        }
    }

    enum Effect {
        case finishedMeal(Portion)
        case upset
    }

    @discardableResult
    mutating func animationFinished(_ completed: PetCommand.Animation, sleeping: Bool = false)
        -> Effect?
    {
        guard completed == animation else { return nil }
        switch state {
        case .curlingUp: state = .sleeping
        case .wakingUp: state = sleeping ? .sitting : .acting(.wakeUp)
        case .landing:
            defer { wokeOnPickup = false }
            if wokeOnPickup && sleeping {
                state = .acting(Activity(.quiet, .wake(.sulk)))
                return .upset
            }
            state = .sitting
        case .acting(let activity):
            switch activity.step {
            case .walk, .loaf: break
            case .eat:
                guard let portion = meal?.portion else { return nil }
                meal = nil
                brain?.reset(after: .meal)
                finishStep()
                return .finishedMeal(portion)
            case .transition(from: .walk, to: .sit) where sleeping:
                // Пока шли, пришло время сна. Из посадки сразу сворачиваемся клубком.
                state = .sitting
            default: finishStep()
            }
        default: break
        }
        return nil
    }

    mutating func hintAtLunch() -> Bool {
        guard isAtEmptyBowl, case .sitting = state else { return false }
        state = .acting(Activity(.quiet, .idleClip(Self.lunchHintClip)))
        return true
    }

    mutating func idlePauseFinished(
        sleep: SleepCycle, localHour: Int, lunch: Bool = false,
        using rng: inout some RandomNumberGenerator
    ) {
        if case .loaf = step {
            finishStep()
            return
        }
        guard canStart(.quiet), !lunch || isWaitingForLunch else { return }
        if !isWaitingForLunch,
            let plan = brain?.choose(
                from: x, facingLeft: left, facingRight: right, needs: sleep.needs, mood: sleep.mood,
                localHour: localHour, using: &rng)
        {
            walk(to: plan.target, loafFor: plan.loafFor)
        } else {
            // У миски голодный взгляд — часть редкой просьбы, а не каждого цикла.
            let mood = isWaitingForLunch && sleep.mood == .hungry ? Mood.content : sleep.mood
            state = .acting(Activity(.quiet, .idleClip(idle.nextClip(for: mood))))
        }
    }
}
