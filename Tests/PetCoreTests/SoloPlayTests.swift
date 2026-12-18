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
    mutating func send(_ event: WorldEvent, after seconds: Double = 0, userIdle: Double = .infinity)
        -> [PetCommand]
    {
        pet.handle(
            event, elapsed: seconds, userIdle: userIdle, ball: ball,
            at: pet.localTime.adding(seconds), using: &rng)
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

private let invitation = PetCommand.Animation.idleClip("inviteBall")
private let spring = PetCommand.Animation.idleClip("springBall")

@Test func invitationLeavesTheBallAtThePawUntilTheOwnerDecides() throws {
    var game = Game()
    game.ball = .resting(x: 346)
    game.send(play)
    game.send(.animationFinished(.idleClip("watchBall")))
    game.ball = .moving(x: 430)
    game.send(.animationFinished(.idleClip("tapBall")))
    try #require(game.send(.frame(delta: 1)).contains(.ball(.place(x: 430))))
    game.ball = .resting(x: 430)
    let invite = game.send(.animationFinished(.idleClip("pinBall")))
    #expect(invite == [.play(invitation), .schedule(.none)])
    var ignored = game
    #expect(ignored.send(.animationFinished(invitation)).contains(.play(.idleClip("swingPaw"))))
    #expect(
        ignored.send(.animationFinished(.idleClip("swingPaw"))).contains(
            .play(.idleClip("smackBall"))))

    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(.pose(.trackBall))))
    #expect(game.snapshot.lastDecision == .sharedBall && game.pet.watchesBall)
    #expect(game.send(.animationFinished(invitation)).isEmpty)
    #expect(game.send(.cursorDart(x: 660)).isEmpty && game.send(.status, after: 12).isEmpty)
    game.ball = .moving(x: 420)
    #expect(game.send(.ballThrown).contains(.play(spring)))
}

@Test func sharedPlayWaitsForLandingTurnsAndAllowsAnotherThrow() throws {
    var game = Game()
    game.ball = .held
    game.send(.ballGrabbed)
    game.ball = .moving(x: 430, height: 190)
    game.send(.ballThrown)
    try #require(game.send(.animationFinished(spring)).contains(.play(.pose(.chase))))
    let above = game.send(.frame(delta: 0.25))
    #expect(
        above == [
            .position(x: 394, y: 20, facesLeft: false), .play(.pose(.trackBall)), .schedule(.frame),
        ])
    game.ball = .moving(x: 412, height: 110)
    #expect(game.send(.frame(delta: 0.1)).isEmpty)
    var intercepted = game
    intercepted.ball = .held
    let hold = intercepted.send(.ballGrabbed)
    guard case .schedule(.after) = hold.last else {
        Issue.record("При перехвате мячика нужно остановить покадровые обновления")
        return
    }
    #expect(intercepted.pet.watchesBall)
    game.ball = .moving(x: 200, height: 30)
    let turn = game.send(.frame(delta: 0.125))
    #expect(turn.contains(.position(x: 346, y: 20, facesLeft: true)))
    #expect(turn.contains(.play(.pose(.chase))))
    game.ball = .moving(x: 200, height: 15)
    let bounce = game.send(.frame(delta: 0.4))
    #expect(bounce == [.position(x: 236, y: 20, facesLeft: true)])
    #expect(game.snapshot.animation == .pose(.chase))
    game.ball = .resting(x: 14)
    #expect(
        game.send(.frame(delta: 1)) == [
            .position(x: 50, y: 20, facesLeft: true), .ball(.place(x: 14)),
            .play(.idleClip("catchBall")), .schedule(.none),
        ])
    #expect(game.send(.status).isEmpty)
    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(.pose(.trackBall))))
    game.ball = .moving(x: 600)
    #expect(game.send(.ballThrown).contains(.play(spring)))
    game.send(.animationFinished(spring))
    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(.pose(.trackBall))))
    #expect(game.send(.frame(delta: 0.5)).isEmpty)
}

@Test func droppingOrRemovingTheBallDoesNotStartAChase() {
    var game = Game()
    game.ball = .held
    game.send(.ballGrabbed)
    for sample in [BallState.stashed, .moving(x: 650, height: 90), .resting(x: 222)] {
        var dropped = game
        dropped.ball = sample
        #expect(dropped.send(.status).contains(.play(.pose(.sit))))
        #expect(!dropped.pet.watchesBall && dropped.snapshot.occupation == .idle)
    }
    for event in [WorldEvent.feed, .pet, .pickUp(x: 310, y: 20), .systemWake, .suspend] {
        var busy = game
        busy.send(event)
        #expect(!busy.pet.watchesBall)
        #expect(busy.snapshot.occupation != .play)
    }
    game.send(.status, after: 1200)
    #expect(game.snapshot.occupation == .sleep)
    game.ball = .moving(x: 430)
    #expect(game.send(.ballThrown).isEmpty)
}

@Test(arguments: [0.0, 120.0])
func spontaneousBallGameInvitesOnlyAPresentOwner(userIdle: Double) throws {
    for seed in UInt64(1)...256 {
        var game = Game()
        game.ball = .resting(x: 346)
        game.rng = TestRandom(state: seed)
        game.send(.status, after: 120)
        for _ in 0...8 {
            game.send(.idlePauseFinished, userIdle: userIdle)
            if game.snapshot.lastDecision != nil { break }
            game.send(.animationFinished(game.snapshot.animation))
        }
        guard game.snapshot.lastDecision == .spontaneous(.ball) else { continue }
        game.send(.animationFinished(.idleClip("watchBall")))
        game.ball = .moving(x: 430)
        game.send(.animationFinished(.idleClip("tapBall")))
        game.send(.frame(delta: 1))
        game.ball = .resting(x: 430)
        game.send(.animationFinished(.idleClip("pinBall")))
        #expect(game.snapshot.animation == (userIdle < 120 ? invitation : .idleClip("swingPaw")))
        return
    }
    Issue.record("Сенека так и не выбрал мячик")
}

@Test func sharedPlayWaitsForSenecaToWalkOutOfTheStash() throws {
    var game = Game()
    try game.fetch()
    game.ball = .held
    #expect(game.send(.ballGrabbed).isEmpty)
    #expect(!game.pet.watchesBall && game.snapshot.occupation == .stroll)
    #expect(game.send(.frame(delta: 1)) == [.position(x: 32, y: 20, facesLeft: false)])
    #expect(game.send(.frame(delta: 3)).contains(.play(sit)))
    #expect(game.send(.animationFinished(sit)).contains(.play(.pose(.trackBall))))
    game.ball = .moving(x: 500)
    #expect(game.send(.ballThrown).contains(.play(spring)))
}

@Test func ballDoesNotInterruptACallToTheBowlOrALunchBreak() throws {
    var game = Game(at: utc(12))
    var fed = game
    fed.send(.feed)
    fed.send(.animationFinished(stand))
    fed.ball = .held
    #expect(fed.send(.ballGrabbed).isEmpty && !fed.pet.watchesBall)
    fed.ball = .moving(x: 600)
    #expect(fed.send(.ballThrown).isEmpty && fed.snapshot.occupation == .meal)

    let lunch = try #require(game.pet.sleep.lunch?.lowerBound)
    game.ball = .held
    game.send(.ballGrabbed)
    game.send(.status, after: lunch.timeIntervalSince(game.pet.localTime.date))
    #expect(game.pet.isWaitingForLunch && !game.pet.watchesBall)
    game.ball = .moving(x: 600)
    #expect(game.send(.ballThrown).isEmpty && game.pet.isWaitingForLunch)
}

@Test(arguments: [false, true], [false, true])
func closeThrowRunsForwardAndTurnsToCatch(atEdge: Bool, mirrored: Bool) throws {
    func mirror(_ x: Double) -> Double { mirrored ? 800 - x : x }
    let start = mirror(atEdge ? 80 : 310)
    let ballX = mirror(atEdge ? 115 : 311)
    let target = mirror(atEdge ? 151 : 275)
    var motion = PetMotion(facesLeft: mirrored)
    motion.place(facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: start)
    motion.start(walkingTo: nil)
    motion.observeBall(.moving(x: ballX))
    motion.joinBallGame(thrown: true)
    motion.animationFinished(spring)
    motion.observeBall(.resting(x: ballX))

    var frames = 0
    while motion.animation == .pose(.chase), frames < 20 {
        let previous = motion.x
        motion.advance(by: 1.0 / 60)
        frames += 1
        #expect(abs(motion.x - previous) <= Walk.runSpeed / 60 + 0.001)
        if motion.animation == .pose(.chase) {
            try #require(motion.facesLeft == (motion.x < previous))
        }
    }
    #expect(frames > 1 && motion.animation == .idleClip("catchBall"))
    #expect(motion.x == target && motion.facesLeft == (ballX < target))
    #expect(motion.ballAction == .place(x: ballX))
}

private let lieDown = PetCommand.Animation.transition(from: .sit, to: .loaf)
private let sitUp = PetCommand.Animation.transition(from: .loaf, to: .sit)

@Test(arguments: [
    PetCommand.Animation.pose(.loaf), .idleClip("loafBlink"), .idleClip("contemplate"),
    .pose(.walk),
])
func sharedPlaySitsBeforeTrackingOrChasing(from pose: PetCommand.Animation) throws {
    var game = Game()
    game.ball = .resting(x: 350)
    if pose == .idleClip("contemplate") {
        game.send(.manualActivity(.sage(.contemplate)))
        game.send(.animationFinished(lieDown))
    } else {
        game.send(.manualActivity(.settle))
        game.send(.animationFinished(stand))
        if pose != .pose(.walk) {
            game.send(.frame(delta: 20))
            game.send(.animationFinished(sit))
            game.send(.animationFinished(lieDown))
            if pose == .idleClip("loafBlink") { game.send(.hover) }
        }
    }
    try #require(game.snapshot.animation == pose)
    let transition = pose == .pose(.walk) ? sit : sitUp
    var direct = game
    direct.ball = .moving(x: 600)
    #expect(direct.send(.ballThrown) == [.play(transition), .schedule(.none)])
    #expect(direct.send(.animationFinished(transition)).contains(.play(spring)))

    game.ball = .held
    try #require(game.send(.ballGrabbed) == [.play(transition), .schedule(.none)])
    #expect(!game.pet.watchesBall && game.send(.status).isEmpty)
    var quick = game
    quick.ball = .moving(x: 310)
    #expect(quick.send(.ballThrown).isEmpty)
    // Мяч успел остановиться, пока Сенека садился.
    quick.ball = .resting(x: 350)
    var grabbedAgain = quick
    grabbedAgain.ball = .held
    #expect(grabbedAgain.send(.ballGrabbed).isEmpty)
    #expect(grabbedAgain.send(.animationFinished(transition)).contains(.play(.pose(.trackBall))))
    var removed = quick
    removed.ball = .stashed
    #expect(removed.send(.status).isEmpty)
    #expect(removed.send(.animationFinished(transition)).contains(.play(.pose(.sit))))
    #expect(quick.send(.animationFinished(transition)).contains(.play(spring)))
    #expect(quick.send(.animationFinished(spring)).contains(.play(.pose(.chase))))
    #expect(quick.send(.frame(delta: 3)).contains(.ball(.place(x: 350))))

    var dropped = game
    dropped.ball = .moving(x: 400)
    #expect(dropped.send(.status).isEmpty)
    #expect(dropped.send(.animationFinished(transition)).contains(.play(.pose(.sit))))
    #expect(game.send(.animationFinished(transition)).contains(.play(.pose(.trackBall))))
    #expect(game.pet.watchesBall)
}
