import Testing

@testable import PetCore

private let floor = WorldEvent.place(
    facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let lieDown = PetCommand.Animation.transition(from: .sit, to: .loaf)
private let sitUp = PetCommand.Animation.transition(from: .loaf, to: .sit)
private let curl = PetCommand.Animation.transition(from: .sit, to: .sleep)
private let timer = WorldEvent.idlePauseFinished(localHour: 12)

@Test func activityScoresFollowNeedsLocalHourAndLastEvent() {
    var brain = Brain()
    func score(_ hour: Int, energy: Double = 1, mood: Mood = .content) -> Double {
        let scores = brain.scores(needs: Needs(energy: energy), mood: mood, localHour: hour)
        return scores.settle - scores.walk
    }

    let day = score(12)
    #expect(day > 0)
    #expect(score(9) == day && score(22) == day)
    for hour in [23, 0, 8] { #expect(score(hour) > day) }
    #expect(score(12, energy: 0.4) > day)
    #expect(score(12, mood: .bored) < day)
    brain.reset(after: .meal)
    #expect(score(12) > day)
    brain.reset()
    #expect(score(12) > day)
    brain.reset(after: .settled)
    #expect(score(12) < day)
    brain.reset()
    #expect(score(12) < day)
    brain.reset(after: nil)
    #expect(score(12) == day)
}

@Test(arguments: [Brain.Recent.meal, .settled])
func blockedWalkPreservesRecentEventUntilNextDestination(event: Brain.Recent) throws {
    // Без поправки на событие выбор должен быть противоположным.
    let temperament = Temperament(
        clipsBeforeWalk: 1...1, walkWeight: event == .meal ? 1.4 : 1.0, variation: 0)
    var brain = Brain(temperament: temperament)
    brain.reset(after: event)
    var rng = TestRandom()
    func choose(width: Double) -> (target: Double, loafFor: Double?)? {
        brain.choose(
            from: 40, facingLeft: 0...width, facingRight: 0...width, needs: Needs(),
            mood: .serene, localHour: 12, using: &rng)
    }

    #expect(choose(width: 80) == nil)
    #expect(choose(width: 80) == nil)
    // После неудачной попытки снова ждём одно микродвижение.
    #expect(choose(width: 300) == nil)
    let first = try #require(choose(width: 300))
    #expect((first.loafFor != nil) == (event == .meal))
    #expect(choose(width: 300) == nil)
    let second = try #require(choose(width: 300))
    #expect((second.loafFor != nil) == (event == .settled))
}

@Test func temperamentChangesThePlanWithTheSameRandomSequence() throws {
    func choose(walkWeight: Double) throws -> Double? {
        var brain = Brain(
            temperament: Temperament(
                clipsBeforeWalk: 0...0, loafDuration: 17...17, walkWeight: walkWeight, variation: 0)
        )
        var rng = TestRandom()
        let plan = brain.choose(
            from: 500, facingLeft: 50...920, facingRight: 80...950, needs: Needs(),
            mood: .serene, localHour: 12, using: &rng)
        return try #require(plan).loafFor
    }
    #expect(try choose(walkWeight: 1) == 17)
    #expect(try choose(walkWeight: 2) == nil)
}

/// Сразу после еды при полной энергии бонус к отдыху перевешивает даже крайний разброс.
private struct AfterMeal {
    var pet = PetSimulation()
    var rng = TestRandom()

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    mutating func startStroll(petAfterMeal: Bool = false) throws {
        send(floor)
        send(.start(walkingTo: nil))
        send(.feed)
        send(.animationFinished(stand))
        send(.frame(delta: 3))
        try #require(send(.animationFinished(.eat)).contains(.play(.pose(.sit))))
        if petAfterMeal {
            let purr = PetCommand.Animation.idleClip("purr")
            try #require(send(.pet).contains(.play(purr)))
            try #require(send(.animationFinished(purr)).contains(.play(.pose(.sit))))
        }
        for _ in 0...8 {
            let commands = send(timer)
            if commands.contains(.play(stand)) {
                send(.animationFinished(stand))
                return
            }
            guard case .play(let clip) = commands.first else { break }
            send(.animationFinished(clip))
        }
        Issue.record("Сенека не начал прогулку")
    }

    mutating func lieDownAfterStroll() throws {
        try startStroll()
        try #require(send(.frame(delta: 7)).contains(.play(sit)))
        try #require(send(.animationFinished(sit)) == [.play(lieDown), .schedule(.none)])
    }
}

@Test(arguments: UInt64(1)...8)
func pettingAfterMealPreservesLoafOnNextStroll(seed: UInt64) throws {
    var scene = AfterMeal(rng: TestRandom(state: seed))
    try scene.startStroll(petAfterMeal: true)
    try #require(scene.send(.frame(delta: 7)).contains(.play(sit)))
    #expect(scene.send(.animationFinished(sit)).contains(.play(lieDown)))
}

@Test func loafWaitsForTimerThenReturnsToIdle() throws {
    var scene = AfterMeal()
    try scene.lieDownAfterStroll()
    #expect(scene.send(timer).isEmpty)
    let rest = scene.send(.animationFinished(lieDown))
    #expect(rest.first == .play(.pose(.loaf)))
    guard case .schedule(.after(let delay)) = rest.last else {
        Issue.record("Нет таймера отдыха")
        return
    }
    #expect((12...30).contains(delay))
    #expect(!scene.pet.isNapping && scene.pet.canPet && scene.pet.canFeed)
    #expect(scene.send(.animationFinished(.pose(.loaf))).isEmpty)
    #expect(scene.send(.status, after: 1).isEmpty)
    #expect(scene.send(.autosave).isEmpty)
    #expect(scene.send(timer, after: delay - 1) == [.play(sitUp), .schedule(.none)])
    #expect(scene.send(.animationFinished(sitUp)).first == .play(.pose(.sit)))
}

@Test(arguments: [WorldEvent.feed, .pet])
func careInterruptsLoafAndWaitsForSitUp(event: WorldEvent) throws {
    var scene = AfterMeal()
    try scene.lieDownAfterStroll()
    scene.send(.animationFinished(lieDown))
    let commands = scene.send(event)
    #expect(commands.suffix(2) == [.play(sitUp), .schedule(.none)])
    #expect(!scene.pet.canPet && !scene.pet.canFeed)
    #expect(scene.send(timer).isEmpty)
    #expect(scene.send(.animationFinished(lieDown)).isEmpty)
    let next = event == .feed ? stand : .idleClip("purr")
    #expect(scene.send(.animationFinished(sitUp)).first == .play(next))
}

@Test func pickupDiscardsAllRemainingStepsOfStroll() throws {
    var scene = AfterMeal()
    try scene.lieDownAfterStroll()
    #expect(scene.send(.pickUp(x: 300, y: 20)).first == .play(.pose(.held)))
    #expect(scene.send(.animationFinished(lieDown)).isEmpty)
    #expect(scene.send(timer).isEmpty)
    let land = PetCommand.Animation.transition(from: .fall, to: .sit)
    #expect(scene.send(.release).first == .play(land))
    #expect(scene.send(.animationFinished(land)).first == .play(.pose(.sit)))
    guard case .play(.idleClip) = scene.send(timer).first else {
        Issue.record("После приземления Сенека должен вернуться к микродвижениям")
        return
    }
}

@Test func feedingOnTheWayReplacesTheRestOfStroll() throws {
    var scene = AfterMeal()
    try scene.startStroll()
    guard case .bowl(.some) = scene.send(.feed).first else {
        Issue.record("На прогулке должна появиться миска")
        return
    }
    #expect(scene.send(.frame(delta: 4)).contains(.play(.eat)))
    #expect(scene.send(.animationFinished(.eat)).contains(.play(.pose(.sit))))
}

@Test func sleepReplacesPlannedLoafAtEndOfWalk() throws {
    var scene = AfterMeal()
    try scene.startStroll()
    #expect(scene.send(.frame(delta: 7), after: 1200).contains(.play(sit)))
    #expect(scene.send(.animationFinished(sit)) == [.play(curl), .schedule(.none)])
}

@Test func loafTimerCannotDelaySleep() throws {
    var scene = AfterMeal()
    try scene.lieDownAfterStroll()
    #expect(
        scene.send(.animationFinished(lieDown), after: 1199) == [
            .play(.pose(.loaf)), .schedule(.after(1)),
        ])
    #expect(scene.send(timer, after: 1) == [.play(sitUp), .schedule(.none)])
    #expect(scene.send(.animationFinished(sitUp)) == [.play(curl), .schedule(.none)])
    #expect(scene.send(.animationFinished(curl)).first == .play(.pose(.sleep)))
}

@Test func hiddenLoafResumesInCurrentSleepPhase() throws {
    var scene = AfterMeal()
    try scene.lieDownAfterStroll()
    scene.send(.animationFinished(lieDown))
    scene.send(.suspend)
    #expect(scene.send(.status, after: 1200).isEmpty)
    #expect(scene.pet.isNapping)
    #expect(scene.send(.resume) == [.play(.pose(.sleep)), .schedule(.after(2400))])
}

@Test(arguments: [WorldEvent.resume, .systemWake])
func missedNapCancelsExtraWalk(event: WorldEvent) throws {
    var pet = PetSimulation()
    // При короткой паузе с этим генератором Сенека сразу пойдёт дальше.
    var rng = TestRandom(state: 3)
    @discardableResult
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    send(floor)
    send(.start(walkingTo: nil))
    for _ in 0...8 {
        let commands = send(timer)
        if commands.contains(.play(stand)) { break }
        guard case .play(let clip) = commands.first else { break }
        send(.animationFinished(clip))
    }
    send(.animationFinished(stand))
    send(.frame(delta: 7))
    try #require(send(.animationFinished(sit)).contains(.play(.pose(.sit))))

    var control = pet
    var controlRng = rng
    _ = control.handle(.systemWake, elapsed: 1, systemSleep: 1, using: &controlRng)
    try #require(control.handle(timer, elapsed: 4, using: &controlRng).contains(.play(stand)))

    if event == .resume {
        send(.suspend)
        send(.status, after: 1300)
        #expect(pet.isNapping)
        send(.resume, after: 2300)
    } else {
        _ = pet.handle(.systemWake, elapsed: 3600, systemSleep: 3600, using: &rng)
    }
    guard case .play(.idleClip) = send(timer, after: 4).first else {
        Issue.record("После дремоты Сенека должен начать с микродвижений")
        return
    }
}
