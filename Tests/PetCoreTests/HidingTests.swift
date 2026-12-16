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
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(event, elapsed: seconds, using: &rng)
    }

    @discardableResult
    mutating func hide() throws -> Double {
        try #require(snapshot.canHide)
        try #require(send(.manualWalk(.hide)).contains(.play(stand)))
        #expect(snapshot.lastDecision == .manual(.hide))
        #expect(send(.animationFinished(stand)).contains(.schedule(.frame)))
        #expect(send(.frame(delta: 10)).contains(.play(sit)))
        let commands = send(.animationFinished(sit))
        try #require(commands.first == .play(.pose(.hide)))
        guard case .schedule(.after(let delay)) = commands.last else {
            Issue.record("Нет таймера возврата")
            return 0
        }
        return delay
    }
}

@Test(arguments: [false, true])
func hidingEndsInOneWalkBackToTheDesktop(left: Bool) throws {
    var game = Game(left: left)
    let delay = try game.hide()
    #expect((120...240).contains(delay))
    #expect(game.snapshot.occupation == .hiding)
    #expect(!game.pet.isSuspended && !game.pet.canPet && game.pet.canFeed)
    #expect(game.send(.pet).isEmpty)
    #expect(game.send(.manualWalk(.walk)).isEmpty)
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

@Test func hideTimerIsShortenedForSleepAndLunch() throws {
    var nap = Game(at: utc(14, 20))
    nap.send(.status, after: nap.pet.timeUntilTransition - 30)
    #expect(try nap.hide() == 30)
    #expect(nap.send(.idlePauseFinished, after: 30).contains(.play(stand)))
    #expect(!nap.pet.isNapping)
    nap.send(.animationFinished(stand))
    #expect(nap.send(.frame(delta: 5)).contains(.play(sit)))
    #expect(nap.send(.animationFinished(sit)).contains(.play(.transition(from: .sit, to: .sleep))))

    var lunch = Game()
    let start = try #require(lunch.pet.sleep.lunch?.lowerBound)
    lunch.send(.status, after: start.timeIntervalSince(lunch.pet.localTime.date) - 25)
    #expect(try lunch.hide() == 25)
    #expect(lunch.send(.idlePauseFinished, after: 25).contains(.play(stand)))
    lunch.send(.animationFinished(stand))
    lunch.send(.frame(delta: 5))
    #expect(
        lunch.send(.animationFinished(sit)).contains(
            .bowl(.init(x: 304, y: 20, facesLeft: true, isEmpty: true))))
    #expect(lunch.pet.isWaitingForLunch && !lunch.snapshot.canHide)
    #expect(lunch.send(.manualWalk(.hide)).isEmpty)
}

@Test(arguments: [false, true])
func callingToFoodReplacesHidingEvenOnTheWayOut(walking: Bool) throws {
    var game = Game()
    if walking {
        game.send(.manualWalk(.hide))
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
    game.send(.manualWalk(.hide))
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
    let dock = WorldEvent.place(
        facingLeft: 48...650, facingRight: 80...682, vertical: 0...400, center: 365,
        hiding: .init(left: -48))
    let commands = game.send(dock)
    #expect(commands.contains(.position(x: 682, y: 0, facesLeft: false)))
    #expect(commands.contains(.play(.pose(.sit))))
    #expect(game.snapshot.canHide)
    #expect(game.send(.manualWalk(.hide)).contains(.position(x: 650, y: 0, facesLeft: true)))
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
