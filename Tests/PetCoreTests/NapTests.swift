import PetCore
import Testing

private let floor = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 300)
private let curl = PetCommand.Animation.transition(from: .sit, to: .sleep)
private let wake = PetCommand.Animation.transition(from: .sleep, to: .sit)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let purr = PetCommand.Animation.idleClip("purr")
private let land = PetCommand.Animation.transition(from: .fall, to: .sit)
private let protest = PetCommand.Animation.idleClip("aloof")

@Test func napReplacesIdleAndWakesWithoutStartingAWalk() {
    var pet = PetSimulation(offlineFor: 1199.5)
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floor)
    #expect(send(.start(walkingTo: nil)) == [.play(.pose(.sit)), .schedule(.after(0.5))])
    #expect(send(.idlePauseFinished, after: 0.5) == [.play(curl), .schedule(.none)])
    #expect(
        send(.animationFinished(curl), after: 1) == [.play(.pose(.sleep)), .schedule(.after(1799))])
    #expect(pet.isNapping && pet.canPet && !pet.canFeed)
    #expect(send(.autosave, after: 60).isEmpty)
    #expect(send(.idlePauseFinished, after: 1738) == [.schedule(.after(1))])
    #expect(send(.idlePauseFinished, after: 1) == [.play(wake), .schedule(.none)])
    #expect(!pet.isNapping)
    let awake = send(.animationFinished(wake))
    #expect(awake.first == .play(.pose(.sit)))
    #expect(send(.idlePauseFinished, after: 4).first == .play(.idleClip("blink")))
}

@Test func samePoseAfterMissedPhasesStillGetsANewDeadline() {
    var pet = PetSimulation(offlineFor: 1500)
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    #expect(send(.start(walkingTo: nil)) == [.play(.pose(.sleep)), .schedule(.after(1500))])
    var later = pet
    _ = later.handle(.status, elapsed: 1500, using: &rng)
    let untilEvening = 1500 + later.timeUntilTransition
    #expect(send(.idlePauseFinished, after: untilEvening + 1) == [.schedule(.after(1799))])
    #expect(send(.suspend) == [.schedule(.none)])
    #expect(send(.autosave, after: 400).isEmpty)
    #expect(send(.resume, after: 99) == [.schedule(.after(1300))])
    _ = send(.suspend)
    #expect(send(.resume, after: 1300).first == .play(.pose(.sit)))
    _ = send(.suspend)
    let untilNight = pet.timeUntilTransition
    #expect(send(.resume, after: untilNight).first == .play(.pose(.sleep)))
}

@Test func hiddenNapStatusFollowsThePhaseAtRestAndPreservesPausedMeals() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    _ = send(.suspend)
    #expect(send(.status, after: 1200).isEmpty)
    #expect(pet.isNapping)
    #expect(send(.resume).first == .play(.pose(.sleep)))

    // Успел пойти к миске до следующей дремоты.
    _ = send(.systemWake, after: pet.timeUntilTransition)
    let untilNap = pet.timeUntilTransition
    #expect(send(.feed, after: untilNap - 1).contains(.play(stand)))
    _ = send(.animationFinished(stand))
    #expect(send(.frame(delta: 3), after: 3).contains(.play(.eat)))
    _ = send(.suspend)
    #expect(send(.status).isEmpty)
    #expect(pet.sleep.isSleeping && !pet.isNapping)
    #expect(send(.resume) == [.schedule(.none)])
    #expect(!pet.isNapping)
    #expect(send(.animationFinished(.eat)).contains(.play(curl)))
    _ = send(.animationFinished(curl))
    #expect(pet.isNapping)

    _ = send(.suspend)
    #expect(send(.status, after: 2400).isEmpty)
    #expect(!pet.isNapping)
    #expect(send(.resume).first == .play(.pose(.sit)))
}

@Test func napWaitsForMeal() {
    var pet = PetSimulation(offlineFor: 1199)
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    _ = send(.feed)
    #expect(send(.animationFinished(stand), after: 1).first == .play(.pose(.walk)))
    #expect(send(.frame(delta: 3), after: 3).contains(.play(.eat)))
    #expect(!pet.isNapping && pet.sleep.isSleeping)
    #expect(
        send(.animationFinished(.eat), after: 2) == [.bowl(nil), .play(curl), .schedule(.none)])
    #expect(pet.sleep.needs.satiety == 1)
    #expect(send(.animationFinished(curl), after: 1).last == .schedule(.after(1794)))
}

@Test(arguments: [utc(2), utc(14), utc(18)])
func sleepingIgnoresFoodButWelcomesPetting(time: LocalTime) {
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    if !pet.sleep.isSleeping { _ = send(.status, after: pet.timeUntilTransition) }
    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    let remaining = pet.timeUntilTransition
    let before = pet.sleep.needs
    let seed = rng.state
    #expect(pet.isNapping && !pet.canFeed && pet.canPet)
    #expect(send(.feed).isEmpty)
    #expect(pet.isNapping && pet.sleep.needs == before && rng.state == seed)
    #expect(send(.pet).first == .play(wake))
    #expect(!pet.isNapping && !pet.canFeed)
    #expect(send(.animationFinished(wake), after: 1).first == .play(purr))
    #expect(pet.canFeed)
    #expect(send(.animationFinished(purr), after: 2).first == .play(curl))
    #expect(send(.animationFinished(curl), after: 1).last == .schedule(.after(remaining - 4)))
}

@Test func wakingStrokeStartsAFreshSeriesEvenAfterFourStrokes() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(mood: 0.3)), offlineFor: 1199)
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }
    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    for _ in 0..<4 {
        #expect(send(.pet).first == .play(purr))
        _ = send(.animationFinished(purr))
    }
    _ = send(.idlePauseFinished, after: 1)
    _ = send(.animationFinished(curl))
    let mood = pet.sleep.needs.mood
    #expect(send(.pet).first == .play(wake))
    #expect(pet.sleep.needs.mood == mood + 0.1)
    #expect(send(.animationFinished(wake)).first == .play(purr))
}

@Test func pickupFromSleepProtestsOnceAfterLanding() {
    var pet = PetSimulation(offlineFor: 1200)
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    #expect(send(.pickUp(x: 300, y: 0)).first == .play(.pose(.held)))
    _ = send(.drag(x: 300, y: 150))
    #expect(send(.release) == [.play(.pose(.fall)), .schedule(.frame)])
    _ = send(.pickUp(x: 300, y: 150))
    _ = send(.release)
    #expect(send(.frame(delta: 1)).contains(.play(land)))
    #expect(send(.animationFinished(land)).first == .play(protest))
    #expect(send(.animationFinished(protest)).first == .play(curl))
    // Повторный захват до засыпания уже не будит.
    _ = send(.pickUp(x: 300, y: 0))
    _ = send(.release)
    #expect(send(.animationFinished(land)).first == .play(curl))
    #expect(send(.animationFinished(curl)).first == .play(.pose(.sleep)))
}

@Test func pickupAfterGentleWakeCancelsMealWithoutProtest() {
    var pet = PetSimulation(offlineFor: 1200)
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    _ = send(.pet)
    _ = send(.animationFinished(wake))
    #expect(send(.feed).contains(.play(stand)))
    #expect(send(.pickUp(x: 300, y: 0)).contains(.bowl(nil)))
    #expect(send(.animationFinished(stand)).isEmpty)
    _ = send(.release)
    #expect(send(.animationFinished(land)).first == .play(curl))
}

@Test func holdingPastTheEndOfANapCancelsTheProtestEvenIfAnotherNapStarted() {
    var pet = PetSimulation(offlineFor: 1200)
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }
    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    _ = send(.pickUp(x: 300, y: 0))
    _ = send(.suspend)
    _ = send(.status, after: pet.timeUntilTransition)
    _ = send(.resume, after: pet.timeUntilTransition)
    _ = send(.release)
    #expect(send(.animationFinished(land)).first == .play(curl))
}
