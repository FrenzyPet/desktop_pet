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

    init(at time: LocalTime = utc(13, 30), satiety: Double = 1, mood: Double = 1) {
        let needs = Needs(satiety: satiety, mood: mood)
        let saved = PetState(sleep: SleepCycle(needs: needs), savedAt: time.date)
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

    mutating func pause(after seconds: Double, idle: Double = 0, cursor: Double? = nil)
        -> [PetCommand]
    {
        pet.handle(
            .idlePauseFinished, elapsed: seconds, userIdle: idle, cursorX: cursor,
            at: pet.localTime.adding(seconds), using: &rng)
    }
}

private let hint = PetCommand.Animation.idleClip("bowlTap")

@Test func trillWhenFoodArrivesDuringWalkWithoutChangingClip() {
    var scene = LunchScene()
    scene.pet.trillsEnabled = true
    let start = scene.send(.start(walkingTo: nil))
    #expect(start.contains(empty) && !start.contains(.voice(.food)))
    scene.send(.animationFinished(stand))
    var quiet = scene
    quiet.pet.quietUntil = .distantFuture
    #expect(quiet.send(.feed) == [full])
    #expect(scene.send(.feed) == [full, .voice(.food)])
    #expect(scene.send(.feed).isEmpty)
    #expect(!scene.send(.frame(delta: 3)).contains(.voice(.food)))
}

@Test(arguments: [false, true])
func meowReplacesOnlySomeTapsAndSharesTheirCooldown(enabled: Bool) throws {
    var scene = LunchScene(at: utc(13, 10), satiety: 0.1)
    scene.pet.meowEnabled = enabled
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    let meow = PetCommand.Animation.idleClip("bowlMeow")
    // При нулевом состоянии первое число генератора равно единице.
    scene.rng = TestRandom(state: 0)
    let first = enabled ? meow : hint
    #expect(scene.pause(after: 300) == [.play(first), .schedule(.none)])
    let delay = try #require(scene.pet.sleep.lunchHintRemaining)
    #expect((1200...1800).contains(delay))
    #expect(scene.send(.animationFinished(first)).contains(.play(.pose(.sit))))
    #expect(scene.pause(after: delay - 1).contains(.play(.idleClip("blink"))))
    scene.send(.animationFinished(.idleClip("blink")))
    scene.rng = TestRandom(state: 1)
    #expect(scene.pause(after: 1) == [.play(hint), .schedule(.none)])
}

@Test func lunchTakesPriorityOverGreetingAndDoesNotPostponeIt() throws {
    var scene = LunchScene(at: utc(12))
    scene.send(.start(walkingTo: nil))
    let lunch = try #require(scene.pet.sleep.lunch)
    let delay = lunch.lowerBound.timeIntervalSince(scene.pet.localTime.date)
    _ = scene.pause(after: delay - 5, idle: 600)
    scene.send(.animationFinished(.idleClip("blink")))
    scene.send(.status, after: 5)
    try scene.arrive()
    _ = scene.pause(after: 5, cursor: 120)
    #expect(scene.pet.isWaitingForLunch && scene.pet.behavior(localHour: 13).occupation == .lunch)
    scene.send(.animationFinished(.idleClip("tailTwitch")))
    scene.send(.status, after: lunch.upperBound.timeIntervalSince(scene.pet.localTime.date))
    _ = scene.pause(after: 5, cursor: 120)
    #expect(!scene.pet.isWaitingForLunch && scene.pet.behavior(localHour: 14).lastDecision == nil)
}

@Test(arguments: [120.0, 3600, -1, .infinity, .nan])
func hungrySenecaWaitsQuietlyUntilOwnerReturns(idle: Double) throws {
    var scene = LunchScene(satiety: 0.3)
    scene.pet.meowEnabled = true
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    #expect(scene.pause(after: 299).contains(.play(.idleClip("blink"))))
    scene.send(.animationFinished(.idleClip("blink")))
    #expect(scene.pause(after: 1, idle: idle).contains(.play(.idleClip("tailTwitch"))))
    #expect(scene.pet.sleep.lunchHintRemaining == nil)
    scene.send(.animationFinished(.idleClip("tailTwitch")))
    scene.rng = TestRandom(state: 0)
    let meow = PetCommand.Animation.idleClip("bowlMeow")
    #expect(scene.pause(after: 3, idle: 119.9) == [.play(meow), .schedule(.none)])
    #expect(scene.pet.canFeed && scene.pet.canPet && scene.pet.isWaitingForLunch)
    #expect(scene.send(.animationFinished(meow)).contains(.play(.pose(.sit))))
}

@Test func lunchHintsDependOnSatietyEvenWhenAloof() throws {
    for level in [0.2, 0.5] {
        var scene = LunchScene(satiety: level, mood: 0.1)
        scene.send(.start(walkingTo: nil))
        try scene.arrive()
        let commands = scene.pause(after: 300)
        #expect(scene.pet.sleep.mood == .aloof)
        #expect(commands.contains(.play(level < 0.3 ? hint : .idleClip("aloof"))))
    }
}

@Test func lunchHintCooldownSurvivesPickupAndRestart() throws {
    var scene = LunchScene(at: utc(13, 10), satiety: 0.1)
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    try #require(scene.pause(after: 300).contains(.play(hint)))
    let delay = try #require(scene.pet.sleep.lunchHintRemaining)
    #expect((1200...1800).contains(delay))
    #expect(scene.send(.pickUp(x: 420, y: 20)).contains(.bowl(nil)))
    scene.send(.release)
    scene.send(.animationFinished(.transition(from: .fall, to: .sit)))
    try scene.arrive()
    #expect(!scene.pause(after: 300).contains(.play(hint)))
    let saved = PetState(sleep: scene.pet.sleep, savedAt: scene.pet.localTime.date)
    let data = try JSONEncoder().encode(saved)
    let time = scene.pet.localTime.adding(60)
    scene.pet = PetSimulation(
        saved: try JSONDecoder().decode(PetState.self, from: data), at: time, using: &scene.rng)
    scene.send(floor)
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    #expect(scene.pause(after: delay - 361).contains(.play(.idleClip("blink"))))
    scene.send(.animationFinished(.idleClip("blink")))
    #expect(scene.pause(after: 1).contains(.play(hint)))
}

@Test func feedingCancelsBothPendingAndActiveLunchHints() throws {
    for started in [false, true] {
        var scene = LunchScene(satiety: 0.1)
        scene.send(.start(walkingTo: nil))
        try scene.arrive()
        if started { try #require(scene.pause(after: 300).contains(.play(hint))) }
        #expect(scene.send(.feed) == [full, .play(.eat), .schedule(.none)])
        #expect(scene.pause(after: 301).isEmpty)
        #expect(scene.send(.animationFinished(hint)).isEmpty)
        #expect(scene.send(.animationFinished(.eat)).contains(.bowl(nil)))
        #expect(scene.pet.sleep.lunchHintRemaining == nil)
        #expect(scene.pet.sleep.needs.satiety == 1 && !scene.pet.isWaitingForLunch)
    }
}

@Test(arguments: [0.7, 14.99, 15.0])
func lunchHintLeavesTimeToFeedBeforeTheBreakEnds(secondsLeft: Double) throws {
    var scene = LunchScene(satiety: 0.1)
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    let end = try #require(scene.pet.sleep.lunch?.upperBound)
    let wait = end.timeIntervalSince(scene.pet.localTime.date) - secondsLeft
    let commands = scene.pause(after: wait)
    #expect(commands.contains(.play(hint)) == (secondsLeft >= 15))
    #expect((scene.pet.sleep.lunchHintRemaining != nil) == (secondsLeft >= 15))
}

@Test func lunchHintDoesNotResumeOrOutliveTheBowl() throws {
    var scene = LunchScene(satiety: 0.1)
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    try #require(scene.pause(after: 300).contains(.play(hint)))
    var hidden = scene
    hidden.send(.suspend)
    #expect(hidden.send(.resume, after: 60).contains(.play(.pose(.sit))))
    #expect(hidden.pet.isWaitingForLunch)
    let end = try #require(scene.pet.sleep.lunch?.upperBound)
    let expired = scene.send(.status, after: end.timeIntervalSince(scene.pet.localTime.date))
    #expect(expired.contains(.bowl(nil)) && expired.contains(.play(.pose(.sit))))
    #expect(scene.send(.animationFinished(hint)).isEmpty)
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
    #expect(scene.send(.manualActivity(.walk)).isEmpty)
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

@Test func dayShiftDoesNotInterruptOrRepeatLunch() throws {
    var scene = LunchScene()
    scene.send(.start(walkingTo: nil))
    try scene.arrive()
    let lunch = try #require(scene.pet.sleep.lunch)
    #expect(scene.send(.setDayShift(.late)).isEmpty)
    #expect(scene.pet.isWaitingForLunch && scene.pet.sleep.lunch == lunch)
    scene.send(.status, after: lunch.upperBound.timeIntervalSince(scene.pet.localTime.date))
    #expect(!scene.pet.isWaitingForLunch)
    scene.send(.systemWake, after: utc(15, 30).date.timeIntervalSince(scene.pet.localTime.date))
    #expect(!scene.pet.isWaitingForLunch)
    scene.send(.systemWake, after: 24 * 3600)
    #expect(scene.pet.isWaitingForLunch)
}
