import Foundation
import Testing

@testable import PetCore

private let floor = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 20...400, center: 300)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let empty = PetCommand.bowl(.init(x: 420, y: 20, facesLeft: false, isEmpty: true))
private let full = PetCommand.bowl(.init(x: 420, y: 20, facesLeft: false))

private struct LunchScene {
    var pet: PetSimulation
    var rng = TestRandom()

    init(at time: LocalTime = utc(13, 30), satiety: Double = 1) {
        let saved = PetState(sleep: SleepCycle(needs: Needs(satiety: satiety)), savedAt: time.date)
        pet = PetSimulation(saved: saved, at: time, using: &rng)
        send(floor)
    }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    mutating func arrive() throws {
        try #require(send(.animationFinished(stand)).contains(.play(.pose(.walk))))
        try #require(send(.frame(delta: 3)).contains(.play(sit)))
        try #require(send(.animationFinished(sit)).contains(.play(.pose(.sit))))
    }
}

@Test func scriptedWalkKeepsIdleGesturesAndManualLunchWithoutAnAutomaticBowl() throws {
    var scene = LunchScene(satiety: 0.5)
    scene.send(.start(walkingTo: 400))
    try scene.arrive()
    #expect(!scene.pet.isWaitingForLunch)
    #expect(scene.send(.idlePauseFinished).contains(.play(.idleClip("blink"))))
    #expect(scene.send(.feed).contains(.play(stand)))
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    scene.send(.animationFinished(.eat))
    #expect(scene.pet.sleep.needs.satiety == 1)
}

@Test func evenFullSenecaWaitsAtOneBowlUntilFed() throws {
    var scene = LunchScene()
    #expect(scene.send(.start(walkingTo: nil)) == [empty, .play(stand), .schedule(.none)])
    try scene.arrive()
    #expect(scene.pet.sleep.needs.satiety == 1)
    #expect(scene.pet.isWaitingForLunch && scene.pet.canFeed && scene.pet.canPet)
    #expect(scene.pet.behavior(localHour: 13).blocker == .busy)
    #expect(scene.send(.manualWalk(.walk)).isEmpty)
    // На обычной прогулке за столько пауз кот уже выбрал бы новую цель.
    for _ in 0..<12 {
        guard case .play(.idleClip(let name)) = scene.send(.idlePauseFinished, after: 5).first
        else {
            Issue.record("Сенека ушёл от пустой миски")
            return
        }
        scene.send(.animationFinished(.idleClip(name)))
    }
    #expect(scene.send(.pet).contains(.play(.idleClip("purr"))))
    #expect(scene.send(.feed) == [full, .play(.eat), .schedule(.none)])
    #expect(!scene.pet.isWaitingForLunch && !scene.pet.canFeed)
    #expect(scene.pet.sleep.needs.satiety < 1)
    #expect(scene.send(.animationFinished(.eat)).contains(.bowl(nil)))
    #expect(scene.pet.sleep.needs.satiety == 1)
    #expect(!scene.pet.isWaitingForLunch)
}

@Test func breakfastDoesNotCancelLunchOrMoveTheBowlDuringTheWalk() throws {
    var scene = LunchScene(at: utc(11), satiety: 0.8)
    scene.send(.start(walkingTo: nil))
    scene.send(.feed)
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    scene.send(.animationFinished(.eat))
    #expect(scene.pet.sleep.needs.satiety == 0.9)
    let plan = try #require(scene.pet.sleep.schedule)
    let delay = Double(plan.lunch - 11 * 60) * 60
    scene.send(.suspend)
    #expect(scene.send(.resume, after: delay - 1) == [.schedule(.after(1))])
    let waiting = scene.send(.idlePauseFinished, after: 1)
    #expect(waiting.first == .bowl(.init(x: 540, y: 20, facesLeft: false, isEmpty: true)))
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 1))
    #expect(scene.send(.feed) == [.bowl(.init(x: 540, y: 20, facesLeft: false))])
    #expect(scene.send(.frame(delta: 2)).contains(.play(.eat)))
    scene.send(.animationFinished(.eat))
    #expect(scene.pet.sleep.needs.satiety == 1)
}

@Test(arguments: [utc(11), utc(16), utc(21)])
func mealsOutsideLunchAreSnacks(time: LocalTime) {
    var scene = LunchScene(at: time, satiety: 0.35)
    scene.send(.start(walkingTo: nil))
    for level in [0.45, 0.55] {
        scene.send(.feed)
        scene.send(.animationFinished(stand))
        scene.send(.frame(delta: 3))
        scene.send(.animationFinished(.eat))
        #expect(abs(scene.pet.sleep.needs.satiety - level) < 1e-12)
    }
    #expect(scene.pet.sleep.lastLunchDay == nil)
}

@Test(arguments: [true, false])
func servingTimeDecidesPortionAcrossEndOfBreak(beforeEnd: Bool) throws {
    var scene = LunchScene(satiety: 0.4)
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    let plan = try #require(scene.pet.sleep.schedule)
    let remaining = Double(plan.lunchEnd - (13 * 60 + 30)) * 60
    let before = scene.pet.sleep.needs.satiety
    if beforeEnd {
        #expect(scene.send(.feed, after: remaining - 1).contains(.play(.eat)))
        scene.send(.animationFinished(.eat), after: 2)
        #expect(scene.pet.sleep.needs.satiety == 1)
    } else {
        #expect(scene.send(.idlePauseFinished, after: remaining).contains(.bowl(nil)))
        #expect(!scene.pet.isWaitingForLunch)
        #expect(scene.send(.feed).contains(.play(stand)))
        scene.send(.animationFinished(stand))
        scene.send(.frame(delta: 3))
        scene.send(.animationFinished(.eat))
        #expect(
            abs(scene.pet.sleep.needs.satiety - (before - 0.025 * remaining / 3600 + 0.1)) < 1e-12)
    }
}

@Test func pickupCancelsLunchAndOnlyFinishedLunchSurvivesRestart() throws {
    var scene = LunchScene(satiety: 0.3)
    scene.send(.start(walkingTo: nil))
    scene.send(.feed)
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    #expect(scene.send(.pickUp(x: 420, y: 20)).contains(.bowl(nil)))
    scene.send(.animationFinished(.eat))
    #expect(scene.pet.sleep.needs.satiety == 0.3 && scene.pet.sleep.lastLunchDay == nil)
    scene.send(.release)
    scene.send(.animationFinished(.transition(from: .fall, to: .sit)))
    #expect(scene.pet.isWaitingForLunch)
    scene.send(.feed)
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    scene.send(.animationFinished(.eat))
    let state = PetState(sleep: scene.pet.sleep, savedAt: scene.pet.localTime.date)
    let saved = try JSONDecoder().decode(PetState.self, from: JSONEncoder().encode(state))
    var rng = TestRandom()
    var pet = PetSimulation(saved: saved, at: utc(13, 31), using: &rng)
    _ = pet.handle(floor, elapsed: 0, using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(!pet.isWaitingForLunch)
    #expect(abs(pet.sleep.needs.satiety - (1 - 0.025 / 60)) < 1e-12)
    _ = pet.handle(.status, elapsed: 86400 - 60, using: &rng)
    #expect(pet.isWaitingForLunch)
    #expect(abs(pet.sleep.needs.satiety - 0.4) < 1e-12)
    _ = pet.handle(.status, elapsed: 4 * 3600, using: &rng)
    #expect(!pet.isWaitingForLunch)
    #expect(abs(pet.sleep.needs.satiety - 0.3) < 1e-12)
}

@Test func hiddenApproachDoesNotResumeAfterLunch() {
    var scene = LunchScene()
    scene.send(.start(walkingTo: nil))
    scene.send(.animationFinished(stand))
    scene.send(.suspend)
    let resume = scene.send(.resume, after: 3600)
    #expect(resume.contains(.bowl(nil)) && resume.contains(.play(.pose(.sit))))
    #expect(!scene.pet.isWaitingForLunch && scene.pet.canFeed)
    #expect(scene.pet.sleep.needs.satiety == 0.975)
}

@Test func snackServedJustBeforeLunchStaysASnack() throws {
    var scene = LunchScene(at: utc(12), satiety: 0.5)
    let plan = try #require(scene.pet.sleep.schedule)
    let delay = Double(plan.lunch - 12 * 60) * 60
    scene.send(.start(walkingTo: nil))
    scene.send(.feed, after: delay - 1)
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    scene.send(.animationFinished(.eat), after: 2)
    #expect(scene.pet.isWaitingForLunch)
    #expect(abs(scene.pet.sleep.needs.satiety - (0.6 - 0.025 * (delay + 1) / 3600)) < 1e-12)
}
