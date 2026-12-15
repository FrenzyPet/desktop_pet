import Foundation
import Testing

@testable import PetCore

private let floor = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 20...400, center: 300)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)

@Test(arguments: [false, true])
func onlyFinishingTheSnackIncreasesSatiety(left: Bool) {
    var pet = PetSimulation(facesLeft: left, sleep: SleepCycle(needs: Needs(satiety: 0.1)))
    var rng = TestRandom()
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    _ = send(floor)
    #expect(send(.feed).isEmpty)
    _ = send(.start(walkingTo: nil))
    #expect(pet.canFeed)
    let target = left ? 180.0 : 420.0
    #expect(
        send(.feed) == [
            .bowl(.init(x: target, y: 20, facesLeft: left)), .play(stand), .schedule(.none),
        ])
    #expect(!pet.canFeed)
    #expect(send(.feed).isEmpty)
    #expect(send(.animationFinished(.eat)).isEmpty)
    #expect(send(.animationFinished(stand)) == [.play(.pose(.walk)), .schedule(.frame)])
    #expect(
        send(.frame(delta: 2.5)) == [
            .position(x: target, y: 20, facesLeft: left), .play(.eat), .schedule(.none),
        ])
    #expect(send(.feed).isEmpty)
    #expect(send(.autosave).isEmpty)
    #expect(pet.sleep.mood == .hungry)
    #expect(pet.sleep.needs.satiety == 0.1)

    let finished = send(.animationFinished(.eat))
    #expect(finished.prefix(2) == [.bowl(nil), .play(.pose(.sit))])
    #expect(pet.canFeed)
    #expect(pet.sleep.needs.satiety == 0.2)
    #expect(pet.sleep.mood == .hungry)
    #expect(send(.animationFinished(.eat), after: 60).isEmpty)
    #expect(pet.sleep.needs.satiety < 0.2)
}

@Test(arguments: [false, true])
func pickingUpCancelsMealOnTheWayOrWhileEating(arrived: Bool) {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.2)))
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(floor)
    _ = send(.start(walkingTo: 540))
    _ = send(.animationFinished(stand))
    #expect(send(.feed) == [.bowl(.init(x: 420, y: 20, facesLeft: false))])
    _ = send(.frame(delta: arrived ? 3 : 1))
    #expect(send(.pickUp(x: 360, y: 50)).contains(.bowl(nil)))
    #expect(send(.feed).isEmpty)
    _ = send(.drag(x: 400, y: 180))
    _ = send(.release)
    #expect(send(.feed).isEmpty)
    #expect(send(.animationFinished(.eat)).isEmpty)
    #expect(pet.sleep.needs.satiety == 0.2)
}

@Test func mealTurnsAtEdgeAndTracksFloorAcrossHideAndResize() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }
    _ = send(.place(facingLeft: 48...520, facingRight: 80...552, vertical: 20...400, center: 552))
    _ = send(.start(walkingTo: nil))
    _ = send(.idlePauseFinished)
    #expect(
        send(.feed) == [
            .position(x: 520, y: 20, facesLeft: true), .bowl(.init(x: 400, y: 20, facesLeft: true)),
            .play(stand), .schedule(.none),
        ])
    #expect(send(.animationFinished(.idleClip("blink"))).isEmpty)
    _ = send(.animationFinished(stand))
    _ = send(.suspend)
    #expect(send(.feed).isEmpty)
    #expect(send(.frame(delta: 10)).isEmpty)
    #expect(send(.resume) == [.schedule(.frame)])
    let narrow = WorldEvent.place(
        facingLeft: 450...520, facingRight: 482...552, vertical: 40...400, center: 500)
    #expect(send(narrow).last == .bowl(.init(x: 450, y: 40, facesLeft: true)))
    #expect(send(.frame(delta: 3)).contains(.play(.eat)))
    #expect(send(floor).last == .bowl(.init(x: 450, y: 20, facesLeft: true)))
}

@Test func mealDuringNapSurvivesRestartWithoutResettingPhase() throws {
    var sleep = SleepCycle(needs: Needs(satiety: 0, energy: 0.1))
    var rng = TestRandom()
    _ = sleep.align(at: utc(2), using: &rng)
    sleep.advance(by: 900)
    let before = sleep
    sleep.finishMeal(.snack)
    #expect(sleep.needs.energy == before.needs.energy)
    #expect(sleep.needs.mood == before.needs.mood)
    #expect(sleep.mood == .hungry)
    #expect(sleep.isSleeping)
    sleep.advance(by: 300)
    let data = try JSONEncoder().encode(sleep)
    var restored = try JSONDecoder().decode(SleepCycle.self, from: data)
    #expect(restored.needs == sleep.needs)
    #expect(abs(restored.needs.satiety - (0.1 - 0.025 / 12)) < 1e-12)
    restored.finishMeal(.snack)
    restored.advance(by: 1200)
    _ = restored.align(at: utc(12), using: &rng)
    #expect(!restored.isSleeping)
    #expect(abs(restored.needs.satiety - (0.2 - 0.025 * 1500 / 3600)) < 1e-12)
    restored.advance(by: 600)
    #expect(abs(restored.needs.satiety - (0.2 - 0.025 * 2100 / 3600)) < 1e-12)
}

@Test(arguments: [
    #""fedAt":-1"#, #""fedAt":101"#,
    #""satietyChange":{"at":101,"level":0.5}"#,
    #""satietyChange":{"at":10,"level":1.1}"#,
])
func rejectsMealOutsideElapsedPhaseOrSatietyRange(field: String) {
    let json = """
        {"isSleeping":false,"mood":"serene","elapsed":100,\(field),
         "phaseStart":{"satiety":1,"energy":1,"mood":1}}
        """
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(SleepCycle.self, from: Data(json.utf8))
    }
}

@Test(arguments: [true, false])
func oldSaveKeepsSatietyAtExitAndUsesNewRateAfterward(fed: Bool) throws {
    let json = """
        {"isSleeping":false,"mood":"content","elapsed":900,\(fed ? "\"fedAt\":300," : "")
         "phaseStart":{"satiety":0.5,"energy":1,"mood":1}}
        """
    let old = try JSONDecoder().decode(SleepCycle.self, from: Data(json.utf8))
    let expected = fed ? 1 - 0.125 / 6 : 0.5 - 0.125 / 4
    #expect(abs(old.needs.satiety - expected) < 1e-12)
    var restored = try JSONDecoder().decode(SleepCycle.self, from: JSONEncoder().encode(old))
    restored.advance(by: 3600)
    #expect(abs(restored.needs.satiety - (expected - 0.025)) < 1e-12)
}
