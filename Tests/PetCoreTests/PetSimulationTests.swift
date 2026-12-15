import PetCore
import Testing

private let floorEvent = WorldEvent.place(
    facingLeft: 50...320, facingRight: 80...350, vertical: 20...400, center: 200)

@Test func walkCommandsOnlyChangeTicksWhenAnimationChanges() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    #expect(send(floorEvent) == [.position(x: 200, y: 20, facesLeft: false)])
    let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
    #expect(
        send(.start(walkingTo: 100)) == [
            .position(x: 200, y: 20, facesLeft: true), .play(stand), .schedule(.none),
        ])
    #expect(send(.animationFinished(stand)) == [.play(.pose(.walk)), .schedule(.frame)])
    #expect(send(.animationFinished(stand)).isEmpty)
    #expect(send(.frame(delta: 0.5)) == [.position(x: 176, y: 20, facesLeft: true)])
    #expect(send(floorEvent).isEmpty)
    #expect(
        send(.frame(delta: 2)) == [
            .position(x: 100, y: 20, facesLeft: true),
            .play(.transition(from: .walk, to: .sit)), .schedule(.none),
        ])
}

@Test(arguments: [WorldEvent.autosave, .status])
func refreshAfterMacSleepUpdatesNeedsWithoutInterruptingFall(event: WorldEvent) {
    var pet = PetSimulation()
    var rng = TestRandom()
    _ = pet.handle(floorEvent, elapsed: 0, using: &rng)
    _ = pet.handle(.pickUp(x: 200, y: 20), elapsed: 0, using: &rng)
    _ = pet.handle(.drag(x: 240, y: 220), elapsed: 0, using: &rng)
    _ = pet.handle(.release, elapsed: 0, using: &rng)

    let night = 8.0 * 3600
    let commands = pet.handle(event, elapsed: night, systemSleep: night, using: &rng)
    #expect(commands.isEmpty)
    #expect(abs(pet.sleep.needs.satiety - 0.85) < 1e-12)
    let frame = pet.handle(.frame(delta: 0.1), elapsed: 0, using: &rng)
    #expect(frame == [.position(x: 240, y: 211, facesLeft: false)])
}

@Test func hiddenTimeAdvancesNeedsWithoutMovingSeneca() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floorEvent)
    #expect(send(.pickUp(x: 210, y: 50)) == [.play(.pose(.held)), .schedule(.none)])
    #expect(send(.drag(x: 250, y: 250)) == [.position(x: 240, y: 220, facesLeft: false)])
    #expect(send(.release) == [.play(.pose(.fall)), .schedule(.frame)])
    #expect(send(.suspend) == [.schedule(.none)])
    #expect(send(.frame(delta: 10), after: 1200).isEmpty)
    #expect(pet.sleep.isSleeping)
    #expect(send(.resume, after: 2400) == [.schedule(.frame)])
    #expect(!pet.sleep.isSleeping)
    #expect(abs(pet.sleep.needs.satiety - 0.975) < 1e-12)
    #expect(send(.resume).isEmpty)
    #expect(send(.frame(delta: 0.1)) == [.position(x: 240, y: 211, facesLeft: false)])
}

@Test func interruptedBlinkCannotRestartIdleTimer() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    let start = send(.start(walkingTo: nil))
    #expect(start.first == .play(.pose(.sit)))
    guard case .schedule(.after(let delay)) = start.last else {
        Issue.record("Сидящий кот должен дождаться первого моргания")
        return
    }
    #expect((3...4.5).contains(delay))
    #expect(send(.start(walkingTo: nil)).isEmpty)
    let blink = PetCommand.Animation.idleClip("blink")
    #expect(send(.idlePauseFinished) == [.play(blink), .schedule(.none)])
    #expect(send(.pickUp(x: 0, y: 0)) == [.play(.pose(.held)), .schedule(.none)])
    #expect(send(.animationFinished(blink)).isEmpty)
    #expect(send(.idlePauseFinished).isEmpty)
}

@Test func hiddenClipCompletionWaitsForResumeToScheduleFrames() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    _ = send(floorEvent)
    _ = send(.start(walkingTo: 300))
    _ = send(.suspend)
    let completion = WorldEvent.animationFinished(.transition(from: .sit, to: .walk))
    #expect(send(completion) == [.play(.pose(.walk))])
    #expect(send(.resume) == [.schedule(.frame)])
}

@Test func hungerDuringPauseChangesGazeAndFeedingInterruptsIt() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.30002)))
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floorEvent)
    _ = send(.start(walkingTo: nil))
    #expect(pet.sleep.mood != .hungry)
    let stare = PetCommand.Animation.idleClip("hungry_stare")
    #expect(send(.idlePauseFinished, after: 4) == [.play(stare), .schedule(.none)])
    #expect(pet.canFeed && pet.canPet)
    let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
    #expect(send(.feed).contains(.play(stand)))
    #expect(send(.animationFinished(stare)).isEmpty)
    _ = send(.animationFinished(stand))
    _ = send(.frame(delta: 3))
    #expect(send(.animationFinished(.eat)).contains(.play(.pose(.sit))))
    // После перекуса чуть меньше 40%, голод ещё не прошёл.
    #expect(pet.sleep.mood == .hungry)
    #expect(abs(pet.sleep.needs.satiety - 0.4) < 0.00001)
}

@Test func aloofGazeTakesPriorityAndFinishesBeforeNap() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.1, mood: 0.1)))
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floorEvent)
    _ = send(.start(walkingTo: nil), after: 1195)
    let gaze = PetCommand.Animation.idleClip("aloof")
    #expect(send(.idlePauseFinished, after: 4) == [.play(gaze), .schedule(.none)])
    #expect(send(.status, after: 1).isEmpty)
    #expect(!pet.isNapping)
    #expect(send(.animationFinished(gaze)).first == .play(.transition(from: .sit, to: .sleep)))
}
