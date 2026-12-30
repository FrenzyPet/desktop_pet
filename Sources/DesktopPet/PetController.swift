import CoreGraphics
import Foundation
import PetCore

@MainActor
final class PetController {
    struct EventTime {
        let total: TimeInterval
        let awake: TimeInterval
        let local: LocalTime

        static func current() -> Self {
            Self(
                total: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000,
                awake: Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000,
                local: LocalTime(date: Date(), zone: .current))
        }
    }

    private let pet: PetSprite
    private var bowl: FoodBowl? { pet.bowl }
    var keyDownCount: () -> UInt32 = {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }
    // kCGAnyInputEventType из CGEventTypes.h. Содержимое событий не читаем.
    var userIdle: () -> TimeInterval = {
        guard let anyInput = CGEventType(rawValue: .max) else { return .infinity }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
    private(set) var simulation: PetSimulation
    var purr: any SoundPlaying = PetSound("purr")
    var clink: any SoundPlaying = PetSound("clink")
    var meow: any SoundPlaying = PetSound("meow1", "meow2", "meow3")
    var greetingTrill: any SoundPlaying = PetSound("trill1")
    var foodTrill: any SoundPlaying = PetSound("trill2")
    var chirp: any SoundPlaying = PetSound("chirp")
    private var awaitingWake = false
    private var purrPending = false
    private(set) var soundEnabled: Bool
    private(set) var bowlSoundEnabled: Bool
    /// Остаётся и тогда, когда выбранный экран отключён: Сенека вернётся на него сам.
    private(set) var display: String?
    private var store: PetStore?
    private var journal: Journal?
    private let now: () -> EventTime
    private var lastEvent: EventTime
    private var lastUpdate: TimeInterval?
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private var pendingTick: DispatchWorkItem?
    private var pendingDismissal: DispatchWorkItem?
    private(set) var bubble: SpeechBubble?
    private var workArea: CGRect = .zero
    private var screenWidth: CGFloat?
    private var pendingAutosave: DispatchWorkItem?
    private var stroke: PettingGesture?
    private var attention = CursorAttention()
    private var pendingAttention: (deadline: Double, work: DispatchWorkItem)?
    private(set) var pendingHover: DispatchWorkItem?
    var rng: any RandomNumberGenerator = SystemRandomNumberGenerator()

    private(set) var needsUpdate = false
    var onStatusChange: ((PetStatus) -> Void)?
    var onBehaviorChange: ((BehaviorSnapshot) -> Void)?

    func currentBehavior() -> BehaviorSnapshot {
        send(.status)
        return simulation.behavior(localHour: simulation.localTime.hour)
    }

    func startActivity(_ candidate: BehaviorSnapshot.Candidate) {
        send(.manualActivity(candidate))
    }

    func showSaying() { send(.manualSaying) }

    func applicationChanged() { send(.applicationChanged) }

    private func dismissSaying() {
        guard let bubble else { return }
        pendingDismissal?.cancel()
        pendingDismissal = nil
        bubble.node.removeFromParent()
        self.bubble = nil
        (pet.scene as? OverlayScene)?.requestFrame()
    }

    private func showSaying(_ text: String) {
        guard let scene = pet.scene as? OverlayScene else { return }
        dismissSaying()
        let bubble = SpeechBubble(text)
        self.bubble = bubble
        scene.addChild(bubble.node)
        scene.requestFrame()
        let work = DispatchWorkItem { [weak self] in self?.dismissSaying() }
        pendingDismissal = work
        schedule(6, work)
    }

    func ballChanged() { send(.status) }
    func ballGrabbed() { send(.ballGrabbed) }
    func ballReleased(thrown: Bool) { send(thrown ? .ballThrown : .status) }

    func updateBallLook() {
        guard simulation.watchesBall, let face = pet.manifest.faces?["sit"],
            let point = (pet.scene as? OverlayScene)?.ball?.node.position
        else { return }
        let pivot = pet.manifest.pivot
        pet.look = .followingBall(
            x: (point.x - pet.position.x) / pet.xScale - CGFloat(face.x - pivot.x),
            y: (point.y - pet.position.y) / pet.yScale - CGFloat(face.y - pivot.y),
            previous: pet.look)
    }

    func currentStatus() -> PetStatus {
        send(.status)
        return PetStatus(self)
    }

    init(
        pet: PetSprite,
        session: PetStore.Session? = nil,
        schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        },
        now: @escaping () -> EventTime = EventTime.current
    ) {
        self.pet = pet
        self.schedule = schedule
        self.now = now
        lastEvent = now()
        store = session?.store
        let saved = session?.saved
        soundEnabled = saved?.soundEnabled ?? false
        bowlSoundEnabled = saved?.bowlSoundEnabled ?? false
        display = saved?.display
        simulation = PetSimulation(
            facesLeft: pet.xScale < 0, saved: saved, sayings: SayingCatalog.lines,
            at: lastEvent.local, using: &rng)
        journalEnabled = saved?.journalEnabled == true
        #if !DISTRIBUTION  // без отладки журнал не выключить, поэтому не пишем, но выбор храним
            if journalEnabled { journal = store.map { Journal(directory: $0.journal) } }
        #endif
        // После сбоя строки о закрытии нет, разрыв виден только по запуску.
        journal?.interrupt("Приложение запущено", at: lastEvent.local)
        if store != nil { scheduleAutosave() }
    }

    convenience init(pet: PetSprite, creatingIn store: PetStore, now: @escaping () -> EventTime)
        throws
    {
        self.init(pet: pet, now: now)
        // До успешной первой записи контроллер не может перезаписать чужое сохранение.
        try store.create(state)
        self.store = store
        scheduleAutosave()
    }

    func terminate() {
        pendingAutosave?.cancel()
        pendingAutosave = nil
        // Учитываем время с последнего события, даже если панель давно скрыта.
        suspend(reason: "Приложение закрыто")
        save()
    }

    private func scheduleAutosave() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            saveNow()
            scheduleAutosave()
        }
        pendingAutosave = work
        schedule(60, work)
    }

    func saveNow(
        dayShift: DayShift? = nil, soundEnabled: Bool? = nil, bowlSoundEnabled: Bool? = nil,
        meowEnabled: Bool? = nil, trillsEnabled: Bool? = nil,
        sayingFrequency: SayingFrequency? = nil, display: String? = nil
    ) {
        if let display { self.display = display }
        if let sayingFrequency {
            send(.setSayingFrequency(sayingFrequency))
            if sayingFrequency == .off { dismissSaying() }
        }
        if let meowEnabled {
            simulation.meowEnabled = meowEnabled
            if !meowEnabled { cancelMeow() }
        }
        if let trillsEnabled {
            simulation.trillsEnabled = trillsEnabled
            if !trillsEnabled { cancelTrills() }
        }
        if let bowlSoundEnabled {
            self.bowlSoundEnabled = bowlSoundEnabled
            if !bowlSoundEnabled { cancelBowlSound() }
        }
        if let soundEnabled {
            self.soundEnabled = soundEnabled
            if !soundEnabled { cancelPurr() }
        }
        if let dayShift, dayShift != simulation.sleep.dayShift {
            send(.setDayShift(dayShift))
        } else {
            send(.autosave)
        }
        save()
    }

    func setQuiet(_ period: QuietPeriod?) {
        simulation.quietUntil = period?.end(after: now().local)
        if period != nil { cancelSounds() }
        send(.status)
        save()
    }

    private(set) var journalEnabled = false
    /// Без сохранения выбор не пережил бы перезапуск.
    var canJournal: Bool { store != nil }

    func setJournal(_ enabled: Bool) {
        journal?.interrupt("Журнал выключен", at: now().local)
        journalEnabled = enabled
        journal = enabled ? store.map { Journal(directory: $0.journal) } : nil
        // Первой строкой записываем текущее занятие.
        send(.status)
        save()
    }

    /// Срок мог истечь, пока меню было закрыто.
    func currentQuietUntil() -> Date? {
        send(.status)
        return simulation.isQuiet ? simulation.quietUntil : nil
    }

    private var state: PetState {
        PetState(
            sleep: simulation.sleep, savedAt: simulation.localTime.date, coat: pet.coat,
            eyes: pet.eyes, petSize: pet.petSize, soundEnabled: soundEnabled,
            bowlSoundEnabled: bowlSoundEnabled, meowEnabled: simulation.meowEnabled,
            trillsEnabled: simulation.trillsEnabled,
            quietUntil: simulation.quietUntil, sayingFrequency: simulation.sayingFrequency,
            journalEnabled: journalEnabled, display: display)
    }

    private func save() {
        do {
            try store?.save(state)
        } catch {
            NSLog("Не удалось сохранить состояние Сенеки: %@", String(describing: error))
        }
    }

    func resize(to size: PetSize) {
        guard size != pet.petSize else { return }
        pet.petSize = size
        let scene = pet.scene as? OverlayScene
        scene?.ball?.resize(for: size)
        if !workArea.isEmpty { place(in: workArea, screenWidth: screenWidth) }
        scene?.followMouth()
        scene?.updateMouseTarget()
        scene?.requestFrame()
    }

    func place(in visible: CGRect, screenWidth: CGFloat? = nil) {
        endStroke()
        workArea = visible
        self.screenWidth = screenWidth
        // При отражении спрайта отступы от точки опоры меняются местами.
        let width = pet.frame.width
        let tail = CGFloat(pet.manifest.pivot.x) * abs(pet.xScale)
        let nose = width - tail
        func range(_ left: CGFloat, _ right: CGFloat) -> ClosedRange<Double> {
            guard visible.width >= width else { return Double(visible.midX)...Double(visible.midX) }
            return Double(visible.minX + left)...Double(visible.maxX - right)
        }
        let floor = Double(visible.minY)
        let ceiling = max(floor, Double(visible.maxY - pet.frame.height))
        // Оставляем на экране первые 16 столбцов кадра с кончиком хвоста.
        // За боковым Dock хвоста не видно, поэтому такой край исключаем.
        let overhang = tail - 16 * abs(pet.xScale)
        let screenRight = screenWidth ?? visible.maxX
        let hiding = HidingSpots(
            left: visible.minX == 0 ? -overhang : nil,
            right: visible.maxX == screenRight ? screenRight + overhang : nil)
        send(
            .place(
                facingLeft: range(nose, tail), facingRight: range(tail, nose),
                vertical: floor...ceiling, center: visible.midX, hiding: hiding, size: pet.petSize))
    }

    func start(walkingTo target: Double?, firstMeeting: Bool = false) {
        send(firstMeeting && target == nil ? .firstMeeting : .start(walkingTo: target))
    }

    var canFeed: Bool {
        simulation.canFeed && bowl != nil && pet.manifest.clips["eat"]?.loop == false
    }

    func feed() {
        guard canFeed else { return }
        send(.feed)
    }

    var canPet: Bool {
        simulation.canPet && pet.manifest.clips["purr"]?.loop == false
    }

    func strokePet() {
        guard canPet else { return }
        endStroke()
        // Из сна или буханки Сенека сначала садится. Звук можно отменить ещё до клипа.
        purrPending = soundEnabled
        send(.pet)
    }

    private func cancelSounds() {
        cancelBowlSound()
        cancelMeow()
        cancelPurr()
        cancelTrills()
    }

    private func cancelTrills() {
        greetingTrill.stop()
        foodTrill.stop()
        chirp.stop()
    }

    private func cancelMeow() {
        pet.pendingSound = nil
        meow.stop()
    }

    private func cancelBowlSound() {
        bowl?.tapSound?.stop()
        bowl?.tapSound = nil
    }

    private func cancelPurr() {
        purrPending = false
        purr.stop()
    }

    func movePointer(over point: CGPoint, at time: TimeInterval) {
        guard canPet else { return }
        if stroke == nil {
            stroke = PettingGesture(x: point.x, y: point.y, time: time)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                pendingHover = nil
                if let scene = pet.scene as? OverlayScene, let point = scene.cursorPosition,
                    !scene.hitsPet(at: point)
                {
                    endStroke()
                    return
                }
                send(.hover)
            }
            pendingHover = work
            DispatchQueue.main.asyncAfter(
                deadline: .now() + PetSimulation.hoverDelay, execute: work)
        } else if stroke?.move(x: point.x, y: point.y, time: time) == true {
            strokePet()
        }
    }

    func endStroke() {
        pendingHover?.cancel()
        pendingHover = nil
        stroke = nil
    }

    func moveCursor(at point: CGPoint, in screen: CGRect) {
        if let pose = simulation.restingPose, let face = pet.manifest.faces?[pose.rawValue] {
            guard screen.contains(point) else {
                attention.reset()
                clearAttention()
                return
            }
            let pivot = pet.manifest.pivot
            let time = now()
            if simulation.needsAttentionRefresh(after: time.total - lastEvent.total, at: time.local)
            {
                send(.status, at: time)
                guard simulation.restingPose == pose else { return }
            }
            if let dart = attention.move(
                x: (point.x - pet.position.x) / pet.xScale - CGFloat(face.x - pivot.x),
                y: (point.y - pet.position.y) / pet.yScale - CGFloat(face.y - pivot.y),
                at: time.awake, canReact: simulation.attentivePose != nil,
                canPounce: simulation.hasRoomToPounce(toward: point.x))
            {
                send(.cursorDart(x: point.x, direction: dart), at: time)
            }
            displayAttention(at: time.awake)
            return
        }
        guard simulation.watchesCursor else { return }
        let inset = pet.xScale < 0 ? point.x - screen.minX : screen.maxX - point.x
        send(
            .cursorAtEdge(
                inset: screen.contains(point) ? inset / abs(pet.xScale) : .infinity,
                height: (point.y - pet.position.y) / pet.yScale))
    }

    private func clearAttention() {
        pendingAttention?.work.cancel()
        pendingAttention = nil
        if !simulation.watchesBall { pet.look = nil }
    }

    private func displayAttention(at time: Double) {
        pet.look = attention.look
        guard let deadline = attention.nextChange else { return }
        // Пока мышь движется, оставляем ближайшую проверку и не создаём таймер на каждую точку.
        if let pendingAttention, pendingAttention.deadline <= deadline { return }
        pendingAttention?.work.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingAttention = nil
            let time = now().awake
            attention.advance(to: time)
            displayAttention(at: time)
        }
        pendingAttention = (deadline, work)
        schedule(deadline - time, work)
    }

    func pickUp(at point: CGPoint) {
        send(.pickUp(x: point.x, y: point.y, lift: pet.liftInPoints))
    }

    func drag(to point: CGPoint) {
        send(.drag(x: point.x, y: point.y))
    }

    func release() {
        send(.release)
    }

    func suspend(reason: String = "Сенека скрыт") {
        cancelSounds()
        let wasVisible = !simulation.isSuspended
        send(.suspend)
        if wasVisible { journal?.interrupt(reason, at: lastEvent.local) }
    }

    func resume() {
        send(.resume)
    }

    func systemWillSleep() {
        // До засыпания Mac ещё может сработать таймер следующего кадра.
        awaitingWake = true
        cancelSounds()
        journal?.interrupt("Mac засыпает", at: now().local)
        journal?.isPaused = true
    }

    /// Так же начинаем заново после перевода часов и смены пояса.
    func systemDidWake(clockChanged: Bool = false) {
        cancelSounds()
        endStroke()
        // Перевод часов и смена пояса могут произойти ещё до пробуждения.
        if !clockChanged {
            awaitingWake = false
            journal?.isPaused = false
        }
        journal?.interrupt(clockChanged ? "Изменилось время" : "Mac проснулся", at: now().local)
        send(.systemWake)
    }

    func update(at time: TimeInterval) {
        guard needsUpdate, time.isFinite else { return }
        // Первый кадр после паузы задаёт начало отсчёта.
        guard let lastUpdate else {
            self.lastUpdate = time
            return
        }
        guard time > lastUpdate else { return }
        self.lastUpdate = time
        send(.frame(delta: time - lastUpdate))
    }

    private func timeSinceLastEvent(at time: EventTime) -> (
        elapsed: TimeInterval, systemSleep: TimeInterval
    ) {
        let elapsed = time.total - lastEvent.total
        let awake = time.awake - lastEvent.awake
        guard elapsed.isFinite, awake.isFinite, elapsed >= 0, awake >= 0 else { return (0, 0) }
        lastEvent = time
        return (elapsed, max(0, elapsed - awake))
    }

    private var cursorX: Double? {
        guard let scene = pet.scene as? OverlayScene,
            let point = scene.cursorPosition, scene.frame.contains(point)
        else { return nil }
        return point.x
    }

    private func send(_ event: WorldEvent, at time: EventTime? = nil) {
        let interval = timeSinceLastEvent(at: time ?? now())
        let couldSay = onBehaviorChange != nil && simulation.canSay
        let watchedBall = simulation.watchesBall
        let commands = simulation.handle(
            event, elapsed: interval.elapsed, systemSleep: interval.systemSleep,
            userIdle: userIdle(), keyDownCount: keyDownCount(),
            cursorX: cursorX, ball: (pet.scene as? OverlayScene)?.ball?.state ?? .stashed,
            at: lastEvent.local, using: &rng)
        pet.tail = simulation.sleep.mood.tail
        if attention.sync(after: event, in: simulation) || watchedBall && !simulation.watchesBall {
            clearAttention()
        }
        if !simulation.canPet { endStroke() }
        if event == .suspend || event == .systemWake || simulation.isTyping || simulation.isQuiet {
            dismissSaying()
        }
        if case .cursorAtEdge = event, commands.isEmpty { return }
        var behaviorChanged = false
        for command in commands {
            switch command {
            case .position(let x, let y, let facesLeft):
                if (pet.xScale < 0) != facesLeft {
                    pet.xScale *= -1
                    behaviorChanged = true
                }
                pet.position = CGPoint(x: x, y: y)
                (pet.scene as? OverlayScene)?.requestFrame()
            case .ball(let action):
                (pet.scene as? OverlayScene)?.apply(action)
            case .bowl(let placement):
                (pet.scene as? OverlayScene)?.requestFrame()
                guard let placement, let bowl else {
                    foodTrill.stop()
                    bowl?.remove()
                    continue
                }
                bowl.show(empty: placement.isEmpty)
                bowl.place(
                    at: CGPoint(x: placement.x, y: placement.y),
                    scale: placement.facesLeft ? -abs(pet.xScale) : abs(pet.xScale))
                if bowl.node.parent == nil { pet.scene?.addChild(bowl.node) }
            case .say(let text):
                showSaying(text)
            case .voice(let voice):
                guard !awaitingWake else { continue }
                switch voice {
                case .greeting: greetingTrill.play()
                case .food: foodTrill.play()
                case .chirp: chirp.play()
                }
            case .play(let animation):
                if animation.hidesSaying { dismissSaying() }
                behaviorChanged = true
                play(animation)
            case .schedule(let tick):
                scheduleTicks(tick)
            }
        }
        bubble?.follow(pet, in: workArea)
        updateBallLook()
        onStatusChange?(PetStatus(self))
        let onlyMoved: Bool = if case .frame = event { !behaviorChanged } else { false }
        if journal != nil, !onlyMoved {
            journal?.record(
                simulation.behavior(localHour: simulation.localTime.hour), status: PetStatus(self),
                after: commands, at: lastEvent.local)
        }
        guard let onBehaviorChange else { return }
        // У края доступность реплик меняется прямо на ходу.
        if onlyMoved, needsUpdate, couldSay == simulation.canSay { return }
        onBehaviorChange(simulation.behavior(localHour: simulation.localTime.hour))
    }

    private func play(_ animation: PetCommand.Animation) {
        // Трель при виде еды связана с миской и может закончиться уже на ходу.
        greetingTrill.stop()
        chirp.stop()
        purr.stop()
        cancelBowlSound()
        cancelMeow()
        switch animation {
        case .pose(let pose):
            play(pose.rawValue)
        case .idleClip(let name):
            play(name, finishing: animation)
        case .eat:
            if let clip = pet.manifest.clips["eat"] {
                let ms = clip.frames.reduce(0) { $0 + $1.ms }
                bowl?.empty(over: Double(ms) / 1000)
            }
            play("eat", finishing: animation)
        case .transition(let from, let to):
            guard let clip = pet.manifest.transitions[from.rawValue]?[to.rawValue] else {
                NSLog("Нет перехода Сенеки из %@ в %@", from.rawValue, to.rawValue)
                return
            }
            play(clip, finishing: animation)
        }
    }

    private func play(_ clip: String, finishing animation: PetCommand.Animation? = nil) {
        do {
            if let animation {
                try pet.play(clip) { [weak self] in
                    guard let self else { return }
                    // При перетаскивании в другом окне mouseMoved не приходит.
                    if simulation.watchesCursor, let scene = pet.scene as? OverlayScene,
                        let point = scene.cursorPosition
                    {
                        moveCursor(at: point, in: scene.frame)
                    }
                    send(.animationFinished(animation))
                }
                guard !awaitingWake else { return }
                if animation == .idleClip("bowlTap"), bowlSoundEnabled {
                    // Пока Сенека смотрит на хозяина, успеваем подготовить первый удар.
                    clink.prepare()
                    bowl?.tapSound = clink
                }
                if animation == .idleClip("bowlMeow"), simulation.meowEnabled {
                    meow.prepare()
                    pet.pendingSound = meow
                }
                if animation == .idleClip("purr"), purrPending {
                    purrPending = false
                    if !simulation.isQuiet { purr.play() }
                }
            } else {
                try pet.play(clip)
            }
        } catch {
            NSLog("Не удалось проиграть анимацию Сенеки: %@", String(describing: error))
        }
    }

    private func scheduleTicks(_ tick: PetCommand.Tick) {
        needsUpdate = false
        lastUpdate = nil
        pendingTick?.cancel()
        pendingTick = nil
        switch tick {
        case .frame:
            needsUpdate = true
        case .after(let delay):
            // SKAction.wait держал бы рендер включённым на всю паузу.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                pendingTick = nil
                send(.idlePauseFinished)
            }
            pendingTick = work
            schedule(delay, work)
        case .none:
            break
        }
    }
}
