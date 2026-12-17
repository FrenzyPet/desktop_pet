import Testing

@testable import PetCore

private let spring = PetCommand.Animation.transition(from: .sit, to: .run)
private let compose = PetCommand.Animation.transition(from: .run, to: .sit)

private struct Scene {
    var pet = PetSimulation()
    var rng = TestRandom()
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: pet.localTime.hour) }

    init(center: Double = 100, width: Double = 1200) {
        send(
            .place(
                facingLeft: 48...(width - 80), facingRight: 80...(width - 48),
                vertical: 20...400, center: center))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    mutating func run() throws {
        try #require(send(.manualActivity(.zoomies)).contains(.play(spring)))
        try #require(send(.animationFinished(spring)) == [.play(.pose(.run)), .schedule(.frame)])
    }
}

@Test(arguments: BehaviorSnapshot.Habit.allCases)
func daytimeGesturePlaysOnceEvenOnANarrowScreen(gesture: BehaviorSnapshot.Habit) {
    var scene = Scene(width: 180)
    let choice = BehaviorSnapshot.Candidate.habit(gesture)
    let clip = PetCommand.Animation.idleClip(gesture.rawValue)
    #expect(scene.snapshot.blocker == .noRoom)
    #expect(!scene.snapshot.canRun && scene.snapshot.canStart(choice))
    #expect(scene.send(.manualActivity(.zoomies)).isEmpty)
    #expect(scene.send(.manualActivity(choice)) == [.play(clip), .schedule(.none)])
    #expect(scene.snapshot.occupation == .habit && scene.snapshot.lastDecision == .manual(choice))
    #expect(scene.send(.manualActivity(.habit(.scratch))).isEmpty)
    #expect(scene.pet.canFeed && scene.pet.canPet)
    #expect(scene.send(.animationFinished(clip)).first == .play(.pose(.sit)))
    #expect(scene.snapshot.occupation == .idle)
}

@Test(arguments: [WorldEvent.pet, .feed, .pickUp(x: 100, y: 20)])
func careDiscardsDaytimeGesture(event: WorldEvent) {
    var scene = Scene()
    scene.send(.manualActivity(.habit(.wash)))
    scene.send(event)
    let next = scene.snapshot
    #expect(next.occupation == (event == .pet ? .petting : event == .feed ? .meal : .pickup))
    #expect(scene.send(.animationFinished(.idleClip("wash"))).isEmpty)
    #expect(scene.snapshot == next)
}

@Test(arguments: [false, true])
func zoomiesReachTheFarEdgeAndSettle(left: Bool) throws {
    var scene = Scene(center: left ? 1100 : 100)
    try scene.run()
    #expect(scene.snapshot.occupation == .zoomies)
    #expect(scene.pet.canFeed && !scene.pet.canPet)
    #expect(
        scene.send(.frame(delta: 0.5)) == [
            .position(x: left ? 908 : 292, y: 20, facesLeft: left)
        ])
    // На бегу изменилась ширина рабочего стола и высота Dock.
    scene.send(
        .place(facingLeft: 64...1400, facingRight: 96...1432, vertical: 40...400, center: 750))
    #expect(
        scene.send(.frame(delta: 4)) == [
            .position(x: left ? 64 : 1432, y: 40, facesLeft: left),
            .play(compose), .schedule(.none),
        ])
    #expect(scene.snapshot.occupation == .zoomies)
    #expect(scene.send(.animationFinished(compose)).first == .play(.pose(.sit)))
    #expect(scene.snapshot.occupation == .idle)
    #expect(scene.send(.idlePauseFinished).first == .play(.idleClip("blink")))
}

@Test func feedingCannotInterruptTheSpringBeforeZoomies() throws {
    var scene = Scene()
    try #require(scene.send(.manualActivity(.zoomies)).contains(.play(spring)))
    #expect(!scene.pet.canFeed)
    #expect(scene.send(.feed, after: 0.5).isEmpty)
    #expect(scene.snapshot.animation == spring)
    #expect(scene.send(.animationFinished(spring)).first == .play(.pose(.run)))
    #expect(scene.pet.canFeed)
}

@Test func zoomiesYieldToCareAndDoNotReplayAfterPause() throws {
    var scene = Scene()
    try scene.run()
    var fed = scene
    #expect(fed.send(.feed).contains(.play(.pose(.walk))))
    #expect(fed.send(.frame(delta: 1)) == [.position(x: 148, y: 20, facesLeft: false)])
    #expect(fed.send(.frame(delta: 2)).contains(.play(.eat)))
    var held = scene
    #expect(held.send(.pickUp(x: 100, y: 20)).first == .play(.pose(.held)))
    #expect(held.send(.frame(delta: 1)).isEmpty)
    scene.send(.suspend)
    #expect(scene.send(.resume).first == .play(.pose(.sit)))
    #expect(scene.snapshot.occupation == .idle)
}

@Test func pickupAddsHopHeightToRaisedFloorOnlyOnce() throws {
    var scene = Scene()
    try scene.run()
    #expect(
        scene.send(.pickUp(x: 90, y: 120, lift: 20)) == [
            .position(x: 100, y: 40, facesLeft: false), .play(.pose(.held)), .schedule(.none),
        ])
    #expect(scene.send(.drag(x: 90, y: 120)).isEmpty)
    #expect(scene.send(.release) == [.play(.pose(.fall)), .schedule(.frame)])
    #expect(scene.send(.frame(delta: 0.1)) == [.position(x: 100, y: 31, facesLeft: false)])
    #expect(scene.send(.frame(delta: 0.1)).first == .position(x: 100, y: 20, facesLeft: false))
}

@Test(arguments: [BehaviorSnapshot.Candidate.habit(.yawn), .zoomies])
func sleepCancelsDaytimeActivities(choice: BehaviorSnapshot.Candidate) {
    var scene = Scene()
    scene.send(.manualActivity(choice))
    let clip = scene.snapshot.animation
    let curl = PetCommand.Animation.transition(from: .sit, to: .sleep)
    #expect(scene.send(.status, after: 1200).contains(.play(curl)))
    #expect(scene.send(.animationFinished(clip)).isEmpty)
    #expect(!scene.snapshot.canStart(choice))
}

@Test func daytimeChoicesRespectPausesMoodSpaceAndSchedule() throws {
    var brain = Brain(
        temperament: Temperament(
            clipsBeforeWalk: 1...1, habitChance: 1, zoomiesChance: 1))
    var rng = TestRandom()
    func wait() {
        _ = brain.choose(
            from: 100, facingLeft: 0...1200, facingRight: 0...1200,
            needs: Needs(), mood: .serene, localHour: 12, using: &rng)
    }
    func choice(
        hour: Int = 12, mood: Mood = .content, energy: Double = 1,
        x: Double = 100, deadline: Double = 60
    ) -> BehaviorSnapshot.Candidate? {
        brain.daytimeChoice(
            needs: Needs(energy: energy), mood: mood, localHour: hour,
            space: WalkSpace(from: x, left: 0...1200, right: 0...1200),
            untilPhaseChange: deadline, using: &rng)
    }

    brain.advance(by: 120)
    #expect(choice() == nil)
    wait()
    #expect(choice(hour: 23) == nil && choice(hour: 8) == nil)
    #expect(choice(mood: .hungry) == nil && choice(mood: .aloof) == nil)
    #expect(choice(deadline: 4) == nil)
    #expect(choice(energy: 0.79) != .zoomies)
    #expect(choice(x: 600) != .zoomies)
    #expect(choice() == .zoomies)
    brain.beginDaytimeActivity(.zoomies, manual: false)
    wait()
    brain.advance(by: 1799)
    #expect(choice() != .zoomies)
    brain.advance(by: 1)
    #expect(choice() == .zoomies)
    brain.reset(after: .meal)
    wait()
    #expect(choice() != .zoomies)

    brain.wokeUp()
    var last = BehaviorSnapshot.Habit.wash
    var seen = Set<BehaviorSnapshot.Habit>()
    for _ in 0..<32 {
        brain.advance(by: 119)
        #expect(choice() == nil)
        brain.advance(by: 1)
        guard case .habit(let gesture) = choice() else {
            Issue.record("После еды ожидался спокойный жест")
            return
        }
        #expect(gesture != last)
        seen.insert(gesture)
        last = gesture
        brain.beginDaytimeActivity(.habit(gesture), manual: false)
        #expect(brain.lastDecision == .spontaneous(.habit(gesture)))
        wait()
    }
    #expect(seen == Set(BehaviorSnapshot.Habit.allCases))
}

@Test func freeSenecaStartsHabitsAndZoomiesWithoutManualRequests() {
    var gestures = Set<BehaviorSnapshot.Habit>()
    var ran = false
    for seed in UInt64(1)...256 {
        var scene = Scene()
        scene.rng = TestRandom(state: seed)
        scene.send(.status, after: 120)
        for _ in 0...8 {
            scene.send(.idlePauseFinished)
            if scene.snapshot.lastDecision != nil { break }
            scene.send(.animationFinished(scene.snapshot.animation))
        }
        switch scene.snapshot.lastDecision {
        case .spontaneous(.habit(let gesture)):
            #expect(scene.snapshot.animation == .idleClip(gesture.rawValue))
            gestures.insert(gesture)
        case .spontaneous(.zoomies):
            #expect(scene.snapshot.animation == spring)
            ran = true
        default: break
        }
        if ran && gestures.count == BehaviorSnapshot.Habit.allCases.count { break }
    }
    #expect(ran && gestures == Set(BehaviorSnapshot.Habit.allCases))
}
