import Foundation

/// События оболочки в координатах сцены. Длительности указаны в секундах.
public enum WorldEvent: Equatable, Sendable {
    case place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double, hiding: HidingSpots = .init(),
        size: PetSize = .regular)
    case start(walkingTo: Double?)
    case firstMeeting
    case manualSaying
    case manualActivity(BehaviorSnapshot.Candidate)
    case feed
    case pet
    case hover
    case applicationChanged
    case ballGrabbed, ballThrown
    case cursorDart(x: Double, direction: CursorAttention.Dart = .away)
    case cursorAtEdge(inset: Double, height: Double)
    case pickUp(x: Double, y: Double, lift: Double = 0)
    case drag(x: Double, y: Double)
    case release
    case frame(delta: Double)
    case animationFinished(PetCommand.Animation)
    case idlePauseFinished
    case systemWake
    case setDayShift(DayShift)
    case setSayingFrequency(SayingFrequency)
    case autosave
    case status
    case suspend
    case resume
}

/// Оболочка применяет команды по порядку. Без новой команды прежний режим тиков сохраняется.
public enum PetCommand: Equatable, Sendable {
    public enum Pose: String, Sendable {
        case sit, loaf, sleep, walk, run, held, fall, hide, pounce, chase, trackBall, fetch
    }

    public enum Animation: Equatable, Sendable {
        case pose(Pose)
        case eat
        case transition(from: Pose, to: Pose)
        case idleClip(String)

        package var isLunchHint: Bool {
            self == .idleClip("bowlTap") || self == .idleClip("bowlMeow")
        }

        package var isSilentRequest: Bool {
            self == .idleClip("hungry_stare") || self == .idleClip("request")
        }

        /// В начале этих шагов прежнее облачко исчезает: кот молча просит,
        /// висит в руке или уходит за край.
        package var hidesSaying: Bool {
            isSilentRequest || self == .pose(.held) || self == .pose(.hide)
                || self == BallStep.search.animation
        }
    }

    public enum Voice: Sendable {
        case greeting, food, chirp
    }

    public enum Tick: Equatable, Sendable {
        case frame
        case after(Double)
        case none
    }

    public enum Ball: Equatable, Sendable {
        case carry
        case drop
        case place(x: Double)
        case hit(dx: Double, dy: Double)
    }

    public struct Bowl: Equatable, Sendable {
        public let x, y: Double
        public let facesLeft: Bool
        public let isEmpty: Bool

        init(x: Double, y: Double, facesLeft: Bool, isEmpty: Bool = false) {
            self.x = x
            self.y = y
            self.facesLeft = facesLeft
            self.isEmpty = isEmpty
        }
    }

    case position(x: Double, y: Double, facesLeft: Bool)
    case bowl(Bowl?)
    case ball(Ball?)
    case say(String)
    case play(Animation)
    case voice(Voice)
    case schedule(Tick)
}

/// Объединяет движение и потребности. Системные часы и генератор остаются в оболочке.
public struct PetSimulation {
    public static let hoverDelay = 0.35
    private static let offlineLimit = 6.0 * 3600
    private static let pettingLimit = 4
    private static let pettingBreak = 15.0
    private var consecutivePets = 0
    private var timeSincePet = 0.0
    private var lunchWait = 0.0
    package var meowEnabled: Bool
    package var trillsEnabled: Bool
    package var quietUntil: Date?
    /// Сенека не ищет внимания, но живёт по распорядку и отвечает на уход.
    public var isQuiet: Bool { quietUntil.map { localTime.date < $0 } ?? false }
    private var ownerWasAway = false
    private var typing = TypingActivity()
    public var isTyping: Bool { typing.isActive }
    private var sayings: Sayings
    public var sayingFrequency: SayingFrequency { sayings.frequency }
    private var motion: PetMotion
    public private(set) var isSuspended = false
    private var hasStarted = false
    public var canFeed: Bool { hasStarted && !isSuspended && motion.canFeed }
    public var canPet: Bool { hasStarted && !isSuspended && motion.canPet }
    public var isHeld: Bool { !isSuspended && motion.animation == .pose(.held) }
    public var watchesBall: Bool { !isSuspended && motion.animation == .pose(.trackBall) }
    public var watchesCursor: Bool { !isSuspended && motion.watchesCursor }

    public var restingPose: PetCommand.Pose? {
        guard canPet, motion.brain != nil, !sleep.isSleeping, !motion.isWaitingForLunch
        else { return nil }
        return motion.restingPose
    }

    private var canPayAttention: Bool {
        !isTyping && !isQuiet && sleep.mood != .hungry && sleep.mood != .aloof
    }

    public var attentivePose: PetCommand.Pose? {
        guard canPayAttention, case .pose = motion.animation else { return nil }
        return restingPose
    }

    public func hasRoomToPounce(toward cursorX: Double) -> Bool {
        motion.pounce(toward: cursorX) != nil
    }

    /// Между тиками проверяем пороги на копии, чтобы не слать событие на каждое движение мыши.
    public func needsAttentionRefresh(after seconds: Double, at time: LocalTime) -> Bool {
        if time.date >= nextDeadline || time.date < localTime.date || time.zone != localTime.zone {
            return true
        }
        if isQuiet, let quietUntil, time.date >= quietUntil { return true }
        var current = sleep
        current.advance(by: seconds)
        return current.mood != sleep.mood
    }

    private var canNoticeAppSwitch: Bool {
        canPayAttention && sleep.mood != .sleepy && !ownerWasAway && !expectsLunch
            && restingPose != nil
    }

    func needsCursor(for event: WorldEvent, ownerReturned: Bool = false) -> Bool {
        switch event {
        case .idlePauseFinished:
            // Без курсора Сенека не подходит понаблюдать, попросить или поздороваться.
            !isQuiet && !isWaitingForLunch && motion.animation == .pose(.sit)
                && (isTyping || ownerReturned || motion.brain?.readyToChoose == true)
        case .manualActivity(.sage(let scene)): scene.approachesCursor
        case .animationFinished(.idleClip("glance")):
            canNoticeAppSwitch && motion.animation == .idleClip("glance")
        case .animationFinished(.idleClip("wiggle")), .animationFinished(.idleClip("catchThrow")):
            true
        case .frame: motion.animation == .pose(.fetch)
        default: false
        }
    }
    public private(set) var sleep: SleepCycle

    private var manualActivityBlocker: BehaviorSnapshot.Blocker? {
        guard hasStarted else { return .inactive }
        guard !isSuspended else { return .hidden }
        guard !sleep.isSleeping else { return .asleep }
        guard !expectsLunch else { return .busy }
        return motion.manualActivityBlocker
    }

    private var lunchDay: Int? {
        guard sleep.lunch?.contains(localTime.date) == true else { return nil }
        return sleep.schedule?.day
    }

    private var pendingLunch: Range<Date>? {
        guard motion.brain != nil, sleep.lastLunchDay != sleep.schedule?.day else { return nil }
        return sleep.lunch
    }

    private var expectsLunch: Bool { pendingLunch?.contains(localTime.date) == true }

    // Перерыв ограничивает паузы в покое, но не меняет фазу сна.
    private var nextDeadline: Date {
        guard let lunch = pendingLunch else { return transition }
        if localTime.date < lunch.lowerBound { return min(transition, lunch.lowerBound) }
        if lunch.contains(localTime.date) { return min(transition, lunch.upperBound) }
        return transition
    }

    // У скрытого кота показываем ту же позу, что и при возобновлении симуляции.
    private var visibleMotion: PetMotion {
        var visible = motion
        if isSuspended {
            visible.syncRoutine(sleeping: sleep.isSleeping, lunch: expectsLunch, immediately: true)
        }
        return visible
    }

    private var sayingMoment: Sayings.Moment? {
        guard hasStarted, !isSuspended, !isTyping, !isQuiet, motion.brain != nil,
            sayingFrequency != .off, !sayings.lines.isEmpty
        else {
            return nil
        }
        return motion.sayingMoment
    }

    public var canSay: Bool { sayingMoment != nil }

    /// Часы активности `Brain` заданы для обычного режима. «Жаворонок» в 07:00 живёт
    /// как обычный кот в 09:00, поэтому переводим местный час в час его распорядка.
    /// Реплики остаются на настоящих часах.
    private func routineHour(_ localHour: Int) -> Int {
        (localHour - sleep.currentShift.rawValue / 60 + 24) % 24
    }

    public func behavior(localHour: Int) -> BehaviorSnapshot {
        let visible = visibleMotion
        let blocker = manualActivityBlocker
        // Для ленивого толчка может хватить места даже без полноценной прогулки.
        let game = blocker == nil || blocker == .noRoom ? visible.soloPlay : nil
        return BehaviorSnapshot(
            occupation: visible.occupation, animation: visible.animation,
            scores: visible.brain?.scores(
                needs: sleep.needs, mood: sleep.mood, localHour: routineHour(localHour)),
            lastDecision: visible.brain?.lastDecision,
            decisionCount: visible.brain?.decisionCount ?? 0, blocker: blocker,
            canSay: canSay, canHide: blocker == nil && visible.hasHidingSpot,
            canRun: blocker == nil && visible.hasRoomToRun,
            canPlayBall: game != nil, canChaseBall: game?.canRun == true)
    }

    public var isWaitingForLunch: Bool { !isSuspended && motion.isWaitingForLunch }

    public var isNapping: Bool {
        sleep.isSleeping && visibleMotion.animation == .pose(.sleep)
    }

    public private(set) var localTime: LocalTime
    private var transition: Date
    public var timeUntilTransition: TimeInterval { transition.timeIntervalSince(localTime.date) }

    public init(
        facesLeft: Bool = false, saved: PetState? = nil, sayings: [Saying] = [], at time: LocalTime,
        using rng: inout some RandomNumberGenerator
    ) {
        self.sayings = Sayings(lines: sayings, frequency: saved?.sayingFrequency ?? .regular)
        meowEnabled = saved?.meowEnabled ?? false
        trillsEnabled = saved?.trillsEnabled ?? false
        quietUntil = saved?.quietUntil
        motion = PetMotion(facesLeft: facesLeft)
        var cycle = saved?.sleep ?? SleepCycle()
        let absence = saved.map { time.date.timeIntervalSince($0.savedAt) } ?? 0
        let elapsed =
            absence > 0 && absence <= time.date.timeIntervalSince(.distantPast) ? absence : 0
        // Если пояс сменился в дороге, считаем отсутствие так же, как при сне Mac.
        localTime = LocalTime(
            date: time.date.addingTimeInterval(-elapsed), zone: cycle.zone ?? time.zone)
        transition = cycle.align(at: localTime, using: &rng)
        sleep = cycle
        _ = advanceNeeds(to: time, elapsed: elapsed, offline: elapsed, using: &rng)
    }

    /// Шкалы проходят только учтённое время. После долгого отсутствия или перевода
    /// часов сразу переходим в текущую фазу без проигрывания пропущенных сцен.
    private mutating func advanceNeeds(
        to time: LocalTime, elapsed: Double, offline: Double,
        using rng: inout some RandomNumberGenerator
    ) -> Bool {
        let duration = elapsed.isFinite && elapsed > 0 ? elapsed : 0
        let absence = offline.isFinite ? min(duration, max(0, offline)) : 0
        var remaining = (duration - absence) + min(absence, Self.offlineLimit)
        let wasSleeping = sleep.isSleeping
        let reachedDeadline = time.date >= transition
        while time.date >= transition && timeUntilTransition > 0 && remaining >= timeUntilTransition
        {
            let step = timeUntilTransition
            sleep.advance(by: step)
            remaining -= step
            localTime = LocalTime(date: transition, zone: localTime.zone)
            transition = sleep.align(at: localTime, using: &rng)
        }
        sleep.advance(by: remaining)
        // Между границами на обычных кадрах календарь не нужен.
        if time.zone != localTime.zone || time.date < localTime.date || time.date >= transition {
            transition = sleep.align(at: time, using: &rng)
        }
        localTime = time
        return reachedDeadline || wasSleeping != sleep.isSleeping
    }

    private var position: PetCommand {
        .position(x: motion.x, y: motion.y, facesLeft: motion.facesLeft)
    }

    /// Одно возвращение даёт одну попытку встречи. Если хозяин уже занялся котом,
    /// здороваться после ласки, игры или кормления поздно.
    private mutating func checkPresence(on event: WorldEvent, idle: @autoclosure () -> Double)
        -> (absence: Double, returned: Bool)
    {
        if ownerWasAway && (isTyping || expectsLunch) { ownerWasAway = false }
        switch event {
        case .pet, .feed, .pickUp, .ballGrabbed, .ballThrown, .cursorDart, .hover:
            ownerWasAway = false
        case .idlePauseFinished:
            guard !isSuspended, !sleep.isSleeping, !isTyping, motion.animation == .pose(.sit),
                let temperament = motion.brain?.temperament
            else { break }
            let seconds = idle()
            if expectsLunch { return (seconds, false) }
            let wasAway = ownerWasAway
            ownerWasAway = seconds.isFinite && seconds >= temperament.greetingAfter
            return (seconds, wasAway && (0..<temperament.ownerAwayAfter).contains(seconds))
        default: break
        }
        return (.infinity, false)
    }

    private mutating func startLunchHintIfDue(
        userIdle: Double, using rng: inout some RandomNumberGenerator
    ) -> Bool {
        guard !isQuiet, let lunch = pendingLunch, lunch.contains(localTime.date),
            let temperament = motion.brain?.temperament,
            lunch.upperBound.timeIntervalSince(localTime.date) >= temperament.lunchHintWindow,
            lunchWait >= temperament.lunchPatience, sleep.lunchHintRemaining == nil,
            sleep.needs.satiety <= Mood.hungryThreshold,
            (0..<temperament.ownerAwayAfter).contains(userIdle),
            motion.hintAtLunch(meowEnabled: meowEnabled, using: &rng)
        else { return false }
        sleep.postponeLunchHint(for: Double.random(in: temperament.lunchHintInterval, using: &rng))
        return true
    }

    /// elapsed — время с предыдущего события, в том числе systemSleep секунд сна Mac.
    /// userIdle и cursorX — простой и положение курсора на экране Сенеки в момент выбора.
    /// Только кадры двигают кота, по отдельной дельте SpriteKit.
    public mutating func handle(
        _ event: WorldEvent, elapsed: Double, systemSleep: Double = 0,
        userIdle: @autoclosure () -> Double = .infinity,
        keyDownCount: @autoclosure () -> UInt32 = 0, cursorX: @autoclosure () -> Double? = nil,
        ball: BallState = .stashed,
        at time: LocalTime,
        using rng: inout some RandomNumberGenerator
    ) -> [PetCommand] {
        // Один замер простоя на решение, без опроса на каждом кадре.
        lazy var idle = userIdle()
        if hasStarted && !isSuspended { sayings.advance(by: elapsed - systemSleep) }
        let previousDeadline = nextDeadline
        let wasSleeping = sleep.isSleeping
        let crossedPhase = advanceNeeds(
            to: time, elapsed: elapsed, offline: systemSleep, using: &rng)
        if crossedPhase || event == .suspend || event == .systemWake || sleep.isSleeping {
            typing = TypingActivity()
            ownerWasAway = false
        }
        if !sleep.isSleeping && event != .suspend,
            (hasStarted && motion.brain != nil && (!isSuspended || event == .resume))
                || event == .start(walkingTo: nil) || event == .firstMeeting
        {
            typing.advance(by: elapsed, count: keyDownCount)
        }
        // Печать и возвращение замечаем до очередного выбора прогулки.
        let (absence, returned) = checkPresence(on: event, idle: idle)
        let cursor = needsCursor(for: event, ownerReturned: returned) ? cursorX() : nil
        // Пока кот скрыт или Mac спит, вся дремота может пройти без смены позы.
        if crossedPhase { motion.sleepPhaseChanged(wasSleeping: wasSleeping) }
        motion.advanceMemory(by: elapsed, visible: isSuspended ? 0 : elapsed - systemSleep)
        if !motion.isAtEmptyBowl || isSuspended || crossedPhase || event == .systemWake {
            lunchWait = 0
        } else if elapsed.isFinite {
            lunchWait += max(0, elapsed - systemSleep)
        }
        if consecutivePets > 0, elapsed.isFinite, elapsed > 0 {
            timeSincePet += elapsed
            if timeSincePet >= Self.pettingBreak { consecutivePets = 0 }
        }
        let previousPosition = position
        let previousSize = motion.size
        let previousBowl = motion.bowl
        let previousAnimation = motion.animation
        let previousBall = motion.ballAction
        let wasFetching = previousBall == .carry && motion.isFetching
        motion.observeBall(ball)
        let wasStarted = hasStarted
        var timerFired = false
        switch event {
        case .setDayShift(let shift):
            transition = sleep.align(at: localTime, changingShiftTo: shift, using: &rng)
        case .setSayingFrequency(let frequency):
            sayings.frequency = frequency
        case .autosave, .status, .systemWake, .manualSaying:
            break
        case .suspend:
            guard !isSuspended else { return [] }
            isSuspended = true
            return [.schedule(.none)]
        case .resume:
            guard isSuspended else { return [] }
            isSuspended = false
        case .place(let left, let right, let vertical, let center, let hiding, let size):
            motion.place(
                facingLeft: left, facingRight: right, vertical: vertical, center: center,
                hiding: hiding, size: size)
        case .animationFinished(let animation):
            // Если пауза истекла во время посадки, убираем укладывание до смены шага.
            if !isTyping, animation == previousAnimation,
                animation == .transition(from: .walk, to: .sit)
            {
                motion.endCompanyApproach()
            }
            // Завершение уже проигранного клипа может прийти во время скрытия.
            switch motion.animationFinished(animation, sleeping: sleep.isSleeping, cursorX: cursor)
            {
            case .finishedMeal(let portion): sleep.finishMeal(portion)
            case .finishedGlance:
                if let cursor {
                    motion.visitAfterGlance(
                        cursorX: cursor, localHour: routineHour(localTime.hour), userIdle: idle,
                        untilPhaseChange: nextDeadline.timeIntervalSince(localTime.date),
                        using: &rng)
                }
            case .upset: sleep.disturb()
            case nil: break
            }
            // Из буханки и с прогулки сначала садимся. За это время мячик могли отпустить.
            if case .transition(_, to: .sit) = animation, animation == previousAnimation,
                ball == .held,
                !isSuspended && !sleep.isSleeping && !expectsLunch
            {
                motion.joinBallGame(thrown: false)
            }
        case _ where isSuspended:
            return []
        case .start(let target):
            hasStarted = true
            motion.start(walkingTo: target)
        case .firstMeeting:
            guard !hasStarted else { return [] }
            hasStarted = true
            motion.firstMeeting()
        case .manualActivity(let candidate):
            if behavior(localHour: localTime.hour).canStart(candidate) {
                motion.startActivity(candidate, manual: true, cursorX: cursor, using: &rng)
            }
        case .hover:
            if hasStarted && !sleep.isSleeping && !expectsLunch { motion.hover(mood: sleep.mood) }
        case .applicationChanged:
            if canNoticeAppSwitch, nextDeadline.timeIntervalSince(time.date) >= 2 {
                motion.glance()
            }
        case .ballGrabbed, .ballThrown:
            if hasStarted && !sleep.isSleeping && !expectsLunch {
                motion.joinBallGame(thrown: event == .ballThrown)
            }
        case .cursorDart(let x, let direction):
            if let pose = attentivePose, sleep.mood != .sleepy, !expectsLunch,
                nextDeadline.timeIntervalSince(localTime.date) >= 13
            {
                motion.hunt(from: pose, cursorX: x, direction: direction)
            }
        case .feed:
            guard hasStarted else { return [] }
            motion.feed(lunchDay.map(Portion.lunch) ?? .snack)
        case .pet:
            // Ласка, которая будит Сенеку, всегда начинает новую серию.
            if previousAnimation == .pose(.sleep) { consecutivePets = 0 }
            let tooMuch = consecutivePets >= Self.pettingLimit
            guard hasStarted,
                motion.pet(
                    tooMuch: tooMuch, allowHiding: !sleep.isSleeping && !expectsLunch, using: &rng)
            else { return [] }
            timeSincePet = 0
            if !tooMuch { consecutivePets += 1 }
            sleep.pet(tooMuch: tooMuch)
        case .pickUp(let x, let y, let lift):
            motion.pickUp(atX: x, y: y, lift: lift)
        case .cursorAtEdge(let inset, let height):
            motion.moveCursor(inset: inset, height: height)
        case .drag(let x, let y):
            motion.drag(toX: x, y: y)
        case .release:
            motion.release()
        case .frame(let delta):
            guard delta.isFinite, delta > 0 else { return [] }
            motion.advance(by: delta, cursorX: cursor)
        case .idlePauseFinished:
            timerFired = true
            if sleep.isSleeping || crossedPhase { break }
            if startLunchHintIfDue(userIdle: absence, using: &rng) { break }
            motion.idlePauseFinished(
                sleep: sleep, localHour: routineHour(localTime.hour), lunch: expectsLunch,
                cursorX: cursor, userIdle: absence, typing: isTyping, quiet: isQuiet,
                ownerReturned: returned,
                untilPhaseChange: nextDeadline.timeIntervalSince(localTime.date), using: &rng)
        }

        if hasStarted && !isSuspended {
            // Сенека ныряет в ответ на курсор сразу или после показа ушек.
            if ownerWasAway && motion.isDucking { ownerWasAway = false }
            if !isTyping { motion.endCompanyApproach() }
            motion.syncRoutine(
                sleeping: sleep.isSleeping, lunch: expectsLunch,
                immediately: !wasStarted || event == .resume || event == .systemWake)
        }
        var commands: [PetCommand] = []
        if position != previousPosition { commands.append(position) }
        // Удар и захват отправляем один раз при смене шага, даже если пришёл лишний тик.
        if motion.ballAction != previousBall {
            if let action = motion.ballAction {
                commands.append(.ball(action))
            } else if previousBall == .carry,
                let command = motion.interruptCarry(fetching: wasFetching)
            {
                commands.append(command)
            }
        }
        if motion.bowl != previousBowl || motion.size != previousSize && motion.bowl != nil {
            commands.append(.bowl(motion.bowl))
        }
        let changed = hasStarted != wasStarted || motion.animation != previousAnimation
        if changed { commands.append(.play(motion.animation)) }
        // Окончание каждого моргания возвращает sit. Достаточно одной попытки в начале.
        let newStep =
            changed && wasStarted && motion.animation != .pose(.sit)
            && event != .resume && event != .systemWake
        if trillsEnabled, !isQuiet, !isSuspended {
            // Если Сенека уже идёт к миске, корм появляется без смены клипа.
            if event == .feed, previousBowl?.isEmpty != false, motion.bowl?.isEmpty == false {
                commands.append(.voice(.food))
            } else if newStep, let voice = motion.voiceAtStepStart {
                commands.append(.voice(voice))
            }
        }
        if newStep || event == .manualSaying, let moment = sayingMoment,
            let text = sayings.choose(
                for: moment, mood: sleep.mood, hour: localTime.hour, manual: event == .manualSaying,
                present: (0..<(motion.brain?.temperament.ownerAwayAfter ?? 0)).contains(idle),
                using: &rng)
        {
            commands.append(.say(text))
        }
        // За паузу могли смениться несколько фаз и поза осталась прежней.
        // Таймер Dispatch не отсчитывает сон Mac, поэтому после пробуждения сверяем срок.
        let resting: Bool
        switch motion.animation {
        case .pose(.sit), .pose(.sleep), .pose(.loaf), .pose(.trackBall): resting = true
        default: resting = motion.inShelter
        }
        let refresh =
            resting && hasStarted
            && (previousDeadline != nextDeadline || event == .systemWake || timerFired
                || (event == .ballGrabbed && watchesBall))
        if !isSuspended && (changed || event == .resume || refresh) {
            let tick = motion.nextTick(
                untilPhaseChange: nextDeadline.timeIntervalSince(localTime.date), using: &rng)
            commands.append(.schedule(tick))
        }
        return commands
    }
}
