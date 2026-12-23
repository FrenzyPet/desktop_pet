import Foundation
import Testing

@testable import PetCore

private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let area = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 20...400, center: 300,
    hiding: .init(left: -48, right: 648))

private struct Game {
    var pet: PetSimulation
    var rng = TestRandom()
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: pet.localTime.hour) }

    init(left: Bool = false, at time: LocalTime = utc(12)) {
        pet = PetSimulation(facesLeft: left, at: time, using: &rng)
        send(area)
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, idle: Double = .infinity,
        cursor: Double? = nil
    ) -> [PetCommand] {
        pet.handle(
            event, elapsed: seconds, userIdle: idle, cursorX: cursor,
            at: pet.localTime.adding(seconds), using: &rng)
    }

    @discardableResult
    mutating func hide() throws -> Double {
        try #require(snapshot.canHide)
        try #require(send(.manualActivity(.hide)).contains(.play(stand)))
        #expect(snapshot.lastDecision == .manual(.hide))
        #expect(send(.animationFinished(stand)).contains(.schedule(.frame)))
        #expect(send(.frame(delta: 10)).contains(.play(sit)))
        let commands = send(.animationFinished(sit))
        try #require(commands.first == .play(.pose(.hide)))
        guard case .schedule(.after(let delay)) = commands.last else {
            Issue.record("Нет таймера пряток")
            return 0
        }
        return delay
    }

    @discardableResult
    mutating func peek() throws -> Double {
        let pause = try hide()
        try #require((4...7).contains(pause))
        let commands = send(.idlePauseFinished, after: pause)
        try #require(commands.first == .play(.idleClip("peekEars")))
        guard case .schedule(.after(let remaining)) = commands.last else {
            Issue.record("Нет таймера возврата")
            return 0
        }
        return remaining
    }
}

@Test(arguments: [false, true])
func hidingEndsInOneWalkBackToTheDesktop(left: Bool) throws {
    var game = Game(left: left)
    let start = game.pet.localTime.date
    let delay = try game.peek()
    #expect((120...240).contains(delay + game.pet.localTime.date.timeIntervalSince(start)))
    #expect(game.snapshot.occupation == .hiding)
    #expect(!game.pet.isSuspended && !game.pet.canPet && game.pet.canFeed)
    #expect(game.send(.pet).isEmpty)
    #expect(game.send(.manualActivity(.walk)).isEmpty)
    #expect(game.send(.autosave, after: 60).isEmpty)
    #expect(game.send(area).isEmpty)
    #expect(
        game.send(.idlePauseFinished, after: delay - 60) == [
            .position(x: left ? -16 : 616, y: 20, facesLeft: !left), .play(stand), .schedule(.none),
        ])
    game.send(.animationFinished(stand))
    #expect(game.send(area).isEmpty)
    #expect(game.send(.frame(delta: 1)) == [.position(x: left ? 32 : 568, y: 20, facesLeft: !left)])
    #expect(game.send(.frame(delta: 3)).contains(.play(sit)))
    game.send(.animationFinished(sit))
    #expect(game.snapshot.occupation == .idle && game.pet.canPet)
}

@Test func shortFinalPauseKeepsTheTailOutUntilTheOriginalExitTime() throws {
    var game = Game()
    let remaining = try game.peek()
    game.send(.animationFinished(.idleClip("peekEars")), after: 2)
    game.send(.animationFinished(.idleClip("peek")), after: 8)
    let tail = game.send(.animationFinished(.idleClip("retreat")), after: 1)
    guard case .schedule(.after(let pause)) = tail.last else {
        Issue.record("Нет следующей паузы")
        return
    }
    // Запоздалый таймер оставил всего секунду на сценку.
    #expect(pause < remaining - 12)
    #expect(game.send(.idlePauseFinished, after: remaining - 12) == [.schedule(.after(1))])
    #expect(game.snapshot.animation == .pose(.hide))
    #expect(game.send(.idlePauseFinished, after: 1).contains(.play(stand)))
}

@Test func skipsAPeekThatWouldBeCutShortByTheEndOfHidingOrANap() throws {
    var rng = TestRandom()
    let temperament = Temperament(firstPeek: 5...5)
    let short = Hiding(seconds: 19, reason: .game, temperament: temperament, using: &rng)
    let long = Hiding(seconds: 21, reason: .game, temperament: temperament, using: &rng)
    #expect(short.delay() == 19)
    #expect(long.delay() == 5)
    var nap = Game(at: utc(14, 20))
    nap.send(.status, after: nap.pet.timeUntilTransition - 10)
    #expect(try nap.hide() == 10)
    #expect(nap.send(.idlePauseFinished, after: 10).contains(.play(stand)))
}

@Test func hideTimerIsShortenedForSleepAndLunch() throws {
    var nap = Game(at: utc(14, 20))
    nap.send(.status, after: nap.pet.timeUntilTransition - 30)
    let untilNap = try nap.peek()
    #expect(abs(untilNap - nap.pet.timeUntilTransition) < 0.001)
    #expect(nap.send(.idlePauseFinished, after: untilNap).contains(.play(stand)))
    #expect(!nap.pet.isNapping)
    nap.send(.animationFinished(stand))
    #expect(nap.send(.frame(delta: 5)).contains(.play(sit)))
    #expect(nap.send(.animationFinished(sit)).contains(.play(.transition(from: .sit, to: .sleep))))

    var lunch = Game()
    let start = try #require(lunch.pet.sleep.lunch?.lowerBound)
    lunch.send(.status, after: start.timeIntervalSince(lunch.pet.localTime.date) - 25)
    let untilLunch = try lunch.peek()
    #expect(abs(untilLunch - start.timeIntervalSince(lunch.pet.localTime.date)) < 0.001)
    #expect(lunch.send(.idlePauseFinished, after: untilLunch).contains(.play(stand)))
    lunch.send(.animationFinished(stand))
    lunch.send(.frame(delta: 5))
    #expect(
        lunch.send(.animationFinished(sit)).contains(
            .bowl(.init(x: 304, y: 20, facesLeft: true, isEmpty: true))))
    #expect(lunch.pet.isWaitingForLunch && !lunch.snapshot.canHide)
    #expect(lunch.send(.manualActivity(.hide)).isEmpty)
}

@Test(arguments: [false, true])
func callingToFoodReplacesHidingEvenOnTheWayOut(walking: Bool) throws {
    var game = Game()
    if walking {
        game.send(.manualActivity(.hide))
        game.send(.animationFinished(stand))
        game.send(.frame(delta: 7))
    } else {
        try game.hide()
    }
    let commands = game.send(.feed)
    #expect(commands.contains(.bowl(.init(x: 400, y: 20, facesLeft: true))))
    #expect(commands.contains(.position(x: walking ? 604 : 616, y: 20, facesLeft: true)))
    if !walking { game.send(.animationFinished(stand)) }
    #expect(game.send(.idlePauseFinished).isEmpty)
    #expect(game.send(.frame(delta: 5)).contains(.play(.eat)))
    #expect(game.send(.animationFinished(.eat)).contains(.bowl(nil)))
    #expect(game.snapshot.occupation == .idle)
}

@Test func theRouteFollowsTheScreenAndSleepCanInterruptTheLastStep() throws {
    var game = Game(at: utc(14, 20))
    game.send(.manualActivity(.hide))
    game.send(.animationFinished(stand))
    game.send(.frame(delta: 2))
    game.send(
        .place(
            facingLeft: 48...720, facingRight: 80...752, vertical: 0...400, center: 400,
            hiding: .init(left: -48, right: 848)))
    #expect(game.send(.frame(delta: 10)).contains(.position(x: 848, y: 0, facesLeft: false)))
    let commands = game.send(.animationFinished(sit), after: game.pet.timeUntilTransition)
    #expect(commands.contains(.position(x: 816, y: 0, facesLeft: true)))
    #expect(commands.contains(.play(stand)))
    #expect(!game.pet.isNapping)
    game.send(.animationFinished(stand))
    game.send(.frame(delta: 5))
    #expect(game.send(.animationFinished(sit)).contains(.play(.transition(from: .sit, to: .sleep))))
}

@Test func movingTheDockOrPickingUpTheTailAlwaysLeavesTheCatOnScreen() throws {
    var game = Game()
    try game.hide()
    var grabbed = game
    #expect(
        grabbed.send(.pickUp(x: 580, y: 40)).contains(.position(x: 552, y: 20, facesLeft: false)))
    #expect(grabbed.snapshot.occupation == .pickup)
    #expect(grabbed.send(.release).contains(.play(.transition(from: .fall, to: .sit))))
    let wider = WorldEvent.place(
        facingLeft: 48...720, facingRight: 80...752, vertical: 0...400, center: 400,
        hiding: .init(left: -48, right: 848))
    #expect(game.send(wider) == [.position(x: 848, y: 0, facesLeft: false)])
    #expect(game.snapshot.animation == .pose(.hide))
    // Так же и на экране поуже, если прежний отключили.
    var narrower = game
    #expect(narrower.send(area) == [.position(x: 648, y: 20, facesLeft: false)])
    #expect(narrower.snapshot.animation == .pose(.hide))
    let dock = WorldEvent.place(
        facingLeft: 48...650, facingRight: 80...682, vertical: 0...400, center: 365,
        hiding: .init(left: -48))
    let commands = game.send(dock)
    #expect(commands.contains(.position(x: 682, y: 0, facesLeft: false)))
    #expect(commands.contains(.play(.pose(.sit))))
    #expect(game.snapshot.canHide)
    #expect(game.send(.manualActivity(.hide)).contains(.position(x: 650, y: 0, facesLeft: true)))
}

@Test(arguments: [WorldEvent.resume, .systemWake])
func afterAPauseSenecaSleepsInFullView(event: WorldEvent) throws {
    var game = Game(at: utc(14, 20))
    try game.hide()
    if event == .resume { game.send(.suspend) }
    let commands = game.send(event, after: game.pet.timeUntilTransition + 5)
    #expect(commands.contains(.position(x: 552, y: 20, facesLeft: false)))
    #expect(commands.contains(.play(.pose(.sleep))))
    #expect(game.pet.isNapping)
}

@Test(arguments: [0.0, 15, 179, 180])
func anotherOverstrokeHasItsOwnWindow(seconds: Double) {
    var game = Game()
    func purrs() {
        for _ in 0..<4 {
            game.send(.pet)
            game.send(.animationFinished(.idleClip("purr")))
        }
    }
    purrs()
    game.send(.pet)
    #expect(game.snapshot.occupation == .petting)
    game.send(.animationFinished(stand))
    game.send(.frame(delta: 3))
    game.send(.animationFinished(sit))
    game.send(.status, after: seconds)
    if seconds >= 15 { purrs() }
    game.send(.pet)
    if seconds < 180 {
        #expect(game.snapshot.lastDecision == .hiding(.overstimulated))
        #expect(game.snapshot.occupation == .hiding)
    } else {
        #expect(game.snapshot.occupation == .petting)
    }
}

@Test func spontaneousHidingNeedsAFullPauseAndRespectsMoodAndCooldown() {
    var brain = Brain(
        temperament: Temperament(clipsBeforeWalk: 1...1, gameChance: 1, solitudeChance: 1))
    var rng = TestRandom()
    func reason(_ mood: Mood, hour: Int = 12, needs: Needs = Needs()) -> BehaviorSnapshot
        .HidingReason?
    {
        brain.hidingReason(needs: needs, mood: mood, localHour: hour, using: &rng)
    }
    func wait() {
        _ = brain.choose(
            from: 300, facingLeft: 48...520, facingRight: 80...552,
            needs: Needs(), mood: .serene, localHour: 12, using: &rng)
    }
    #expect(reason(.serene) == nil)
    wait()
    #expect(reason(.serene) == .game)
    #expect(reason(.bored) == .game)
    #expect(reason(.aloof) == .solitude)
    #expect(reason(.aloof, needs: Needs(satiety: 0.1)) == nil)
    #expect(reason(.sleepy) == nil && reason(.hungry) == nil)
    #expect(reason(.content, hour: 23) == nil)
    _ = brain.hide(reason: .game, using: &rng)
    wait()
    brain.advance(by: 1199)
    #expect(reason(.content) == nil)
    brain.advance(by: 1)
    #expect(reason(.content) == .game)
    brain.reset(after: .meal)
    wait()
    #expect(reason(.serene) == nil)
}

@Test(arguments: [("reachHigh", 41.0), ("reachLow", 10.0), ("peekAgain", 100.0)])
func senecaDucksOnceAndReachesOnlyIfTheCursorStayedNearby(reply: String, height: Double) throws {
    var game = Game()
    let remaining = try game.peek()
    let watched = PetCommand.Animation.idleClip("peek")
    #expect(game.send(.animationFinished(.idleClip("peekEars")), after: 2).first == .play(watched))
    #expect(game.pet.watchesCursor && !game.pet.canPet && game.pet.canFeed)
    // Изначально рядом, удаляется, стоит, проходит высоко над котом.
    for event in [
        WorldEvent.cursorAtEdge(inset: 10, height: 25),
        .cursorAtEdge(inset: 20, height: 25), .cursorAtEdge(inset: 20, height: 25),
        .cursorAtEdge(inset: 5, height: 130), .cursorAtEdge(inset: -1, height: 25),
        .cursorAtEdge(inset: 48, height: 25),
    ] {
        #expect(game.send(event).isEmpty)
    }
    let duck = PetCommand.Animation.idleClip("duck")
    #expect(
        game.send(.cursorAtEdge(inset: 40, height: 25), after: 1) == [
            .play(duck), .schedule(.after(remaining - 3)),
        ])
    #expect(game.send(.animationFinished(watched)).isEmpty)
    #expect(game.send(.cursorAtEdge(inset: 24, height: height), after: 1).isEmpty)
    #expect(
        game.send(.animationFinished(duck)) == [
            .play(.idleClip(reply)), .schedule(.after(remaining - 4)),
        ])
    #expect(!game.pet.watchesCursor)
    #expect(game.send(.cursorAtEdge(inset: 15, height: 20)).isEmpty)
    #expect(
        game.send(.animationFinished(.idleClip(reply)), after: 2).first
            == .play(.idleClip("retreat")))
    let tail = game.send(.animationFinished(.idleClip("retreat")), after: 1)
    #expect(tail.first == .play(.pose(.hide)))
    guard case .schedule(.after(let delay)) = tail.last else {
        Issue.record("Нет следующей паузы")
        return
    }
    #expect((22...38).contains(delay))
    #expect(
        game.send(.idlePauseFinished, after: delay) == [
            .play(.idleClip("peekEars")), .schedule(.after(remaining - 7 - delay)),
        ])
}

@Test func aloneOrOverstimulatedSenecaKeepsHisTailOut() {
    var rng = TestRandom()
    for reason in [BehaviorSnapshot.HidingReason.solitude, .overstimulated, .game] {
        let hiding = Hiding(seconds: 180, reason: reason, temperament: Temperament(), using: &rng)
        if reason == .game {
            #expect((4...7).contains(hiding.delay()))
        } else {
            #expect(hiding.delay() == 180)
        }
        #expect(!hiding.watchesCursor)
    }
}

@Test func anApproachDuringTheEarTwitchLetsTheFaceAppearBeforeDucking() throws {
    var game = Game()
    try game.peek()
    #expect(game.send(.cursorAtEdge(inset: 88, height: 25)).isEmpty)
    #expect(game.send(.cursorAtEdge(inset: 30, height: 25)).isEmpty)
    #expect(game.send(.animationFinished(.idleClip("peekEars"))).first == .play(.idleClip("duck")))
    game.send(.cursorAtEdge(inset: .infinity, height: 25))
    #expect(game.send(.animationFinished(.idleClip("duck"))).first == .play(.idleClip("peekAgain")))
}

@Test(arguments: [false, true], [false, true])
func onlyPlayingAtTheEdgeCancelsTheGreeting(duringEars: Bool, approaches: Bool) throws {
    var game = Game()
    game.send(.idlePauseFinished, after: 600, idle: 600)
    game.send(.animationFinished(game.snapshot.animation))
    let remaining = try game.peek()
    let ears = WorldEvent.animationFinished(.idleClip("peekEars"))
    if !duringEars { game.send(ears) }
    // В конце клипа оболочка повторно передаёт координаты даже неподвижного курсора.
    game.send(.cursorAtEdge(inset: approaches ? 80 : 20, height: 25))
    game.send(.cursorAtEdge(inset: 20, height: 25))
    if duringEars { game.send(ears) }
    try #require(game.snapshot.animation == .idleClip(approaches ? "duck" : "peek"))
    if approaches {
        game.send(.animationFinished(.idleClip("duck")))
        game.send(.animationFinished(.idleClip("reachHigh")))
    } else {
        game.send(.animationFinished(.idleClip("peek")))
    }
    game.send(.animationFinished(.idleClip("retreat")))
    game.send(.idlePauseFinished, after: remaining)
    game.send(.animationFinished(stand))
    game.send(.frame(delta: 5))
    game.send(.animationFinished(sit))
    try #require(game.snapshot.occupation == .idle)
    game.send(.idlePauseFinished, after: 5, idle: 0, cursor: 300)
    #expect(game.snapshot.lastDecision == (approaches ? .manual(.hide) : .greeting))
}

@Test func withoutAnApproachSenecaWithdrawsAndStillComesBackOnTime() throws {
    var game = Game()
    let remaining = try game.peek()
    game.send(.animationFinished(.idleClip("peekEars")), after: 2)
    #expect(
        game.send(.animationFinished(.idleClip("peek")), after: 8).first
            == .play(.idleClip("retreat")))
    game.send(.animationFinished(.idleClip("retreat")), after: 1)
    #expect(game.send(.idlePauseFinished, after: remaining - 11).contains(.play(stand)))
    #expect(!game.pet.watchesCursor)
}

@Test func peekingStillAllowsPickupFoodAndInterruptions() throws {
    var game = Game()
    try game.peek()
    game.send(.animationFinished(.idleClip("peekEars")))
    let snapshot = game.snapshot
    #expect(game.send(.pet).isEmpty)
    #expect(game.send(area).isEmpty)
    #expect(game.snapshot == snapshot)
    for event in [WorldEvent.pickUp(x: 590, y: 80), .feed, .systemWake, .resume] {
        var copy = game
        if event == .resume { copy.send(.suspend) }
        copy.send(event)
        #expect(!copy.pet.watchesCursor && copy.snapshot.occupation != .hiding)
        #expect(copy.send(.animationFinished(.idleClip("peek"))).isEmpty)
        #expect(copy.send(.cursorAtEdge(inset: 20, height: 25)).isEmpty)
    }
}
