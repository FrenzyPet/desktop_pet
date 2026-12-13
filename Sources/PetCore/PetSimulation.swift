/// События оболочки в координатах сцены. Длительности указаны в секундах.
public enum WorldEvent: Equatable, Sendable {
    case place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double)
    case start(walkingTo: Double?)
    case feed
    case pet
    case pickUp(x: Double, y: Double)
    case drag(x: Double, y: Double)
    case release
    case frame(delta: Double)
    case animationFinished(PetCommand.Animation)
    case idlePauseFinished
    case autosave
    case status
    case suspend
    case resume
}

/// Оболочка применяет команды по порядку. Без новой команды прежний режим тиков сохраняется.
public enum PetCommand: Equatable, Sendable {
    public enum Pose: String, Sendable {
        case sit, walk, held, fall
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
        advanceNeeds(elapsed: elapsed, offline: systemSleep)
        if consecutivePets > 0, elapsed.isFinite, elapsed > 0 {
            timeSincePet += elapsed
            if timeSincePet >= Self.pettingBreak { consecutivePets = 0 }
        }
        let previousPosition = position
        let previousBowl = motion.bowl
        let previousAnimation = motion.animation
        let wasStarted = hasStarted
        switch event {
        case .autosave, .status:
            // Потребности уже обновлены. Движение и расписание тиков не меняем.
            return []
        case .suspend:
            guard !isSuspended else { return [] }
            isSuspended = true
            return [.schedule(.none)]
        case .resume:
            guard isSuspended else { return [] }
            isSuspended = false
            return [.schedule(motion.nextTick(using: &rng))]
        case .place(let left, let right, let vertical, let center):
            motion.place(facingLeft: left, facingRight: right, vertical: vertical, center: center)
        case .animationFinished(let animation):
            // Завершение уже проигранного клипа может прийти во время скрытия.
            if animation == .eat && previousAnimation == .eat { sleep.finishMeal() }
            motion.animationFinished(animation)
        case _ where isSuspended:
            return []
        case .start(let target):
            hasStarted = true
            motion.start(walkingTo: target)
        case .feed:
            guard hasStarted else { return [] }
            motion.feed()
        case .pet:
            guard canPet else { return [] }
            timeSincePet = 0
            let tooMuch = consecutivePets >= Self.pettingLimit
            if tooMuch {
                motion.walkAway()
            } else {
                consecutivePets += 1
                motion.purr()
            }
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
        case .idlePauseFinished:
            motion.idlePauseFinished(using: &rng)
        }

        var commands: [PetCommand] = []
        if position != previousPosition { commands.append(position) }
        if motion.bowl != previousBowl { commands.append(.bowl(motion.bowl)) }
        if hasStarted != wasStarted || motion.animation != previousAnimation {
            commands.append(.play(motion.animation))
            if !isSuspended { commands.append(.schedule(motion.nextTick(using: &rng))) }
        }
        return commands
    }
}
