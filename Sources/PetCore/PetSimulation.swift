/// События оболочки в координатах сцены. Длительности указаны в секундах.
public enum WorldEvent: Equatable, Sendable {
    case place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double)
    case start(walkingTo: Double?)
    case manualWalk(BehaviorSnapshot.Candidate)
    case feed
    case pet
    case pickUp(x: Double, y: Double)
    case drag(x: Double, y: Double)
    case release
    case frame(delta: Double)
    case animationFinished(PetCommand.Animation)
    case idlePauseFinished(localHour: Int)
    case systemWake
    case autosave
    case status
    case suspend
    case resume
}

/// Оболочка применяет команды по порядку. Без новой команды прежний режим тиков сохраняется.
public enum PetCommand: Equatable, Sendable {
    public enum Pose: String, Sendable {
        case sit, loaf, sleep, walk, held, fall
    }

    public enum Animation: Equatable, Sendable {
        case pose(Pose)
        case eat
        case transition(from: Pose, to: Pose)
        case idleClip(String)
    }

    public enum Tick: Equatable, Sendable {
        case frame
        case after(Double)
        case none
    }

    public struct Bowl: Equatable, Sendable {
        public let x, y: Double
        public let facesLeft: Bool
    }

    case position(x: Double, y: Double, facesLeft: Bool)
    case bowl(Bowl?)
    case play(Animation)
    case schedule(Tick)
}

/// Объединяет движение и потребности. Системные часы и генератор остаются в оболочке.
public struct PetSimulation {
    private static let offlineLimit = 6.0 * 3600
    private static let pettingLimit = 4
    private static let pettingBreak = 15.0
    private var consecutivePets = 0
    private var timeSincePet = 0.0
    private var motion: PetMotion
    public private(set) var isSuspended = false
    private var hasStarted = false
    public var canFeed: Bool { hasStarted && !isSuspended && motion.canFeed }
    public var canPet: Bool { hasStarted && !isSuspended && motion.canPet }
    public private(set) var sleep: SleepCycle

    private var manualWalkBlocker: BehaviorSnapshot.Blocker? {
        guard hasStarted else { return .inactive }
        guard !isSuspended else { return .hidden }
        guard !sleep.isSleeping else { return .asleep }
        return motion.manualWalkBlocker
    }

    // У скрытого кота показываем ту же позу, что и при возобновлении симуляции.
    private var visibleMotion: PetMotion {
        var visible = motion
        if isSuspended { visible.syncSleep(sleep.isSleeping, immediately: true) }
        return visible
    }

    public func behavior(localHour: Int) -> BehaviorSnapshot {
        let visible = visibleMotion
        return BehaviorSnapshot(
            occupation: visible.occupation, animation: visible.animation,
            scores: visible.brain?.scores(
                needs: sleep.needs, mood: sleep.mood, localHour: localHour),
            lastDecision: visible.brain?.lastDecision, blocker: manualWalkBlocker)
    }

    public var isNapping: Bool {
        sleep.isSleeping && visibleMotion.animation == .pose(.sleep)
    }

    public init(
        facesLeft: Bool = false, sleep: SleepCycle = SleepCycle(), offlineFor seconds: Double = 0
    ) {
        motion = PetMotion(facesLeft: facesLeft)
        self.sleep = sleep
        advanceNeeds(elapsed: seconds, offline: seconds)
    }

    /// Офлайн — часть общего интервала. Время работы Mac учитываем полностью.
    private mutating func advanceNeeds(elapsed: Double, offline: Double) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        let absence = offline.isFinite ? min(elapsed, max(0, offline)) : 0
        sleep.advance(by: (elapsed - absence) + min(absence, Self.offlineLimit))
    }

    private var position: PetCommand {
        .position(x: motion.x, y: motion.y, facesLeft: motion.facesLeft)
    }

    /// elapsed — время с предыдущего события, в том числе systemSleep секунд сна Mac.
    /// Только кадры двигают кота, по отдельной дельте SpriteKit.
    public mutating func handle(
        _ event: WorldEvent, elapsed: Double, systemSleep: Double = 0,
        using rng: inout some RandomNumberGenerator
    ) -> [PetCommand] {
        let crossedPhase = elapsed.isFinite && elapsed >= sleep.timeUntilTransition
        // Пока кот скрыт или Mac спит, вся дремота может пройти без смены позы.
        if crossedPhase && !sleep.isSleeping { motion.resetBrainForSleep() }
        advanceNeeds(elapsed: elapsed, offline: systemSleep)
        if consecutivePets > 0, elapsed.isFinite, elapsed > 0 {
            timeSincePet += elapsed
            if timeSincePet >= Self.pettingBreak { consecutivePets = 0 }
        }
        let previousPosition = position
        let previousBowl = motion.bowl
        let previousAnimation = motion.animation
        let wasStarted = hasStarted
        var timerFired = false
        switch event {
        case .autosave, .status, .systemWake:
            break
        case .suspend:
            guard !isSuspended else { return [] }
            isSuspended = true
            return [.schedule(.none)]
        case .resume:
            guard isSuspended else { return [] }
            isSuspended = false
        case .place(let left, let right, let vertical, let center):
            motion.place(facingLeft: left, facingRight: right, vertical: vertical, center: center)
        case .animationFinished(let animation):
            // Завершение уже проигранного клипа может прийти во время скрытия.
            if animation == .eat && previousAnimation == .eat { sleep.finishMeal() }
            motion.animationFinished(animation, sleeping: sleep.isSleeping)
        case _ where isSuspended:
            return []
        case .start(let target):
            hasStarted = true
            motion.start(walkingTo: target)
        case .manualWalk(let candidate):
            if manualWalkBlocker == nil { motion.manualWalk(candidate, using: &rng) }
        case .feed:
            guard hasStarted else { return [] }
            motion.feed()
        case .pet:
            let tooMuch = consecutivePets >= Self.pettingLimit
            guard hasStarted, motion.pet(tooMuch: tooMuch) else { return [] }
            timeSincePet = 0
            if !tooMuch { consecutivePets += 1 }
            sleep.pet(tooMuch: tooMuch)
        case .pickUp(let x, let y):
            motion.pickUp(atX: x, y: y)
        case .drag(let x, let y):
            motion.drag(toX: x, y: y)
        case .release:
            motion.release()
        case .frame(let delta):
            guard delta.isFinite, delta > 0 else { return [] }
            motion.advance(by: delta)
        case .idlePauseFinished(let hour):
            timerFired = true
            if !sleep.isSleeping && !crossedPhase {
                motion.idlePauseFinished(sleep: sleep, localHour: hour, using: &rng)
            }
        }

        if hasStarted && !isSuspended {
            motion.syncSleep(
                sleep.isSleeping,
                immediately: !wasStarted || event == .resume || event == .systemWake)
        }
        var commands: [PetCommand] = []
        if position != previousPosition { commands.append(position) }
        if motion.bowl != previousBowl { commands.append(.bowl(motion.bowl)) }
        let changed = hasStarted != wasStarted || motion.animation != previousAnimation
        if changed { commands.append(.play(motion.animation)) }
        // За паузу могли смениться несколько фаз и поза осталась прежней.
        // Таймер Dispatch не отсчитывает сон Mac, поэтому после пробуждения сверяем срок.
        let resting: Bool
        switch motion.animation {
        case .pose(.sit), .pose(.sleep), .pose(.loaf): resting = true
        default: resting = false
        }
        let refresh =
            resting && hasStarted && (crossedPhase || event == .systemWake || timerFired)
        if !isSuspended && (changed || event == .resume || refresh) {
            let tick = motion.nextTick(untilPhaseChange: sleep.timeUntilTransition, using: &rng)
            commands.append(.schedule(tick))
        }
        return commands
    }
}
