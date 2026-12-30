/// Положения лап за физическими краями экрана. nil означает, что край занят.
public struct HidingSpots: Equatable, Sendable {
    let left, right: Double?

    public init(left: Double? = nil, right: Double? = nil) {
        self.left = left
        self.right = right
    }

    func target(facingLeft: Bool) -> Double? { facingLeft ? left : right }
}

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
    private(set) var size = PetSize.regular
    private var hiding = HidingSpots()
    private var ball = BallState.stashed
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

    private var isHiding: Bool {
        guard case .acting(let activity) = state else { return false }
        return activity.isHiding
    }

    var hasHidingSpot: Bool {
        walkSpace != nil && (hiding.left != nil || hiding.right != nil)
    }

    /// visible — та часть seconds, когда кот был на виду, без скрытия и сна Mac.
    mutating func advanceMemory(by seconds: Double, visible: Double) {
        brain?.advance(by: seconds)
        shelter?.advance(by: seconds)
        // После ответного моргания или показа продолжаем только остаток видимого отдыха.
        if case .acting(var activity) = state, case .loaf(let remaining) = activity.step,
            visible.isFinite, visible > 0
        {
            activity.step = .loaf(seconds: max(0, remaining - visible))
            state = .acting(activity)
        }
    }

    private var shelter: Hiding? {
        get {
            guard case .hide(let shelter) = step else { return nil }
            return shelter
        }
        set {
            guard case .acting(var activity) = state, let newValue else { return }
            activity.step = .hide(newValue)
            state = .acting(activity)
        }
    }

    var watchesCursor: Bool { shelter?.watchesCursor == true }
    var isDucking: Bool { shelter?.isDucking == true }
    var inShelter: Bool { shelter != nil }

    /// Короткие вставки скрывают взгляд, но не заканчивают отдых на месте.
    var restingPose: PetCommand.Pose? {
        if case .sitting = state { return .sit }
        switch step {
        case .idleClip, .sage(.slowBlink), .glance: return .sit
        case .loaf, .loafBlink, .loafGlance: return .loaf
        default: return nil
        }
    }

    mutating func moveCursor(inset: Double, height: Double) {
        guard let temperament = brain?.temperament else { return }
        shelter?.moveCursor(inset: inset, height: height, radius: temperament.peekRadius)
    }

    var occupation: BehaviorSnapshot.Occupation {
        if isHiding { return .hiding }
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
            case .play: return activity.isZoomies ? .zoomies : .play
            case .hunt: return .hunt
            case .quiet:
                if activity.isSage { return .sage }
                if case .wake = activity.step { return .waking }
                if case .habit = activity.step { return .habit }
                if case .idleClip = activity.step { return .idle }
                if case .lookAround = activity.step { return .idle }
                return .stroll
            }
        }
    }

    private var walkSpace: WalkSpace? {
        WalkSpace(from: x, left: left, right: right)
    }

    var manualActivityBlocker: BehaviorSnapshot.Blocker? {
        guard placed else { return .inactive }
        guard brain != nil else { return .scripted }
        guard !isWaitingForLunch, canStart(.quiet) else { return .busy }
        return walkSpace == nil ? .noRoom : nil
    }

    private var nearestStash: Double? {
        let leftDistance = hiding.left.map { x - $0 } ?? .infinity
        let rightDistance = hiding.right.map { $0 - x } ?? .infinity
        let goLeft = leftDistance == rightDistance ? facesLeft : leftDistance < rightDistance
        return hiding.target(facingLeft: goLeft)
    }

    var soloPlay: SoloPlay? {
        SoloPlay(ball: ball, stash: nearestStash, from: x, left: left, right: right, size: size)
    }

    mutating func observeBall(_ sample: BallState) {
        ball = sample
        guard case .acting(let activity) = state, activity.isBallGame else { return }
        if case .ball(.track) = activity.step {
            if sample != .held { state = .sitting }
        } else if sample == .held || (sample == .stashed) != activity.seekingBall {
            // Из-за края сначала выходим шагом, даже если игрушку взяли прямо из зубов.
            comeBack()
        }
    }

    mutating func joinBallGame(thrown: Bool) {
        guard brain != nil, !isWaitingForLunch, horizontal.contains(x) else { return }
        let pose: PetCommand.Pose
        if thrown, case .acting(let activity) = state, activity.priority == .quiet,
            case .transition(let from, to: .sit) = activity.step
        {
            // Бросили до конца посадки. Меняем продолжение, сохраняя текущий клип.
            pose = from
        } else {
            guard canStart(.play) else { return }
            if case .wake = step { return }
            pose = carePose
        }
        if thrown {
            guard case .moving = ball else { return }
            state = .acting(.chaseThrow(from: pose))
            if pose == .sit { faceBall() }
        } else {
            guard ball == .held else { return }
            if pose != .sit {
                state = .acting(Activity(.quiet, .transition(from: pose, to: .sit)))
                return
            }
            state = .acting(Activity(.play, .ball(.track)))
        }
        brain?.joinBallGame()
    }

    private mutating func faceBall() {
        guard let ballX = ball.x else { return }
        facesLeft = ballX < x
        clampPosition()
    }

    var ballAction: PetCommand.Ball? {
        guard case .ball(let step) = step else { return nil }
        return step.action(at: x, facesLeft: facesLeft, left: left, right: right, size: size)
    }

    var isFetching: Bool {
        guard case .acting(let activity) = state else { return false }
        return activity.isFetching
    }

    mutating func interruptCarry(fetching: Bool) -> PetCommand? {
        guard let ballX = ball.x else { return nil }
        // Мячик хозяина оставляем на полу даже там, где тесно для самостоятельной игры.
        if fetching { return .ball(.drop) }
        // Если за упавшим мячиком не встать для следующей игры, оставляем его в тайнике.
        if SoloPlay(
            ball: .resting(x: ballX), stash: nil, from: x, left: left, right: right, size: size)
            != nil
        {
            return .ball(.drop)
        }
        ball = .stashed
        return .ball(nil)
    }

    var hasRoomToRun: Bool { walkSpace?.runTarget != nil }

    /// Садимся со своей стороны от курсора. Если он уже рядом, остаёмся на месте.
    private func seat(near cursor: Double?) -> Double? {
        guard let cursor, cursor.isFinite else { return nil }
        let gap = 96.0
        let delta = cursor - x
        if abs(delta) >= gap + 24 {
            let target = delta > 0 ? cursor - gap : cursor + gap
            let bounds = delta > 0 ? right : left
            return min(max(target, bounds.lowerBound), bounds.upperBound)
        }
        // Если курсор прямо над котом, освобождаем место с той стороны, где есть пол.
        if abs(delta) < 80 {
            if delta >= 0, left.contains(cursor - gap) { return cursor - gap }
            if right.contains(cursor + gap) { return cursor + gap }
            if left.contains(cursor - gap) { return cursor - gap }
        }
        return x
    }

    private mutating func approach(_ target: Double?) -> Walk? {
        guard let target, target != x else { return nil }
        facesLeft = target < x
        clampPosition()
        return target == x ? nil : Walk(from: x, to: target)
    }

    mutating func startActivity(
        _ candidate: BehaviorSnapshot.Candidate, manual: Bool, invite: Bool = false,
        cursorX: Double? = nil,
        using rng: inout some RandomNumberGenerator
    ) {
        switch candidate {
        case .sage(let scene):
            let path = scene.approachesCursor ? approach(seat(near: cursorX)) : nil
            brain?.beginSage(scene, manual: manual)
            state = .acting(.sage(scene, path: path))
        case .habit(let gesture):
            brain?.beginDaytimeActivity(candidate, manual: manual)
            state = .acting(Activity(.quiet, .habit(gesture)))
        case .ball(let game):
            guard let plan = soloPlay else { return }
            brain?.beginDaytimeActivity(candidate, manual: manual)
            facesLeft = plan.approach == x ? plan.facesLeft : plan.approach < x
            clampPosition()
            state = .acting(plan.activity(game, from: x, invite: manual || invite))
        case .zoomies:
            guard let target = walkSpace?.runTarget else { return }
            brain?.beginDaytimeActivity(candidate, manual: manual)
            facesLeft = target < x
            clampPosition()
            state = .acting(.zoomies(from: x, to: target))
        case .hide:
            hide(reason: nil, using: &rng)
        case .walk, .settle:
            guard let space = walkSpace,
                let plan = brain?.manualWalk(candidate, in: space, using: &rng)
            else { return }
            walk(to: plan.target, loafFor: plan.loafFor)
        }
    }

    /// При развороте у края точка опоры сдвигается, чтобы хвост остался на экране.
    func pounce(toward cursorX: Double) -> Pounce? {
        let bounds = cursorX < x ? left : right
        let start = min(max(x, bounds.lowerBound), bounds.upperBound)
        return Pounce(
            from: start, cursorX: cursorX, bounds: bounds, roomAbove: vertical.upperBound - y,
            size: size)
    }

    mutating func hunt(from pose: PetCommand.Pose, cursorX: Double, direction: CursorAttention.Dart)
    {
        guard canStart(.hunt), let jump = pounce(toward: cursorX),
            brain?.beginHunt() == true
        else { return }
        facesLeft = cursorX < x
        x = jump.start
        state = .acting(.hunt(from: pose, direction: direction, jump: jump))
    }

    mutating func glance() {
        let response: Activity
        let sitting: Bool
        switch state {
        case .sitting:
            response = Activity(.quiet, .glance, sage: true)
            sitting = true
        case .acting(let activity):
            guard case .loaf = activity.step else { return }
            response = activity.inserting(.loafGlance)
            sitting = false
        default: return
        }
        guard brain?.beginGlance(replacingDecision: sitting) == true else { return }
        state = .acting(response)
    }

    mutating func visitAfterGlance(
        cursorX: Double, localHour: Int, userIdle: Double, untilPhaseChange: Double,
        using rng: inout some RandomNumberGenerator
    ) {
        // Если курсор прямо над котом, ради короткого взгляда не отходим в сторону.
        guard let target = seat(near: cursorX),
            abs(target - cursorX) < abs(x - cursorX),
            brain?.visitAfterGlance(
                distance: abs(target - x), localHour: localHour, userIdle: userIdle,
                untilPhaseChange: untilPhaseChange, using: &rng) == true
        else { return }
        state = .acting(.sage(.observe, path: approach(target)))
    }

    /// Медленно моргает только кот, у которого всё в порядке.
    mutating func hover(mood: Mood) {
        guard mood != .aloof, mood != .hungry else { return }
        let response: Activity
        switch state {
        case .sitting:
            response = .sage(.slowBlink)
        case .acting(let activity):
            switch activity.step {
            case .loaf:
                response = activity.inserting(.loafBlink)
            case .loafGlance:
                guard let rest = activity.next else { return }
                response = rest.inserting(.loafBlink)
            case .sage(.contemplate):
                response = Activity(
                    .quiet, .loafBlink, then: [.transition(from: .loaf, to: .sit)], sage: true)
            // Просьбу закрывают только еда, ласка или конец взгляда.
            case .idleClip, .glance, .sage(.longLook), .sage(.observe):
                response = .sage(.slowBlink)
            default: return
            }
        default: return
        }
        guard brain?.beginBlink() == true else { return }
        state = .acting(response)
    }

    /// Когда печать закончилась в пути, садимся там, куда успели дойти.
    mutating func endCompanyApproach() {
        guard case .acting(let activity) = state, activity.approachesForCompany else { return }
        switch activity.step {
        case .walk, .transition(from: .walk, to: .sit):
            state = .acting(Activity(.quiet, .transition(from: .walk, to: .sit), sage: true))
        default: break
        }
    }

    private mutating func finishStep() {
        guard case .acting(let activity) = state else { return }
        state = activity.next.map(State.acting) ?? .sitting
        if case .ball(.carry) = step {
            turnAtEdge()
        } else if case .ball(.fetch(let cursorX, _)) = step {
            let target = fetchTarget(for: cursorX)
            facesLeft = target.x == x ? target.facesLeft : target.x < x
            clampPosition()
        } else if case .ball(.spring) = step {
            // За время посадки мячик мог отскочить за спину.
            faceBall()
        } else if case .ball(.ready) = step, case .resting(let ballX) = ball {
            facesLeft = ballX < x
        } else if case .ball(.caught) = activity.step {
            state = .acting(Activity(.quiet, .habit(.wash)))
        }
        // Прогулку могут прервать до того, как Сенека действительно уляжется.
        if case .loaf = step { brain?.reset(after: .settled) }
        if case .sage(.contemplate) = step { brain?.reset(after: .settled) }
        if case .sage(.slowBlink) = step { _ = brain?.beginBlink() }
    }

    mutating func sleepPhaseChanged(wasSleeping: Bool) {
        wokeOnPickup = false
        if !wasSleeping { brain?.reset(after: nil) }
    }

    /// При запуске и после паузы сразу показываем актуальную позу.
    /// Пропущенное пробуждение не доигрываем. Еда, перенос и прогулка сохраняются.
    mutating func syncRoutine(sleeping: Bool, lunch: Bool, immediately: Bool) {
        if immediately || sleeping || lunch {
            switch step {
            case .glance, .loafGlance: finishStep()
            default: break
            }
        }
        if immediately || sleeping || lunch, case .acting(let activity) = state {
            if activity.priority == .hunt {
                state = .sitting
                y = vertical.lowerBound
            }
            if activity.isHiding || activity.isBallGame {
                if immediately {
                    state = .sitting
                    clampPosition()
                } else {
                    comeBack()
                }
            }
            if case .habit = activity.step { state = .sitting }
            if activity.isZoomies { state = .sitting }
            if activity.isSage {
                if immediately {
                    state = .sitting
                } else if carePose == .loaf {
                    state = .acting(
                        Activity(.quiet, .transition(from: .loaf, to: .sit), sage: true))
                } else if case .walk = activity.step {
                    state = .acting(
                        Activity(.quiet, .transition(from: .walk, to: .sit), sage: true))
                } else if case .sage = activity.step {
                    state = .sitting
                }
            }
        }
        if immediately && animation.isLunchHint { state = .sitting }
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
            case .walk, .pounce, .ball(.carry), .ball(.chase), .ball(.pursue), .ball(.awaitLanding),
                .ball(.fetch):
                .frame
            case .ball(.track): .after(untilPhaseChange)
            case .loaf(let seconds): .after(min(untilPhaseChange, seconds))
            case .sage, .loafBlink, .glance, .loafGlance: .after(untilPhaseChange)
            case .hide(let shelter): .after(shelter.delay(untilPhaseChange: untilPhaseChange))
            default: .none
            }
        case .held, .landing, .curlingUp, .wakingUp: .none
        }
    }

    private var horizontal: ClosedRange<Double> { facesLeft ? left : right }

    private var carePose: PetCommand.Pose {
        switch step {
        case .hunt(.listenLoaf), .hunt(.listenLoafBack), .hunt(.stalkLoaf), .sage(.contemplate),
            .loafBlink, .loafGlance:
            return .loaf
        default: break
        }
        if animation == .pose(.trackBall) { return .sit }
        if animation == .pose(.run) || animation == .pose(.chase) || animation == .pose(.fetch) {
            return .walk
        }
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

    mutating func pet(
        tooMuch: Bool, allowHiding: Bool, using rng: inout some RandomNumberGenerator
    ) -> Bool {
        guard canPet else { return false }
        brain?.reset()
        if tooMuch {
            meal = nil
            if brain?.warnAboutPetting() == true, allowHiding, hasHidingSpot {
                hide(reason: .overstimulated, using: &rng)
            } else {
                walkAway()
            }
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

    private mutating func hide(
        reason: BehaviorSnapshot.HidingReason?, using rng: inout some RandomNumberGenerator
    ) {
        guard hasHidingSpot else { return }
        guard let target = nearestStash,
            let shelter = brain?.hide(reason: reason, using: &rng)
        else { return }
        facesLeft = target < x
        clampPosition()
        let priority: Activity.Priority = reason == .overstimulated ? .petting : .play
        state = .acting(
            .hide(Walk(from: x, to: target), at: shelter, from: carePose, priority: priority))
    }

    /// При развороте сохраняем видимую ширину кадра. Точка опоры у спрайта не по центру.
    private mutating func turnAtEdge() {
        let shift = right.lowerBound - left.lowerBound
        x += facesLeft ? shift : -shift
        facesLeft.toggle()
    }

    private mutating func comeBack(portion: Portion? = nil) {
        let wasWalking = animation == .pose(.walk) || animation == .pose(.fetch)
        if horizontal.contains(x) {
            if let step, case .transition(_, to: .sit) = step {
                // Мячик снова в руке или убран. Заканчиваем посадку без погони.
                state = .acting(Activity(.quiet, step))
                return
            }
            state =
                wasWalking
                ? .acting(Activity(.quiet, .transition(from: .walk, to: .sit))) : .sitting
            return
        }
        if case .acting(let activity) = state, activity.isHiding || activity.seekingBall {
            turnAtEdge()
        }
        let target = targetFromEdge(distance: portion == nil ? 96 : 120)
        let path = Walk(from: x, to: target)
        if let portion {
            meal = (target, portion)
            state = .acting(.care(.meal(path), from: carePose))
        } else if wasWalking {
            state = .acting(
                Activity(.quiet, .walk(path), then: [.transition(from: .walk, to: .sit)]))
        } else {
            state = .acting(.stroll(path))
        }
    }

    private func targetFromEdge(distance: Double) -> Double {
        facesLeft
            ? max(horizontal.lowerBound, horizontal.upperBound - distance)
            : min(horizontal.upperBound, horizontal.lowerBound + distance)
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
        if !horizontal.contains(x) {
            comeBack(portion: portion)
            return
        }
        let target = bowl?.x ?? turnAndTarget(distance: 120)
        meal = (target, portion)
        let path = target == x ? nil : Walk(from: x, to: target)
        state = .acting(.care(.meal(path), from: carePose))
    }

    /// Оболочка рассчитывает допустимые координаты лап для обоих направлений.
    mutating func place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double, hiding: HidingSpots = .init(),
        size: PetSize = .regular
    ) {
        let resizing = self.size != size
        self.size = size
        let sameBounds =
            placed && left == facingLeft && right == facingRight && self.hiding == hiding
        // В погоне следующий кадр пересчитает цель с учётом нового размера.
        // Если мячик уже пойман, он остаётся в зубах или под лапой.
        // Перенос Dock по-прежнему прерывает игру.
        let keepGame =
            switch (step, ballAction) {
            case (.ball(.chase), _), (.ball(.pursue), _), (.ball(.awaitLanding), _),
                (_, .carry), (_, .place):
                resizing
            default: false
            }
        if case .acting(let activity) = state,
            activity.priority == .hunt || activity.isBallGame && !keepGame
        {
            if sameBounds && self.vertical == vertical { return }
            state = .sitting
            clampPosition()
        }
        let leavingStash = keepGame && !horizontal.contains(x)
        let oldTarget = self.hiding.target(facingLeft: facesLeft)
        self.hiding = hiding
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
        // Смена Space с теми же границами не должна сдвинуть кота на обратном пути.
        if leavingStash || sameBounds && !horizontal.contains(x) { return }
        if resizing, case .ball(.lower(let cursorX?)) = step {
            // У края после смены размера лапа может дотянуться ближе к исходной цели.
            let target = fetchTarget(for: cursorX)
            x = target.x
            facesLeft = target.facesLeft
        }
        if isHiding {
            if hasHidingSpot, let target = hiding.target(facingLeft: facesLeft) {
                if x == oldTarget {
                    x = target
                } else {
                    x = min(
                        max(x, min(target, horizontal.lowerBound)),
                        max(target, horizontal.upperBound))
                }
                return
            }
            // Dock занял наше укрытие или рабочая область стала слишком узкой.
            state = .sitting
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

    mutating func firstMeeting() {
        start(walkingTo: nil)
        guard placed else { return }
        guard hasHidingSpot, let edge = nearestStash else {
            state = .acting(Activity(.quiet, .lookAround))
            return
        }
        // Как при выходе из укрытия, но первый кадр уже на ходу.
        facesLeft = edge < x
        x = edge
        turnAtEdge()
        state = .acting(.entrance(Walk(from: x, to: targetFromEdge(distance: 96))))
    }

    mutating func walk(to target: Double, loafFor seconds: Double? = nil) {
        guard canStart(.quiet), target.isFinite, target != x else { return }
        let path = Walk(from: x, to: target)
        facesLeft = path.facesLeft
        clampPosition()
        guard !path.advance(from: x, by: 0, within: horizontal).arrived else { return }
        state = .acting(.stroll(path, loafFor: seconds))
    }

    mutating func pickUp(atX cursorX: Double, y cursorY: Double, lift: Double = 0) {
        guard canStart(.pickup) else { return }
        // Если перехватили на лету, всё ещё ждём первого приземления.
        if case .sleeping = state { wokeOnPickup = true }
        meal = nil
        brain?.reset()
        // При смене клипа подъём кадра исчезнет. Переносим его в координату лап до захвата.
        if lift.isFinite, lift > 0 { y += lift }
        clampPosition()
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

    mutating func advance(by seconds: Double, cursorX: Double? = nil) {
        switch state {
        case .acting(var activity):
            if case .pounce(var jump) = activity.step {
                let movement = jump.advance(by: seconds)
                x = movement.x
                y = vertical.lowerBound + movement.lift
                if movement.landed {
                    finishStep()
                } else {
                    activity.step = .pounce(jump)
                    state = .acting(activity)
                }
                return
            }
            let movement: (x: Double, arrived: Bool)
            switch activity.step {
            case .walk(let walk):
                if activity.isHiding || activity.seekingBall,
                    let target = hiding.target(facingLeft: facesLeft)
                {
                    movement = walk.advance(from: x, by: seconds, toward: target)
                } else {
                    movement = walk.advance(from: x, by: seconds, within: horizontal)
                }
            case .ball(.carry(let walk)):
                movement = walk.advance(from: x, by: seconds, within: horizontal)
            case .ball(.fetch):
                returnBall(by: seconds, cursorX: cursorX, activity: activity)
                return
            case .ball(.pursue), .ball(.awaitLanding):
                pursueBall(by: seconds, activity: activity)
                return
            case .ball(.chase(let running)):
                // Цель пересчитываем по настоящему положению мячика после отскоков.
                guard let ballX = ball.x else { return }
                let target = ballX + (facesLeft ? size.ballReach : -size.ballReach)
                let end = min(max(target, horizontal.lowerBound), horizontal.upperBound)
                movement = Walk(from: x, to: end, running: running).advance(
                    from: x, by: seconds, toward: end)
            default: return
            }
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

    /// С каждой стороны курсора учитываем место для хвоста. При равной точности
    /// выбираем короткий путь, даже если перед укладкой придётся развернуться.
    private func fetchTarget(for cursorX: Double, turned: Bool = false)
        -> (x: Double, facesLeft: Bool, dropX: Double)
    {
        let reach = size.ballReach
        let dropLeft = min(max(cursorX, left.lowerBound - reach), left.upperBound - reach)
        let dropRight = min(max(cursorX, right.lowerBound + reach), right.upperBound + reach)
        let leftError = abs(dropLeft - cursorX)
        let rightError = abs(dropRight - cursorX)
        var preferLeft = cursorX < x
        if turned && abs(cursorX - x) < reach {
            // Если разворот уже был, проходим чуть дальше и кладём мячик за собой.
            preferLeft = !facesLeft
        }
        if leftError < rightError || (leftError == rightError && preferLeft) {
            return (dropLeft + reach, true, dropLeft)
        }
        return (dropRight - reach, false, dropRight)
    }

    private func shouldFetch(toward cursorX: Double) -> Bool {
        guard cursorX.isFinite, let ballX = ball.x else { return false }
        let distance = abs(cursorX - ballX)
        return distance > size.ballRadius
            && abs(fetchTarget(for: cursorX).dropX - cursorX) < distance
    }

    private mutating func returnBall(by seconds: Double, cursorX: Double?, activity: Activity) {
        guard case .ball(.fetch(let lastX, var turned)) = activity.step else { return }
        // Если курсор ушёл на другой экран, доносим до последней видимой точки.
        let goal = cursorX.flatMap { $0.isFinite ? $0 : nil } ?? lastX
        let target = fetchTarget(for: goal, turned: turned)
        let path = Walk(from: x, to: target.x)
        var next = activity
        // Ограничиваем смену направления ходьбы. Поворот на месте при укладке свободен.
        if target.x != x && path.facesLeft != facesLeft {
            guard !turned else {
                next.step = .ball(.lower())
                state = .acting(next)
                return
            }
            facesLeft = path.facesLeft
            clampPosition()
            turned = true
        }
        let movement = path.advance(from: x, by: seconds, toward: target.x, speed: Walk.fetchSpeed)
        x = movement.x
        if movement.arrived {
            facesLeft = target.facesLeft
            next.step = .ball(.lower(cursorX: goal))
        } else {
            next.step = .ball(.fetch(cursorX: goal, turned: turned))
        }
        state = .acting(next)
    }

    /// После отскока мячик может пролететь над головой или оказаться за спиной.
    private mutating func pursueBall(by seconds: Double, activity: Activity) {
        guard let ballX = ball.x else { return }
        let reach = size.ballReach
        let height: Double
        if case .moving(_, let h) = ball { height = h } else { height = 0 }
        let inReach = height <= 8
        // Под пролетающим мячиком сидим на месте, пока он не опустится или не улетит дальше.
        if case .ball(.awaitLanding) = activity.step, !inReach, abs(ballX - x) <= reach + 16 {
            return
        }
        let canFaceLeft = left.contains(ballX + reach)
        let canFaceRight = right.contains(ballX - reach)
        guard canFaceLeft || canFaceRight else {
            // На очень узком экране не притягиваем мячик к лапе издалека.
            state = .sitting
            return
        }
        let catchLeft = canFaceLeft && (!canFaceRight || ballX < x)
        let target = ballX + (catchLeft ? reach : -reach)
        let path = Walk(from: x, to: target, running: true)
        let movement = path.advance(from: x, by: seconds, toward: target)
        // За близким мячиком иногда нужно забежать на другую сторону и только там развернуться.
        let catching = movement.arrived && inReach
        let waiting = movement.arrived && height > reach
        facesLeft = catching || waiting || target == x ? catchLeft : path.facesLeft
        x = movement.x
        clampPosition()
        if catching {
            finishStep()
            return
        }
        // На низком отскоке продолжаем рывок. Иначе кот садится на пару кадров перед поимкой.
        var next = activity
        next.step = waiting ? .ball(.awaitLanding) : .ball(.pursue)
        state = .acting(next)
    }

    enum Effect {
        case finishedMeal(Portion)
        case finishedGlance
        case upset
    }

    @discardableResult
    mutating func animationFinished(
        _ completed: PetCommand.Animation, sleeping: Bool = false, cursorX: Double? = nil
    )
        -> Effect?
    {
        guard completed == animation else { return nil }
        switch state {
        case .curlingUp: state = .sleeping
        case .wakingUp:
            if !sleeping { brain?.wokeUp() }
            state = sleeping ? .sitting : .acting(.wakeUp)
        case .landing:
            defer { wokeOnPickup = false }
            if wokeOnPickup && sleeping {
                state = .acting(Activity(.quiet, .wake(.sulk)))
                return .upset
            }
            state = .sitting
        case .acting(let activity):
            switch activity.step {
            case .walk, .loaf, .pounce, .ball(.chase), .ball(.carry), .ball(.track),
                .ball(.pursue), .ball(.awaitLanding), .ball(.fetch):
                break
            case .ball(.caughtThrow):
                if let cursorX, shouldFetch(toward: cursorX) {
                    state = .acting(.fetch(to: cursorX))
                } else {
                    state = .acting(
                        Activity(.quiet, .transition(from: .walk, to: .sit), then: [.habit(.wash)]))
                }
            case .hunt(.wiggle):
                finishStep()
                // Если мышь уже за спиной или пропала, прыгаем к месту первого взмаха.
                guard let cursorX, cursorX.isFinite, facesLeft ? cursorX <= x : cursorX >= x,
                    case .acting(var flight) = state
                else { break }
                guard let jump = pounce(toward: cursorX) else {
                    // Мышь приблизилась. Пропускаем полёт и замираем на месте.
                    finishStep()
                    break
                }
                flight.step = .pounce(jump)
                state = .acting(flight)
            case .hide: shelter?.finishClip()
            case .glance:
                finishStep()
                return .finishedGlance
            case .eat:
                guard let portion = meal?.portion else { return nil }
                meal = nil
                brain?.reset(after: .meal)
                finishStep()
                return .finishedMeal(portion)
            case .transition(from: .walk, to: .sit) where sleeping && !isHiding:
                // Даже ночью при первом знакомстве успеваем осмотреться перед сном.
                if case .lookAround = activity.next?.step {
                    finishStep()
                } else {
                    state = .sitting
                }
            default: finishStep()
            }
        default: break
        }
        return nil
    }

    mutating func hintAtLunch(meowEnabled: Bool, using rng: inout some RandomNumberGenerator)
        -> Bool
    {
        guard isAtEmptyBowl, case .sitting = state, let brain else { return false }
        let meow =
            meowEnabled && Double.random(in: 0..<1, using: &rng) < brain.temperament.lunchMeowChance
        state = .acting(Activity(.quiet, .idleClip(meow ? "bowlMeow" : "bowlTap")))
        return true
    }

    mutating func idlePauseFinished(
        sleep: SleepCycle, localHour: Int, lunch: Bool = false,
        cursorX: Double? = nil, userIdle: Double = .infinity, typing: Bool = false,
        quiet: Bool = false, ownerReturned: Bool = false, untilPhaseChange: Double = .infinity,
        using rng: inout some RandomNumberGenerator
    ) {
        if let shelter {
            if shelter.isOver {
                comeBack()
            } else if let temperament = brain?.temperament {
                self.shelter?.startPeekIfDue(
                    untilPhaseChange: untilPhaseChange, temperament: temperament, using: &rng)
            }
            return
        }
        if case .acting(var activity) = state, case .loaf = activity.step {
            if typing && !lunch {
                // Продлеваем отдых без смены позы и повторного подхода к курсору.
                activity.step = .loaf(seconds: Activity.companyInterval)
                state = .acting(activity)
            } else {
                finishStep()
            }
            return
        }
        guard canStart(.quiet), !lunch || isWaitingForLunch else { return }
        if typing {
            guard !lunch, let temperament = brain?.temperament,
                untilPhaseChange >= temperament.sageWindow
            else { return }
            let seat = seat(near: cursorX)
            let target = brain?.beginCompany(
                from: x, near: seat, mood: sleep.mood, untilPhaseChange: untilPhaseChange)
            state = .acting(.keepCompany(approach(target)))
            return
        }
        if ownerReturned, !lunch, let target = seat(near: cursorX),
            brain?.beginGreeting(
                distance: abs(target - x), mood: sleep.mood, untilPhaseChange: untilPhaseChange
            ) == true
        {
            state = .acting(.greet(approach(target)))
            return
        }
        // Когда просили не беспокоить, сам не прячется, не играет и не носится.
        if !isWaitingForLunch, !quiet, hasHidingSpot,
            let reason = brain?.hidingReason(
                needs: sleep.needs, mood: sleep.mood, localHour: localHour, using: &rng)
        {
            hide(reason: reason, using: &rng)
            return
        }
        let invite = (0..<(brain?.temperament.ownerAwayAfter ?? 0)).contains(userIdle)
        if !isWaitingForLunch,
            let choice = brain?.daytimeChoice(
                needs: sleep.needs, mood: sleep.mood, localHour: localHour,
                space: quiet ? nil : walkSpace, untilPhaseChange: untilPhaseChange,
                ball: quiet ? nil : soloPlay, invite: invite,
                using: &rng)
        {
            startActivity(choice, manual: false, invite: invite, using: &rng)
            return
        }
        if !isWaitingForLunch,
            let scene = brain?.sageChoice(
                needs: sleep.needs, mood: sleep.mood, localHour: localHour, userIdle: userIdle,
                distance: seat(near: cursorX).map { abs($0 - x) },
                untilPhaseChange: untilPhaseChange, using: &rng)
        {
            startActivity(.sage(scene), manual: false, cursorX: cursorX, using: &rng)
            return
        }
        if !isWaitingForLunch,
            let plan = brain?.choose(
                from: x, facingLeft: left, facingRight: right, needs: sleep.needs, mood: sleep.mood,
                localHour: localHour, using: &rng)
        {
            walk(to: plan.target, loafFor: plan.loafFor)
        } else {
            // У миски голодный взгляд — часть редкой просьбы, а не каждого цикла.
            // В режиме «Не беспокоить» не просит даже взглядом.
            let muted = (isWaitingForLunch || quiet) && sleep.mood == .hungry
            let mood = muted ? Mood.content : sleep.mood
            state = .acting(Activity(.quiet, .idleClip(idle.nextClip(for: mood))))
        }
    }
}

extension PetMotion {
    /// Так же потягивается по утрам и среди дня, но здоровается только при встрече.
    var voiceAtStepStart: PetCommand.Voice? {
        switch step {
        case .habit(.stretch) where occupation == .sage: .greeting
        case .hunt(.stalk), .hunt(.stalkLoaf): .chirp
        default: nil
        }
    }

    /// Реплика привязана к конкретному шагу. Во время прыжка, переноски мяча,
    /// молчаливой просьбы и самого сна Сенека ничего не говорит.
    var sayingMoment: Sayings.Moment? {
        // Обратный путь из тайника тоже считается прогулкой, но кот ещё за краем.
        guard placed, horizontal.contains(x), !animation.isSilentRequest else { return nil }
        let current = occupation
        var event: Saying.Event?
        switch (current, step) {
        case (.idle, _), (.meal, .eat), (.petting, .purr), (.stroll, .walk),
            (.waking, .wake(.yawn)),
            (.zoomies, .transition(.run, .sit)), (.play, .ball(.caught)):
            break
        case (.lunch, _) where animation.isLunchHint: break
        case (.sleep, _) where animation == .transition(from: .sit, to: .sleep): break
        case (.pickup, _) where animation == .transition(from: .fall, to: .sit) && !wokeOnPickup:
            break
        case (.stroll, .loaf): event = .loaf
        case (.petting, .walk): event = .overstimulated
        case (.hiding, .walk):
            switch brain?.lastDecision {
            case .hiding(.solitude): event = .solitude
            case .hiding(.overstimulated): event = .overstimulated
            case .hiding(.game), .manual(.hide): event = .game
            default: return nil
            }
        case (.waking, .wake(.sulk)): event = .disturbed
        case (.hunt, .hunt(.miss)): event = .missed
        case (.play, .ball(.invite)): event = .invited
        case (.play, .ball(.delivered)): event = .delivered
        case (.habit, .habit(let gesture)): event = Saying.Event(rawValue: gesture.rawValue)
        case (.sage, .habit(.stretch)): event = .greeting
        case (.sage, .sage(let scene)): event = Saying.Event(rawValue: scene.rawValue)
        default: return nil
        }
        return Sayings.Moment(occupation: current, event: event)
    }
}
