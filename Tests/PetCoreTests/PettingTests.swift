import Foundation
import Testing

@testable import PetCore

@Test(arguments: [(12.0, 0.0), (-13.0, 0.0), (0.0, 12.0), (9.0, -9.0)])
func strokeNeedsAnOutwardAndReturnPass(dx: Double, dy: Double) {
    var gesture = PettingGesture(x: 0, y: 0, time: 0)
    #expect(gesture.move(x: dx / 2, y: dy / 2, time: 0.05) == false)
    #expect(gesture.move(x: dx, y: dy, time: 0.1) == false)
    #expect(gesture.move(x: dx / 2, y: dy / 2, time: 0.15) == false)
    #expect(gesture.move(x: 0, y: 0, time: 0.2) == true)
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
    let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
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
    sleep.advance(by: 300)
    sleep.finishMeal()
    sleep.advance(by: 600)
    let before = sleep
    sleep.pet()
    #expect(sleep.needs.mood == 1)
    #expect(sleep.needs.satiety == before.needs.satiety)
    #expect(sleep.needs.energy == before.needs.energy)
    #expect(sleep.timeUntilTransition == before.timeUntilTransition)
    let data = try JSONEncoder().encode(sleep)
    var restored = try JSONDecoder().decode(SleepCycle.self, from: data)
    #expect(restored.needs == sleep.needs)
    restored.advance(by: 1800)
    #expect(!restored.isSleeping)
    #expect(abs(restored.needs.mood - 0.975) < 1e-12)
    #expect(abs(restored.needs.satiety - (1 - 0.125 * 2400 / 3600)) < 1e-12)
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
