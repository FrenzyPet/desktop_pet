import Foundation
import Testing

@testable import PetCore

private let area = WorldEvent.place(
    facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: 310,
    hiding: .init(left: -48, right: 848))
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let search = PetCommand.Animation.idleClip("searchBall")
private let play = WorldEvent.manualActivity(.ball)

private struct Game {
    var pet = PetSimulation()
    var rng = TestRandom()
    var ball = BallState.stashed
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: 12) }

    init(at time: LocalTime? = nil) {
        if let time { pet = PetSimulation(at: time, using: &rng) }
        send(area)
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(
            event, elapsed: seconds, ball: ball, at: pet.localTime.adding(seconds), using: &rng)
    }

    mutating func reachStash() throws {
        try #require(send(play).contains(.play(stand)))
        #expect(snapshot.lastDecision == .manual(.ball) && snapshot.occupation == .play)
        send(.animationFinished(stand))
        let arrival = send(.frame(delta: 10))
        #expect(arrival.contains(.position(x: -48, y: 20, facesLeft: true)))
        try #require(arrival.contains(.play(search)))
    }

    mutating func fetch() throws {
        try reachStash()
        let turn = send(.animationFinished(search))
        #expect(turn.contains(.position(x: -16, y: 20, facesLeft: false)))
        try #require(turn.contains(.ball(.carry)))
        ball = .moving(x: 2)
    }
}

@Test func soloPlayStartsSpontaneouslyOnlyAfterAFullPause() {
    for seed in UInt64(1)...256 {
        var scene = Game()
        scene.rng = TestRandom(state: seed)
        scene.send(.status, after: 120)
        for i in 0...8 {
            scene.send(.idlePauseFinished)
            if let choice = scene.snapshot.lastDecision {
                if choice == .spontaneous(.ball) {
                    #expect(i >= 5 && scene.snapshot.occupation == .play)
                    #expect(scene.snapshot.animation == stand)
                    return
                }
                break
            }
            scene.send(.animationFinished(scene.snapshot.animation))
        }
    }
    Issue.record("Сенека так и не выбрал мячик")
}

@Test func soloPlayRespectsHoursMoodScheduleAndCooldown() {
    var brain = Brain(
        temperament: Temperament(
            clipsBeforeWalk: 1...1, habitChance: 0, ballChance: 1))
    var rng = TestRandom()
    func wait() {
        _ = brain.choose(
            from: 310, facingLeft: 48...720, facingRight: 80...752, needs: Needs(),
            mood: .serene, localHour: 12, using: &rng)
    }
    func wantsBall(hour: Int = 12, mood: Mood = .content, deadline: Double = 45) -> Bool {
        brain.daytimeChoice(
            needs: Needs(), mood: mood, localHour: hour, space: nil,
            untilPhaseChange: deadline, ballDuration: 45, using: &rng) == .ball
    }
    brain.advance(by: 120)
    #expect(!wantsBall())
    wait()
    #expect(!wantsBall(hour: 8) && !wantsBall(hour: 23) && !wantsBall(deadline: 44))
    #expect(!wantsBall(mood: .hungry) && !wantsBall(mood: .sleepy) && !wantsBall(mood: .aloof))
    #expect(wantsBall(mood: .bored))
    brain.beginDaytimeActivity(.ball, manual: false)
    wait()
    brain.advance(by: 1799)
    #expect(!wantsBall())
    brain.advance(by: 1)
    #expect(wantsBall())
    brain.reset(after: .meal)
    wait()
    #expect(!wantsBall())
}

@Test func soloPlayNeedsRoomAndAnAvailableBallOrStash() {
    var game = Game()
    for ball in [BallState.held, .moving(x: 300)] {
        game.ball = ball
        #expect(game.send(play).isEmpty)
        #expect(!game.snapshot.canPlayBall)
    }
    game.ball = .stashed
    game.send(.place(facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: 310))
    #expect(game.send(play).isEmpty)
    game.send(
        .place(
            facingLeft: 48...240, facingRight: 80...272, vertical: 20...400, center: 160,
            hiding: .init(left: -48, right: 368)))
    #expect(game.send(play).isEmpty && game.snapshot.lastDecision == nil)
    game.send(
        .place(
            facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: 310,
            hiding: .init(right: 848)))
    #expect(game.send(play).contains(.play(stand)))
    game.send(.animationFinished(stand))
    #expect(game.send(.frame(delta: 20)).contains(.position(x: 848, y: 20, facesLeft: false)))
}

@Test func soloPlayReusesTheBallAndFollowsItsActualRoll() throws {
    var game = Game()
    game.ball = .resting(x: 180)
    game.send(play)
    game.send(.animationFinished(stand))
    let approach = game.send(.frame(delta: 10))
    #expect(approach.contains(.position(x: 144, y: 20, facesLeft: false)))
    try #require(approach.contains(.play(.idleClip("watchBall"))))
    let tap = WorldEvent.animationFinished(.idleClip("watchBall"))
    #expect(game.send(tap).contains(.ball(.hit(dx: 90, dy: 90))))
    game.ball = .moving(x: 260)
    #expect(game.send(tap).isEmpty && game.send(.status).isEmpty)
    game.send(.animationFinished(.idleClip("tapBall")))
    #expect(game.send(.frame(delta: 0.125)) == [.position(x: 192, y: 20, facesLeft: false)])
    game.ball = .moving(x: 290)
    let catchBall = game.send(.frame(delta: 0.25))
    #expect(catchBall.contains(.position(x: 254, y: 20, facesLeft: false)))
    #expect(catchBall.contains(.ball(.place(x: 290))))
    game.ball = .resting(x: 290)
    #expect(game.send(.pet).contains(.play(.idleClip("purr"))))
    #expect(game.send(.animationFinished(.idleClip("pinBall"))).isEmpty)
}

@Test func soloPlayStopsWhenTheOwnerTakesOrRemovesTheBall() throws {
    var game = Game()
    try game.reachStash()
    game.ball = .moving(x: 120)
    #expect(
        game.send(.status) == [
            .position(x: -16, y: 20, facesLeft: false), .play(stand), .schedule(.none),
        ])
    #expect(game.send(.animationFinished(search)).isEmpty)
    #expect(game.send(.animationFinished(stand)).contains(.schedule(.frame)))
    #expect(game.send(.frame(delta: 1)) == [.position(x: 32, y: 20, facesLeft: false)])
    #expect(game.send(.frame(delta: 3)).contains(.play(sit)))
    game.send(.animationFinished(sit))
    #expect(game.snapshot.occupation == .idle)

    for sample in [BallState.held, .stashed] {
        var carrying = Game()
        try carrying.fetch()
        carrying.ball = sample
        // На обратном пути сохраняем шаг и направление, не трогаем мячик хозяина.
        #expect(carrying.send(.status).isEmpty)
        #expect(carrying.snapshot.occupation == .stroll)
        #expect(carrying.send(.frame(delta: 1)) == [.position(x: 32, y: 20, facesLeft: false)])
        #expect(carrying.send(.frame(delta: 3)).contains(.play(sit)))
    }
}

@Test func soloPlayWalksOutOfTheStashBeforeLunch() throws {
    var game = Game(at: utc(12))
    let lunch = try #require(game.pet.sleep.lunch?.lowerBound)
    try game.reachStash()
    let turn = game.send(.status, after: lunch.timeIntervalSince(game.pet.localTime.date))
    #expect(turn.contains(.position(x: -16, y: 20, facesLeft: false)))
    #expect(!game.pet.isWaitingForLunch)
    game.send(.animationFinished(stand))
    #expect(game.send(.frame(delta: 1)) == [.position(x: 32, y: 20, facesLeft: false)])
    #expect(game.send(.frame(delta: 3)).contains(.play(sit)))
    game.send(.animationFinished(sit))
    #expect(game.pet.isWaitingForLunch)
}

@Test(arguments: [2.0, 45.2, 115.9, 116.0, 140.0])
func soloPlayKeepsTheBallInReachOnInterruptions(ballX: Double) throws {
    var game = Game()
    try game.fetch()
    game.send(.frame(delta: (ballX - 2) / Walk.speed))
    game.ball = .moving(x: ballX)
    // У левой стены нужны 80 точек для хвоста и ещё 36 от лап до мячика.
    let expected = PetCommand.ball(ballX < 116 ? nil : .drop)
    #expect(game.send(area).isEmpty)
    for event in [
        WorldEvent.feed, .pickUp(x: 10, y: 40), .systemWake,
        .place(
            facingLeft: 48...720, facingRight: 80...752, vertical: 10...400, center: 310,
            hiding: .init(left: -48, right: 848)),
    ] {
        var interrupted = game
        #expect(interrupted.send(event).contains(expected))
        #expect(interrupted.snapshot.occupation != .play)
        #expect(interrupted.send(.status).isEmpty)
    }
    var hidden = game
    hidden.send(.suspend)
    #expect(hidden.send(.resume).contains(expected))
    #expect(hidden.snapshot.occupation == .idle)
    if ballX < 116 { #expect(hidden.snapshot.canPlayBall) }
    #expect(game.send(.status, after: 1200).contains(expected))
    // В зубах мячик на 18 точек впереди лап. Пока хвост снаружи, сначала выходим.
    if ballX - 18 < 80 {
        #expect(game.snapshot.animation == .pose(.walk))
        #expect(game.send(.frame(delta: 4)).contains(.play(sit)))
    }
    #expect(game.snapshot.animation == sit)
    game.send(.animationFinished(sit))
    #expect(game.snapshot.occupation == .sleep)
}

@Test func soloPlayGivesWayToLunchEvenDuringTheChase() throws {
    var game = Game(at: utc(12))
    let start = try #require(game.pet.sleep.lunch?.lowerBound)
    try game.fetch()
    game.send(.frame(delta: 5))
    game.send(.animationFinished(.idleClip("lowerBall")))
    game.ball = .resting(x: 164)
    game.send(.animationFinished(.idleClip("watchBall")))
    game.ball = .moving(x: 240)
    game.send(.animationFinished(.idleClip("tapBall")))
    try #require(game.snapshot.animation == .pose(.chase))
    let commands = game.send(.status, after: start.timeIntervalSince(game.pet.localTime.date))
    #expect(game.pet.isWaitingForLunch && game.snapshot.occupation == .lunch)
    #expect(!commands.contains(.ball(.drop)))
    #expect(commands.contains(.play(stand)))
}
