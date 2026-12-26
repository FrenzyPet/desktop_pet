import Testing

@testable import PetCore

private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let lie = PetCommand.Animation.transition(from: .sit, to: .loaf)
private let rise = PetCommand.Animation.transition(from: .loaf, to: .sit)
private let blink = PetCommand.Animation.idleClip("slowBlink")
private let loafBlink = PetCommand.Animation.idleClip("loafBlink")
private let glance = PetCommand.Animation.idleClip("glance")
private let loafGlance = PetCommand.Animation.idleClip("loafGlance")

private struct Scene {
    var pet: PetSimulation
    var rng = TestRandom()
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: pet.localTime.hour) }

    init(needs: Needs = Needs(), center: Double = 500) {
        pet = PetSimulation(sleep: SleepCycle(needs: needs))
        send(
            .place(facingLeft: 48...920, facingRight: 80...952, vertical: 20...400, center: center))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, cursor: Double? = nil, idle: Double = 0,
        keyDownCount: UInt32 = 0
    ) -> [PetCommand] {
        pet.handle(
            event, elapsed: seconds, userIdle: idle, keyDownCount: keyDownCount, cursorX: cursor,
            at: pet.localTime.adding(seconds), using: &rng)
    }

    mutating func choose(cursor: Double?, idle: Double = 0) {
        for _ in 0...8 {
            let sampling = pet.needsCursor(for: .idlePauseFinished)
            send(.idlePauseFinished, cursor: sampling ? cursor : nil, idle: idle)
            if snapshot.lastDecision != nil {
                #expect(sampling)
                return
            }
            send(.animationFinished(snapshot.animation))
        }
        Issue.record("Сенека не выбрал занятие после восьми микродвижений")
    }
}

@Test func rapidAppSwitchesGetOneQuietGlanceWithoutRestartingIt() {
    var scene = Scene()
    #expect(!scene.pet.needsCursor(for: .applicationChanged))
    #expect(scene.send(.applicationChanged).first == .play(glance))
    #expect(scene.snapshot.lastDecision == .appSwitch(visiting: false))
    #expect(scene.pet.restingPose == .sit && scene.pet.attentivePose == nil)
    #expect(scene.send(.applicationChanged, after: 1).isEmpty)
    #expect(scene.send(.animationFinished(glance), after: 1).first == .play(.pose(.sit)))
    #expect(scene.send(.applicationChanged, after: 27).isEmpty)
    #expect(scene.send(.applicationChanged, after: 1).first == .play(glance))
    #expect(scene.send(.hover).first == .play(blink))
    #expect(scene.send(.animationFinished(glance), cursor: 800).isEmpty)
    #expect(scene.snapshot.animation == blink)
}

@Test func afterGlancingSenecaMayVisitTheCursorOnce() {
    var scene = Scene()
    scene.send(.applicationChanged, after: 90)
    scene.rng = TestRandom(state: 0)  // Первый бросок попадает в 12%.
    let finished = WorldEvent.animationFinished(glance)
    #expect(scene.pet.needsCursor(for: finished))
    for cursor: Double? in [nil, .nan, 500, 596] {
        var nearby = scene
        #expect(nearby.send(finished, cursor: cursor).first == .play(.pose(.sit)))
    }
    var typing = scene
    typing.send(.status, after: 3, keyDownCount: 9)
    #expect(typing.pet.isTyping && !typing.pet.needsCursor(for: finished))
    #expect(typing.send(finished, cursor: 788).first == .play(.pose(.sit)))
    #expect(scene.send(finished, after: 2, cursor: 788).first == .play(stand))
    #expect(scene.snapshot.lastDecision == .appSwitch(visiting: true))
    scene.send(.animationFinished(stand))
    #expect(scene.send(.applicationChanged).isEmpty)
    #expect(
        scene.send(.frame(delta: 4), after: 4, cursor: 0).first
            == .position(x: 692, y: 20, facesLeft: false))
    let observe = PetCommand.Animation.idleClip("observe")
    #expect(scene.send(.animationFinished(sit)).first == .play(observe))
    scene.send(.animationFinished(observe))
    scene.send(.applicationChanged, after: 100)
    scene.rng = TestRandom(state: 0)
    #expect(scene.send(finished, cursor: 200).first == .play(.pose(.sit)))
}

@Test func appVisitRespectsTheSchedulePresenceAndSharedVisitBreak() {
    var brain = Brain(temperament: Temperament(observationChance: 1))
    var rng = TestRandom()
    func visit(hour: Int = 12, idle: Double = 0, deadline: Double = 34) -> Bool {
        brain.visitAfterGlance(
            distance: 480, localHour: hour, userIdle: idle,
            untilPhaseChange: deadline, using: &rng)
    }
    #expect(!visit())
    brain.advance(by: 90)
    #expect(!visit(hour: 23))
    #expect(!visit(idle: 120))
    #expect(!visit(deadline: 33))
    #expect(visit())
    brain.advance(by: 599)
    let greeted = brain.beginGreeting(distance: 0, mood: .serene, untilPhaseChange: 60)
    #expect(!greeted)
    brain.advance(by: 1)
    #expect(visit())
}

@Test func loafGlanceKeepsTheRestAndYieldsToCare() throws {
    var scene = Scene()
    scene.send(.manualActivity(.settle))
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 7))
    scene.send(.animationFinished(sit))
    guard case .schedule(.after(let seconds)) = scene.send(.animationFinished(lie)).last else {
        Issue.record("Нет таймера отдыха")
        return
    }
    try #require(scene.send(.applicationChanged, after: 3).first == .play(loafGlance))
    #expect(scene.pet.restingPose == .loaf && scene.snapshot.lastDecision == .manual(.settle))
    #expect(!scene.pet.needsCursor(for: .animationFinished(loafGlance)))
    var hovered = scene
    #expect(hovered.send(.hover).first == .play(loafBlink))
    #expect(hovered.send(.animationFinished(loafBlink)).last == .schedule(.after(seconds - 3)))
    var stroked = scene
    #expect(stroked.send(.pet).first == .play(rise))
    #expect(stroked.send(.animationFinished(rise)).first == .play(.idleClip("purr")))
    #expect(
        scene.send(.animationFinished(loafGlance), after: 2)
            == [.play(.pose(.loaf)), .schedule(.after(seconds - 3))])
    #expect(scene.send(.idlePauseFinished, after: seconds - 3).first == .play(rise))
}

@Test(arguments: [Needs(satiety: 0.2), Needs(mood: 0.1), Needs(energy: 0.2)])
func appSwitchRequiresAnAlertAndContentCat(needs: Needs) {
    var scene = Scene(needs: needs)
    #expect(scene.send(.applicationChanged).isEmpty)
    #expect(scene.snapshot.lastDecision == nil)
}

@Test func appSwitchNeverInterruptsTypingCareSleepOrAnExpectedGreeting() {
    var scene = Scene()
    var typing = scene
    #expect(typing.send(.applicationChanged, after: 4, keyDownCount: 9).isEmpty)
    #expect(typing.pet.isTyping)
    var busy = scene
    busy.send(.pet)
    #expect(busy.send(.applicationChanged).isEmpty)
    var sleepy = scene
    #expect(sleepy.send(.applicationChanged, after: 1199).isEmpty)
    sleepy.send(.systemWake, after: 1)
    #expect(sleepy.send(.applicationChanged).isEmpty && sleepy.pet.isNapping)
    var hidden = scene
    hidden.send(.suspend)
    #expect(hidden.send(.applicationChanged).isEmpty)
    hidden.send(.resume)
    #expect(hidden.snapshot.animation == .pose(.sit) && hidden.snapshot.lastDecision == nil)
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    #expect(scene.send(.applicationChanged).isEmpty)
    scene.send(.idlePauseFinished, cursor: 788)
    #expect(scene.snapshot.lastDecision == .greeting)
}

@Test func greetingStopsBesideTheOriginalCursorThenStretchesAndBlinks() {
    var scene = Scene()
    scene.pet.trillsEnabled = true
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    scene.send(.idlePauseFinished, after: 5, idle: 605)
    #expect(scene.snapshot.lastDecision == nil)
    scene.send(.animationFinished(scene.snapshot.animation))
    #expect(scene.send(.idlePauseFinished, after: 8, cursor: 788).first == .play(stand))
    #expect(scene.snapshot.lastDecision == .greeting && scene.snapshot.occupation == .sage)
    scene.send(.animationFinished(stand))
    var fed = scene
    fed.send(.feed)
    #expect(fed.snapshot.occupation == .meal)
    #expect(
        scene.send(.frame(delta: 4), after: 4, cursor: 0).first
            == .position(x: 692, y: 20, facesLeft: false))
    let stretch = PetCommand.Animation.idleClip("stretch")
    #expect(
        scene.send(.animationFinished(sit)) == [
            .play(stretch), .voice(.greeting), .schedule(.none),
        ])
    #expect(scene.send(.animationFinished(stretch), after: 3).first == .play(blink))
    #expect(scene.send(.animationFinished(blink), after: 3).first == .play(.pose(.sit)))
    #expect(scene.send(.hover).isEmpty)
    #expect(scene.snapshot.occupation == .idle)
}

@Test func greetingTrillBelongsOnlyToTheWelcomeStretch() {
    var scene = Scene()
    scene.pet.trillsEnabled = true
    var casual = scene
    let stretch = PetCommand.Animation.idleClip("stretch")
    let habit = casual.send(.manualActivity(.habit(.stretch)))
    #expect(habit.contains(.play(stretch)) && !habit.contains(.voice(.greeting)))
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    let nearby = scene.send(.idlePauseFinished, after: 5, cursor: 596)
    #expect(nearby.contains(.play(stretch)) && nearby.contains(.voice(.greeting)))
    #expect(scene.send(.status).isEmpty)
    #expect(!scene.send(.animationFinished(stretch)).contains(.voice(.greeting)))
}

@Test(arguments: [0, 119.9, 120, 599.9, -1, Double.infinity, .nan])
func greetingNeedsTenMinutesOfObservedInactivity(idle: Double) {
    var scene = Scene()
    scene.send(.idlePauseFinished, after: 600, idle: idle)
    scene.send(.animationFinished(scene.snapshot.animation))
    scene.send(.idlePauseFinished, after: 5, cursor: 800)
    #expect(scene.snapshot.lastDecision == nil)
}

@Test func greetingStillRequiresRecentInputAfterTenMinutesAway() {
    var scene = Scene()
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    // Пока Сенека был занят, хозяин вернулся и успел снова отойти.
    scene.send(.idlePauseFinished, after: 130, cursor: 800, idle: 120)
    #expect(scene.snapshot.lastDecision == nil)
    scene.send(.animationFinished(scene.snapshot.animation))
    scene.send(.idlePauseFinished, after: 5, cursor: 800)
    #expect(scene.snapshot.lastDecision == nil)
}

@Test func greetingIsNotSavedForLaterIfTheOwnerReturnsElsewhereOrStartsTyping() {
    var scene = Scene()
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    var typing = scene
    typing.send(.idlePauseFinished, after: 5, cursor: 800, keyDownCount: 12)
    #expect(typing.snapshot.lastDecision == .typing)
    var elsewhere = scene
    elsewhere.send(.idlePauseFinished, after: 5)
    elsewhere.send(.animationFinished(elsewhere.snapshot.animation))
    elsewhere.send(.idlePauseFinished, after: 10, cursor: 800)
    #expect(elsewhere.snapshot.lastDecision == nil)
    scene.send(.pet)
    scene.send(.animationFinished(.idleClip("purr")))
    scene.send(.idlePauseFinished, after: 5, cursor: 800)
    #expect(scene.snapshot.lastDecision == nil)
}

@Test func greetingDoesNotSurviveHidingOrSleep() {
    var scene = Scene()
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.snapshot.animation))
    var hidden = scene
    hidden.send(.suspend)
    hidden.send(.resume, after: 120)
    hidden.send(.idlePauseFinished, after: 5, cursor: 800)
    #expect(hidden.snapshot.lastDecision == nil)
    var awake = scene
    awake.send(.systemWake, after: 120)
    awake.send(.idlePauseFinished, after: 5, cursor: 800)
    #expect(awake.snapshot.lastDecision == nil)
    scene.send(.idlePauseFinished, after: scene.pet.timeUntilTransition, cursor: 800)
    scene.send(.animationFinished(.transition(from: .sit, to: .sleep)))
    scene.send(.idlePauseFinished, after: 10, cursor: 800)
    #expect(scene.pet.isNapping && scene.snapshot.lastDecision == nil)
}

@Test func greetingRespectsMoodTheScheduleAndTheSharedVisitBreak() {
    var brain = Brain()
    func greet(_ mood: Mood, distance: Double = 0, deadline: Double = 60) -> Bool {
        brain.beginGreeting(distance: distance, mood: mood, untilPhaseChange: deadline)
    }
    for mood in [Mood.aloof, .hungry, .sleepy] {
        #expect(!greet(mood))
    }
    #expect(!greet(.serene, distance: 480, deadline: 33))
    #expect(greet(.serene, distance: 480, deadline: 34))
    brain.advance(by: 599)
    #expect(brain.beginCompany(from: 0, near: 480, mood: .serene, untilPhaseChange: 60) == nil)
    brain.advance(by: 1)
    #expect(greet(.bored))
    brain.advance(by: 599)
    #expect(!greet(.content))
}

@Test func hoverIsQuietAndNeverWakesOrInterruptsCare() {
    var scene = Scene()
    let needs = scene.pet.sleep.needs
    #expect(scene.send(.hover).first == .play(blink))
    #expect(scene.pet.sleep.needs == needs && scene.snapshot.lastDecision == nil)
    #expect(scene.pet.canFeed && scene.pet.canPet)
    #expect(scene.send(.hover).isEmpty)
    scene.send(.animationFinished(blink), after: 3)
    #expect(scene.send(.hover, after: 4).isEmpty)
    #expect(scene.send(.hover, after: 1).first == .play(blink))
    scene.send(.pet)
    #expect(scene.send(.animationFinished(blink)).isEmpty)
    #expect(scene.snapshot.animation == .idleClip("purr"))
    #expect(scene.send(.hover, after: 9).isEmpty)
    scene.send(.systemWake, after: 1200)
    scene.send(.animationFinished(.idleClip("purr")))
    scene.send(.animationFinished(.transition(from: .sit, to: .sleep)))
    #expect(scene.pet.isNapping)
    #expect(scene.send(.hover).isEmpty && scene.pet.isNapping)
}

@Test(arguments: [Needs(satiety: 0.2), Needs(mood: 0.1)])
func onlyAContentCatAnswersHover(needs: Needs) {
    var scene = Scene(needs: needs)
    let mood = scene.pet.sleep.mood
    #expect(mood == .hungry || mood == .aloof)
    #expect(scene.send(.hover).isEmpty)
    // Голодный взгляд и обиженный прищур доигрывают до конца.
    let gaze = PetCommand.Animation.idleClip(mood == .aloof ? "aloof" : "hungry_stare")
    #expect(scene.send(.idlePauseFinished).first == .play(gaze))
    #expect(scene.send(.hover).isEmpty)
}

@Test func contemplationAndItsBlinkKeepPawsTuckedUntilSitUp() {
    var scene = Scene()
    #expect(scene.send(.manualActivity(.sage(.contemplate))).first == .play(lie))
    let far = PetCommand.Animation.idleClip("contemplate")
    #expect(scene.send(.animationFinished(lie)).first == .play(far))
    var calm = scene
    #expect(calm.send(.animationFinished(far)).first == .play(rise))
    #expect(calm.snapshot.occupation == .sage)
    var hidden = calm
    hidden.send(.suspend)
    #expect(hidden.send(.resume, after: 1300).first == .play(.pose(.sleep)))
    #expect(calm.send(.animationFinished(rise)).first == .play(.pose(.sit)))
    #expect(scene.send(.hover).first == .play(loafBlink))
    #expect(scene.send(.animationFinished(far)).isEmpty)
    var fed = scene
    #expect(fed.send(.feed).contains(.play(rise)))
    #expect(fed.send(.animationFinished(rise)).first == .play(stand))
    #expect(scene.send(.pet).first == .play(rise))
    #expect(scene.send(.animationFinished(rise)).first == .play(.idleClip("purr")))
}

@Test func onlyVisibleTimeCountsTowardLoafRest() throws {
    var scene = Scene()
    scene.send(.manualActivity(.settle))
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 7))
    scene.send(.animationFinished(sit))
    guard case .schedule(.after(let seconds)) = scene.send(.animationFinished(lie)).last else {
        Issue.record("Нет таймера отдыха")
        return
    }
    scene.send(.suspend, after: 1)
    #expect(scene.send(.resume, after: 30).last == .schedule(.after(seconds - 1)))
    let wake = scene.pet.handle(
        .systemWake, elapsed: 601, systemSleep: 600, at: scene.pet.localTime.adding(601),
        using: &scene.rng)
    #expect(wake.last == .schedule(.after(seconds - 2)))
    try #require(scene.send(.hover, after: 5).first == .play(loafBlink))
    // Моргание в обычной буханке остаётся частью прогулки.
    #expect(scene.snapshot.occupation == .stroll)
    #expect(scene.send(.animationFinished(loafBlink)).last == .schedule(.after(seconds - 7)))
    #expect(scene.send(.idlePauseFinished, after: seconds - 7).first == .play(rise))
}

@Test(arguments: [BehaviorSnapshot.Sage.observe, .request], [false, true])
func visitsStopBesideOriginalCursorAndYieldToCare(scene: BehaviorSnapshot.Sage, left: Bool) {
    var game = Scene()
    let visit = WorldEvent.manualActivity(.sage(scene))
    #expect(game.pet.needsCursor(for: visit))
    #expect(game.send(visit, cursor: left ? 0 : 999).contains(.play(stand)))
    #expect(game.snapshot.occupation == .sage)
    game.send(.animationFinished(stand))
    var hungry = game
    hungry.send(.feed)
    #expect(hungry.snapshot.occupation == .meal)
    #expect(
        game.send(.frame(delta: 12), cursor: 500) == [
            .position(x: left ? 96 : 903, y: 20, facesLeft: left), .play(sit), .schedule(.none),
        ])
    let gaze = PetCommand.Animation.idleClip(scene.rawValue)
    #expect(game.send(.animationFinished(sit)).first == .play(gaze))
    #expect(game.snapshot.lastDecision == .manual(.sage(scene)))
    if scene == .request {
        // Голодный или заскучавший кот не отвлекается на взгляд и продолжает молча смотреть.
        #expect(game.send(.hover).isEmpty)
        var stroked = game
        stroked.send(.pet)
        #expect(stroked.snapshot.animation == .idleClip("purr"))
        #expect(game.send(.animationFinished(gaze)).first == .play(.pose(.sit)))
        // Моргание не было потрачено, после просьбы Сенека снова отвечает на наведение.
        #expect(game.send(.hover).first == .play(blink))
    } else {
        #expect(game.send(.hover).first == .play(blink))
        #expect(game.send(.animationFinished(gaze)).isEmpty)
    }
    #expect(game.send(.pickUp(x: 96, y: 40)).first == .play(.pose(.held)))
}

@Test func longLookYieldsToScheduleAndDoesNotReplay() {
    var scene = Scene()
    scene.send(.status, after: 1198)
    let commands = scene.send(.manualActivity(.sage(.longLook)))
    #expect(commands == [.play(.idleClip("longLook")), .schedule(.after(2))])
    var hidden = scene
    hidden.send(.suspend)
    #expect(hidden.send(.resume).first == .play(.pose(.sit)))
    #expect(
        scene.send(.idlePauseFinished, after: 2).first == .play(.transition(from: .sit, to: .sleep))
    )
    #expect(scene.send(.animationFinished(.idleClip("longLook"))).isEmpty)
}

@Test(arguments: [Needs(satiety: 0.30), Needs(mood: 0.40)])
func asksOnlyForAnActiveOwnerOnThisScreen(needs: Needs) {
    var scene = Scene(needs: needs)
    var away = scene
    var elsewhere = scene
    away.choose(cursor: 900, idle: 120)
    elsewhere.choose(cursor: nil)
    for game in [away, elsewhere] {
        #expect(game.snapshot.lastDecision != .spontaneous(.sage(.request)))
    }
    scene.choose(cursor: 900)
    #expect(scene.snapshot.lastDecision == .spontaneous(.sage(.request)))
    #expect(scene.snapshot.animation == stand)
}

@Test func sageRespectsVisitAndRequestBreaksAndLeavesTimeForTheWalk() {
    var rng = TestRandom()
    var brain = Brain(temperament: Temperament(clipsBeforeWalk: 1...1, observationChance: 1))
    func wait(_ seconds: Double) {
        brain.advance(by: seconds)
        _ = brain.choose(
            from: 500, facingLeft: 48...920, facingRight: 80...952,
            needs: Needs(), mood: .serene, localHour: 12, using: &rng)
    }
    func choice(_ needs: Needs, deadline: Double = 60) -> BehaviorSnapshot.Sage? {
        brain.sageChoice(
            needs: needs, mood: Mood(needs: needs), localHour: 12,
            userIdle: 1, distance: 480, untilPhaseChange: deadline, using: &rng)
    }
    let hungry = Needs(satiety: 0.2)
    wait(90)
    #expect(choice(hungry, deadline: 33) == nil)
    #expect(choice(hungry, deadline: 34) == .request)
    brain.beginSage(.request, manual: false)
    wait(599)
    #expect(choice(Needs()) != .observe)
    brain.advance(by: 1)
    #expect(choice(Needs()) == .observe)
    #expect(choice(hungry) == nil)
    brain.advance(by: 900)
    // Запущенный кот не приходит просить ни ласки, ни еды.
    #expect(choice(Needs(satiety: 0.2, mood: 0.1)) == nil)
    #expect(choice(hungry) == .request)
}

@Test func freeSenecaContemplatesLooksAndVisits() {
    var seen = Set<BehaviorSnapshot.Sage>()
    for seed in UInt64(1)...256 {
        var scene = Scene()
        scene.rng = TestRandom(state: seed)
        scene.send(.status, after: 90)
        scene.choose(cursor: 800)
        if case .spontaneous(.sage(let action)) = scene.snapshot.lastDecision {
            seen.insert(action)
        }
        if seen.count == 3 { break }
    }
    #expect(seen == [.contemplate, .longLook, .observe])
}

@Test func lunchCutsShortAVisitAndKeepsTheBowlInCharge() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(12), using: &rng)
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(
            event, elapsed: seconds, cursorX: 900, at: pet.localTime.adding(seconds), using: &rng)
    }
    _ = send(.place(facingLeft: 48...920, facingRight: 80...952, vertical: 20...400, center: 200))
    _ = send(.start(walkingTo: nil))
    let lunch = try #require(pet.sleep.lunch?.lowerBound)
    let delay = lunch.timeIntervalSince(pet.localTime.date)
    _ = send(.manualActivity(.sage(.observe)), after: delay - 2)
    _ = send(.animationFinished(stand))
    #expect(send(.frame(delta: 2), after: 2).contains(.play(sit)))
    #expect(send(.animationFinished(sit)).contains(.play(stand)))
    #expect(pet.isWaitingForLunch)
    _ = send(.animationFinished(stand))
    _ = send(.frame(delta: 4))
    _ = send(.animationFinished(sit))
    #expect(send(.hover).isEmpty)
    #expect(pet.behavior(localHour: 13).occupation == .lunch)
}
