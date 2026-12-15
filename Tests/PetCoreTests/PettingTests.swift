import Foundation
import Testing

@testable import PetCore

@Test(arguments: [(14.0, 0.0), (-14.0, 0.0), (0.0, 14.0), (10.0, -10.0)])
func strokeNeedsAnOutwardAndReturnPass(dx: Double, dy: Double) {
    var gesture = PettingGesture(x: 0, y: 0, time: 0)
    #expect(gesture.move(x: dx / 2, y: dy / 2, time: 0.05) == false)
    #expect(gesture.move(x: dx, y: dy, time: 0.1) == false)
    #expect(gesture.move(x: dx / 2, y: dy / 2, time: 0.15) == false)
    #expect(gesture.move(x: 0, y: 0, time: 0.2) == true)
}

@Test(arguments: [(13.0, 14.0), (14.0, 13.0)])
func shortPassInEitherDirectionDoesNotCount(outward: Double, back: Double) {
    var gesture = PettingGesture(x: 0, y: 0, time: 0)
    #expect(gesture.move(x: outward, y: 0, time: 0.1) == false)
    #expect(gesture.move(x: outward - back, y: 0, time: 0.2) == false)
}

@Test func jitterCrossingAndLongGapsDoNotCountAsPetting() {
    var gesture = PettingGesture(x: 0, y: 0, time: 0)
    for i in 1...40 {
        #expect(gesture.move(x: Double(i % 2) * 4, y: 0, time: Double(i) / 100) == false)
    }
    for i in 1...8 {
        #expect(gesture.move(x: Double(i * 5), y: 0, time: 0.4 + Double(i) / 20) == false)
    }
    #expect(gesture.move(x: 40, y: 18, time: 0.9) == false)
    #expect(gesture.move(x: 0, y: 0, time: 1.4) == false)
    #expect(gesture.move(x: 20, y: 0, time: 1.43) == false)
    #expect(gesture.move(x: 0, y: 0, time: 1.46) == false)
    #expect(gesture.move(x: 20, y: 0, time: 1.6) == false)
    #expect(gesture.move(x: 0, y: 0, time: 1.5) == false)
}

private let place = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 300)
private let purr = PetCommand.Animation.idleClip("purr")
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)

private func afterFourStrokes(
    on area: WorldEvent = place, left: Bool = false, using rng: inout TestRandom
) -> PetSimulation {
    var pet = PetSimulation(facesLeft: left, sleep: SleepCycle(needs: Needs(mood: 0.5)))
    _ = pet.handle(area, elapsed: 0, using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    for _ in 0..<4 {
        let commands = pet.handle(.pet, elapsed: 1, using: &rng)
        #expect(commands == [.play(purr), .schedule(.none)])
        #expect(pet.handle(.pet, elapsed: 1, using: &rng).isEmpty)
        _ = pet.handle(.animationFinished(purr), elapsed: 1, using: &rng)
    }
    return pet
}

@Test(arguments: [false, true])
func fifthStrokeInterruptsIdleAndSenecaWalksAwayOnce(left: Bool) throws {
    var rng = TestRandom()
    var pet = afterFourStrokes(left: left, using: &rng)
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(.idlePauseFinished)
    let before = pet.sleep.needs
    #expect(abs(before.mood - (0.9 - 0.05 * 12 / 3600)) < 1e-12)
    #expect(send(.pet) == [.play(stand), .schedule(.none)])
    #expect(!pet.canPet && pet.canFeed)
    #expect(send(.animationFinished(.idleClip("blink"))).isEmpty)
    #expect(send(.pet).isEmpty)
    #expect(send(.animationFinished(stand)) == [.play(.pose(.walk)), .schedule(.frame)])
    #expect(send(.pet).isEmpty)
    #expect(
        send(.frame(delta: 3)) == [
            .position(x: left ? 156 : 444, y: 0, facesLeft: left), .play(sit), .schedule(.none),
        ])
    #expect(send(.animationFinished(sit)).first == .play(.pose(.sit)))
    #expect(pet.canPet)
    #expect(
        pet.sleep.needs
            == Needs(satiety: before.satiety, energy: before.energy, mood: before.mood - 0.05))
    let saved = try JSONEncoder().encode(pet.sleep)
    let restored = try JSONDecoder().decode(SleepCycle.self, from: saved)
    #expect(restored.needs == pet.sleep.needs)
    // Если сразу догнать и снова погладить, Сенека уйдёт обратно к середине экрана.
    #expect(
        send(.pet) == [
            .position(x: left ? 156 : 444, y: 0, facesLeft: !left),
            .play(stand), .schedule(.none),
        ])
}

@Test(arguments: [14.99, 15.0])
func patienceReturnsAfterAQuietBreak(seconds: Double) {
    var rng = TestRandom()
    var pet = afterFourStrokes(using: &rng)
    // Две секунды уже прошли с последнего принятого жеста, включая повтор во время мурчания.
    _ = pet.handle(.autosave, elapsed: 4, using: &rng)
    _ = pet.handle(.suspend, elapsed: 1, using: &rng)
    _ = pet.handle(.resume, elapsed: 5, systemSleep: 5, using: &rng)
    let commands = pet.handle(.pet, elapsed: seconds - 12, using: &rng)
    #expect(commands.first == .play(seconds < 15 ? stand : purr))
}

@Test func pettingLimitTurnsAtEdgeAndAllowsPickup() {
    let edge = WorldEvent.place(
        facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 552)
    var rng = TestRandom()
    var pet = afterFourStrokes(on: edge, using: &rng)
    let commands = pet.handle(.pet, elapsed: 0, using: &rng)
    #expect(commands.first == .position(x: 520, y: 0, facesLeft: true))
    _ = pet.handle(.animationFinished(stand), elapsed: 0, using: &rng)
    let pickup = pet.handle(.pickUp(x: 520, y: 40), elapsed: 0, using: &rng)
    #expect(pickup.contains(.play(.pose(.held))))
    #expect(pet.handle(.frame(delta: 3), elapsed: 3, using: &rng).isEmpty)
}

@Test func pettingLimitWithoutRoomToMoveStillLowersMoodAndRecovers() {
    let narrow = WorldEvent.place(
        facingLeft: 64...64, facingRight: 64...64, vertical: 0...400, center: 64)
    var rng = TestRandom()
    var pet = afterFourStrokes(on: narrow, using: &rng)
    for _ in 0..<20 {
        #expect(pet.handle(.pet, elapsed: 0, using: &rng).isEmpty)
    }
    #expect(pet.sleep.needs.mood == 0)
    #expect(pet.sleep.mood == .aloof)
    #expect(pet.handle(.pet, elapsed: 15, using: &rng).first == .play(purr))
    #expect(pet.sleep.needs.mood == 0.1)
}

@Test func pettingReplacesBlinkOnceAndResumesIdleAfterPurring() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(mood: 0.4)))
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    _ = send(place)
    #expect(send(.pet).isEmpty)
    _ = send(.start(walkingTo: nil))
    _ = send(.idlePauseFinished)
    #expect(pet.sleep.mood == .bored)
    #expect(send(.pet) == [.play(purr), .schedule(.none)])
    #expect(send(.animationFinished(.idleClip("blink"))).isEmpty)
    #expect(send(.pet).isEmpty)
    #expect(send(.idlePauseFinished).isEmpty)
    #expect(pet.sleep.needs.mood == 0.5)
    #expect(pet.sleep.mood == .content)
    let commands = send(.animationFinished(purr))
    #expect(commands.first == .play(.pose(.sit)))
    guard case .schedule(.after) = commands.last else {
        Issue.record("После мурчания должна начаться новая пауза")
        return
    }
    #expect(pet.canPet)
}

@Test func feedingAndPickupInterruptPurringWithoutAnExtraReward() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.2, mood: 0.4)))
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(place)
    _ = send(.start(walkingTo: nil))
    _ = send(.suspend)
    #expect(send(.pet).isEmpty)
    _ = send(.resume)
    _ = send(.pet)
    #expect(pet.sleep.mood == .hungry)
    #expect(send(.feed).contains(.play(stand)))
    #expect(send(.animationFinished(purr)).isEmpty)
    #expect(send(.pet).isEmpty)
    _ = send(.animationFinished(stand))
    #expect(send(.pet).isEmpty)
    _ = send(.frame(delta: 3))
    #expect(send(.pet).isEmpty)
    _ = send(.animationFinished(.eat))
    _ = send(.pet)
    #expect(send(.pickUp(x: 420, y: 40)).contains(.play(.pose(.held))))
    #expect(send(.animationFinished(purr)).isEmpty)
    #expect(send(.pet).isEmpty)
    #expect(pet.sleep.needs.mood == 0.6)
}

@Test func pettingAfterMealPreservesNapAndAllThreeRatesAcrossRestart() throws {
    var sleep = SleepCycle(needs: Needs(satiety: 0, energy: 0.2, mood: 0.96))
    var rng = TestRandom()
    _ = sleep.align(at: utc(2), using: &rng)
    sleep.advance(by: 300)
    sleep.finishMeal(.snack)
    sleep.advance(by: 600)
    let before = sleep
    sleep.pet()
    #expect(sleep.needs.mood == 1)
    #expect(sleep.needs.satiety == before.needs.satiety)
    #expect(sleep.needs.energy == before.needs.energy)
    #expect(sleep.isSleeping == before.isSleeping)
    let data = try JSONEncoder().encode(sleep)
    var restored = try JSONDecoder().decode(SleepCycle.self, from: data)
    #expect(restored.needs == sleep.needs)
    restored.advance(by: 1800)
    _ = restored.align(at: utc(12), using: &rng)
    #expect(!restored.isSleeping)
    #expect(abs(restored.needs.mood - 0.975) < 1e-12)
    #expect(abs(restored.needs.satiety - (0.1 - 0.025 * 2400 / 3600)) < 1e-12)
    var control = before
    control.advance(by: 1800)
    #expect(restored.needs.energy == control.needs.energy)
}

@Test func pettingFromZeroDoesNotChargeForPastMoodDecay() {
    var sleep = SleepCycle(needs: Needs(mood: 0))
    sleep.advance(by: 600)
    sleep.pet()
    #expect(sleep.needs.mood == 0.1)
    sleep.advance(by: 60)
    sleep.pet()
    #expect(abs(sleep.needs.mood - (0.2 - 0.05 / 60)) < 1e-12)
}

@Test(arguments: [(-1, 0.5), (21, 0.5), (10, -0.1), (10, 1.1)])
func invalidMoodChangeIsRejected(time: Int, level: Double) {
    let json = """
        {"isSleeping":false,"mood":"serene","elapsed":20,
         "moodChange":{"at":\(time),"level":\(level)},
         "phaseStart":{"satiety":1,"energy":1,"mood":1}}
        """
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(SleepCycle.self, from: Data(json.utf8))
    }
}
