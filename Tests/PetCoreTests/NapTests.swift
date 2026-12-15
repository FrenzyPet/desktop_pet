import PetCore
import Testing

private let floor = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 300)
private let curl = PetCommand.Animation.transition(from: .sit, to: .sleep)
private let wake = PetCommand.Animation.transition(from: .sleep, to: .sit)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)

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
    #expect(pet.isNapping && pet.canPet && pet.canFeed)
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

    _ = send(.feed)
    #expect(send(.animationFinished(wake)).first == .play(stand))
    _ = send(.animationFinished(stand))
    #expect(send(.frame(delta: 3)).contains(.play(.eat)))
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

@Test func napWaitsForMealAndPettingPreservesRemainingTime() {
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
    _ = send(.animationFinished(curl), after: 1)
    #expect(send(.pet).first == .play(wake))
    #expect(!pet.canPet && !pet.isNapping)
    let purr = PetCommand.Animation.idleClip("purr")
    #expect(send(.animationFinished(wake), after: 1).first == .play(purr))
    #expect(send(.animationFinished(purr), after: 2).first == .play(curl))
    #expect(send(.animationFinished(curl), after: 1).last == .schedule(.after(1790)))
    #expect(send(.feed).contains(.play(wake)))
    #expect(send(.animationFinished(wake)).first == .play(stand))
}

@Test func pickupDuringNapCancelsBowlAndWaitsForLanding() {
    var pet = PetSimulation(offlineFor: 1200)
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    _ = send(.feed)
    #expect(send(.pickUp(x: 300, y: 0)).contains(.bowl(nil)))
    #expect(send(.animationFinished(wake)).isEmpty)
    _ = send(.drag(x: 300, y: 150))
    #expect(send(.release) == [.play(.pose(.fall)), .schedule(.frame)])
    let land = PetCommand.Animation.transition(from: .fall, to: .sit)
    #expect(send(.frame(delta: 1)).contains(.play(land)))
    #expect(send(.animationFinished(land)).first == .play(curl))
    #expect(send(.animationFinished(curl)).first == .play(.pose(.sleep)))
}
