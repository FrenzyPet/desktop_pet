import Testing

@testable import PetCore

private let floor = WorldEvent.place(
    facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)

private struct Scene {
    var pet = PetSimulation()
    var rng = TestRandom()
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: 12) }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    mutating func start() {
        send(floor)
        send(.start(walkingTo: nil))
    }
}

@Test(arguments: [BehaviorSnapshot.Candidate.walk, .settle])
func manualWalkRunsTheChosenScenarioAndReturnsToIdle(choice: BehaviorSnapshot.Candidate) throws {
    var scene = Scene()
    scene.start()
    #expect(scene.snapshot.blocker == nil)
    #expect(scene.snapshot.lastDecision == nil)
    #expect(scene.send(.manualWalk(choice)).contains(.play(stand)))
    #expect(scene.snapshot.occupation == .stroll)
    #expect(scene.snapshot.lastDecision == .manual(choice))
    #expect(scene.snapshot.blocker == .busy)
    scene.send(.animationFinished(stand))
    #expect(scene.snapshot.animation == .pose(.walk))
    scene.send(.frame(delta: 7))
    #expect(scene.snapshot.animation == sit)
    scene.send(.animationFinished(sit))
    if choice == .settle {
        let lie = PetCommand.Animation.transition(from: .sit, to: .loaf)
        try #require(scene.snapshot.animation == lie)
        let commands = scene.send(.animationFinished(lie))
        #expect(scene.snapshot.animation == .pose(.loaf))
        guard case .schedule(.after(let delay)) = commands.last else {
            Issue.record("Нет таймера буханки")
            return
        }
        #expect((12...30).contains(delay))
        scene.send(.idlePauseFinished(localHour: 12), after: delay)
        scene.send(.animationFinished(.transition(from: .loaf, to: .sit)))
    }
    #expect(scene.snapshot.occupation == .idle)
    #expect(scene.snapshot.blocker == nil)
    #expect(scene.snapshot.lastDecision == .manual(choice))
    #expect(scene.send(.idlePauseFinished(localHour: 12)).contains(.play(.idleClip("blink"))))
}

@Test func debugReadingsFollowTheActualDecisionWithoutChangingIt() throws {
    var observed = Scene()
    observed.start()
    var control = observed
    let day = try #require(observed.snapshot.scores)
    let night = try #require(observed.pet.behavior(localHour: 23).scores)
    #expect(night.settle > day.settle)
    func both(_ event: WorldEvent) {
        let commands = observed.send(event)
        #expect(commands == control.send(event))
        #expect(observed.rng.state == control.rng.state)
    }
    for _ in 0...8 {
        #expect(observed.snapshot.lastDecision == nil)
        both(.idlePauseFinished(localHour: 12))
        if observed.snapshot.animation == stand { break }
        both(.animationFinished(observed.snapshot.animation))
    }
    guard case .automatic(let choice, let scores, let variation) = observed.snapshot.lastDecision
    else {
        Issue.record("Нет результата самостоятельного выбора")
        return
    }
    #expect(scores == day)
    #expect(choice == (scores.settle + variation > scores.walk ? .settle : .walk))
    both(.animationFinished(stand))
    both(.frame(delta: 7))
    both(.animationFinished(sit))
    #expect(
        observed.snapshot.animation
            == (choice == .walk ? .pose(.sit) : .transition(from: .sit, to: .loaf)))
}

@Test func rejectedDebugRequestsPreserveTheScenarioAndRandomSequence() {
    var scene = Scene()
    func check(_ blocker: BehaviorSnapshot.Blocker) {
        let before = scene.snapshot
        let seed = scene.rng.state
        #expect(before.blocker == blocker)
        #expect(scene.send(.manualWalk(.settle)).isEmpty)
        #expect(scene.snapshot == before)
        #expect(scene.rng.state == seed)
    }

    check(.inactive)
    scene.start()
    scene.send(.place(facingLeft: 0...95, facingRight: 0...95, vertical: 0...400, center: 40))
    check(.noRoom)
    scene.send(floor)
    scene.send(.suspend)
    check(.hidden)
    scene.send(.status, after: 1200)
    #expect(scene.snapshot.animation == .pose(.sleep))
    scene.send(.resume)
    check(.asleep)
    scene.send(.systemWake, after: 2400)
    scene.send(.pet)
    #expect(scene.snapshot.occupation == .petting)
    check(.busy)
    scene.send(.feed)
    #expect(scene.snapshot.occupation == .meal)
    check(.busy)
    scene.send(.pickUp(x: 200, y: 20))
    #expect(scene.snapshot.occupation == .pickup)
    check(.busy)

    var scripted = Scene()
    scripted.send(floor)
    scripted.send(.start(walkingTo: 500))
    scene = scripted
    #expect(scene.snapshot.scores == nil)
    check(.scripted)
}

@Test func manualRequestRechecksSleepAndDoesNotDelayIt() {
    var scene = Scene()
    scene.start()
    #expect(scene.snapshot.blocker == nil)
    scene.send(.manualWalk(.walk), after: 1200)
    #expect(scene.snapshot.occupation == .sleep)
    #expect(scene.snapshot.blocker == .asleep)
    #expect(scene.snapshot.lastDecision == nil)
}
