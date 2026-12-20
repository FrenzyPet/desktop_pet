import Foundation
import Testing

@testable import PetCore

private let area = WorldEvent.place(
    facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: 310,
    hiding: .init(left: -48, right: 848))
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let search = PetCommand.Animation.idleClip("searchBall")
private let play = WorldEvent.manualActivity(.ball(.classic))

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
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, userIdle: Double = .infinity,
        cursorX: Double? = nil
    )
        -> [PetCommand]
    {
        pet.handle(
            event, elapsed: seconds, userIdle: userIdle, cursorX: cursorX, ball: ball,
            at: pet.localTime.adding(seconds), using: &rng)
    }

    mutating func reachStash() throws {
        try #require(send(play).contains(.play(stand)))
        #expect(snapshot.lastDecision == .manual(.ball(.classic)) && snapshot.occupation == .play)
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
                if case .spontaneous(.ball) = choice {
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
            clipsBeforeWalk: 1...1, habitChance: 0, ballChance: 1, boredBallChance: 1))
    var rng = TestRandom()
    func wait() {
        _ = brain.choose(
            from: 310, facingLeft: 48...720, facingRight: 80...752, needs: Needs(),
            mood: .serene, localHour: 12, using: &rng)
    }
    let plan = SoloPlay(
        ball: .resting(x: 346), stash: nil, from: 310, left: 48...720, right: 80...752)
    func wantsBall(
        hour: Int = 12, mood: Mood = .content, deadline: Double = 24, invite: Bool = false
    ) -> Bool {
        if case .ball = brain.daytimeChoice(
            needs: Needs(), mood: mood, localHour: hour, space: nil,
            untilPhaseChange: deadline, ball: plan, invite: invite, using: &rng)
        {
            return true
        }
        return false
    }
    brain.advance(by: 120)
    #expect(!wantsBall())
    wait()
    #expect(!wantsBall(hour: 8) && !wantsBall(hour: 23) && !wantsBall(deadline: 23))
    #expect(!wantsBall(mood: .hungry) && !wantsBall(mood: .sleepy) && !wantsBall(mood: .aloof))
    #expect(!wantsBall(deadline: 28, invite: true) && wantsBall(deadline: 29, invite: true))
    #expect(wantsBall(mood: .bored, deadline: 14) && !wantsBall(mood: .bored, deadline: 13))
    brain.beginDaytimeActivity(.ball(.classic), manual: false)
    wait()
    brain.advance(by: 1799)
    #expect(!wantsBall())
    brain.advance(by: 1)
    #expect(wantsBall())
    brain.reset(after: .meal)
    wait()
    #expect(!wantsBall())
}

@Test func soloPlayMatchesEnergyMoodAndTimeLeft() {
    var temperament = Temperament(
        ballChance: 1, boredBallChance: 1, tiredBallChance: 1, kittenChance: 1)
    var rng = TestRandom()
    func game(_ mood: Mood, energy: Double = 1, canRun: Bool = true, time: Double = 27)
        -> BehaviorSnapshot.BallGame?
    {
        temperament.ballGame(mood: mood, energy: energy, canRun: canRun, time: time, using: &rng)
    }
    #expect(game(.bored) == .lazy)
    #expect(game(.content, energy: 0.54) == .lazy)
    #expect(game(.content, energy: 0.55) == .classic)
    #expect(game(.serene, canRun: false) == .lazy)
    #expect(game(.serene, energy: 0.79) == .classic)
    #expect(game(.serene, time: 26) == .classic)
    #expect(game(.serene, energy: 0.8) == .kitten)
    temperament.kittenChance = 0
    #expect(game(.serene) == .classic)
    temperament.tiredBallChance = 0
    #expect(game(.bored, energy: 0.5) == nil)
    #expect(game(.bored) == .lazy)
}

@Test func soloPlayWalksAfterANudgeAndSitsBeforeTracking() {
    var game = Game()
    game.ball = .resting(x: 346)
    game.send(.manualActivity(.ball(.lazy)))
    let nudge = game.send(.animationFinished(.idleClip("watchBall")))
    #expect(nudge.contains(.ball(.hit(dx: 40, dy: 0))))
    game.ball = .resting(x: 378)
    #expect(game.send(.animationFinished(.idleClip("nudgeBall"))).contains(.play(.pose(.walk))))
    #expect(game.send(.frame(delta: 0.5)) == [.position(x: 334, y: 20, facesLeft: false)])
    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(sit)))
    #expect(game.send(.animationFinished(sit)).contains(.play(.pose(.trackBall))))
    game.ball = .moving(x: 440)
    #expect(game.send(.ballThrown).contains(.play(spring)))
}

@Test func soloPlayCancelsTheNextBatWhenTheOwnerTakesTheBall() {
    var game = Game()
    game.ball = .resting(x: 346)
    game.send(.manualActivity(.ball(.kitten)))
    game.send(.animationFinished(.idleClip("watchBall")))
    game.ball = .moving(x: 430)
    game.send(.animationFinished(.idleClip("batBall")))
    game.send(.frame(delta: 1))
    game.ball = .resting(x: 430)
    game.send(.animationFinished(.idleClip("quickPin")))
    let swing = PetCommand.Animation.idleClip("quickSwing")
    #expect(game.send(.animationFinished(invitation)).contains(.play(swing)))
    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(.pose(.trackBall))))
    #expect(game.send(.animationFinished(swing)).isEmpty)
    #expect(game.pet.watchesBall)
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
    #expect(game.snapshot.canStart(.ball(.lazy)))
    #expect(!game.snapshot.canStart(.ball(.kitten)))
    game.send(
        .place(
            facingLeft: 48...720, facingRight: 80...752, vertical: 20...400, center: 310,
            hiding: .init(right: 848)))
    #expect(game.send(play).contains(.play(stand)))
    game.send(.animationFinished(stand))
    #expect(game.send(.frame(delta: 20)).contains(.position(x: 848, y: 20, facesLeft: false)))
}

@Test func soloPlayLeavesRoomForEitherPawAtBothEdges() {
    // Экран шириной 300 точек начинается на x=100.
    let left = 148.0...320.0
    let right = 180.0...352.0
    func plan(_ x: Double) -> SoloPlay? {
        SoloPlay(ball: .resting(x: x), stash: nil, from: 250, left: left, right: right)
    }
    #expect(plan(215.9) == nil && plan(284.1) == nil)
    #expect(plan(216)?.facesLeft == false && plan(284)?.facesLeft == true)
    #expect(plan(250)?.canRun == false)
    for facesLeft in [false, true] {
        let x = facesLeft ? 286.0 : 214.0
        let nudge = BallStep.nudge.action(at: x, facesLeft: facesLeft, left: left, right: right)
        #expect(nudge == .hit(dx: facesLeft ? -34 : 34, dy: 0))
    }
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
    // Ожидание приземления — часть погони. После смены размера ловим на новом расстоянии.
    var resized = game
    let smaller = WorldEvent.place(
        facingLeft: 24...760, facingRight: 40...776, vertical: 20...448, center: 400,
        hiding: .init(left: -24, right: 824), size: .small)
    #expect(resized.send(smaller).isEmpty)
    resized.ball = .resting(x: 412)
    #expect(resized.send(.frame(delta: 0.1)).contains(.play(.idleClip("catchThrow"))))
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
            .play(.idleClip("catchThrow")), .schedule(.none),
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
        guard game.snapshot.lastDecision == .spontaneous(.ball(.classic)) else { continue }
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
    #expect(frames > 1 && motion.animation == .idleClip("catchThrow"))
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

private let caughtThrow = WorldEvent.animationFinished(.idleClip("catchThrow"))
private let liftBall = PetCommand.Animation.idleClip("liftBall")
private let lowerBall = PetCommand.Animation.idleClip("lowerBall")
private let delivered = PetCommand.Animation.idleClip("deliverBall")

extension Game {
    mutating func catchThrow(at x: Double) throws {
        ball = .moving(x: x)
        send(.ballThrown)
        send(.animationFinished(spring))
        ball = .resting(x: x)
        try #require(send(.frame(delta: 3)).contains(.ball(.place(x: x))))
        try #require(pet.needsCursor(for: caughtThrow))
    }
}

@Test func fetchUpdatesItsDestinationAndStopsAtTheLastVisibleCursor() throws {
    var game = Game()
    try game.catchThrow(at: 620)
    #expect(
        game.send(caughtThrow, cursorX: 160) == [
            .ball(.carry), .play(liftBall), .schedule(.none),
        ])
    game.ball = .moving(x: 602, height: 20)
    #expect(
        game.send(.animationFinished(liftBall)) == [
            .position(x: 584, y: 20, facesLeft: true), .play(.pose(.fetch)), .schedule(.frame),
        ])
    let frame = WorldEvent.frame(delta: 1)
    #expect(game.pet.needsCursor(for: frame) && !game.pet.canPet)
    #expect(game.send(frame, cursorX: 240) == [.position(x: 464, y: 20, facesLeft: true)])
    #expect(
        game.send(.frame(delta: 3)) == [
            .position(x: 276, y: 20, facesLeft: true), .play(lowerBall), .schedule(.none),
        ])
    #expect(!game.pet.needsCursor(for: frame))
    game.ball = .moving(x: 242)
    #expect(
        game.send(.animationFinished(lowerBall)) == [
            .ball(.place(x: 240)), .play(delivered), .schedule(.none),
        ])
    game.ball = .resting(x: 240)
    #expect(game.send(.animationFinished(delivered)).contains(.play(.pose(.sit))))
    #expect(game.snapshot.occupation == .idle)
    game.ball = .held
    #expect(game.send(.ballGrabbed).contains(.play(.pose(.trackBall))))
}

@Test func resizingDuringFetchStillDeliversToTheCursor() throws {
    var game = Game()
    try game.catchThrow(at: 620)
    game.send(caughtThrow, cursorX: 200)
    game.ball = .moving(x: 602, height: 20)
    game.send(.animationFinished(liftBall))
    game.send(.frame(delta: 1))
    let resize = WorldEvent.place(
        facingLeft: 72...680, facingRight: 120...728, vertical: 20...352, center: 400,
        hiding: .init(left: -72, right: 872), size: .large)
    #expect(game.send(resize).isEmpty)
    #expect(game.send(.frame(delta: 3)).contains(.position(x: 254, y: 20, facesLeft: true)))
    #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: 200))))
}

@Test(arguments: [false, true], [0.0, 200.0])
func resizingWhileLoweringKeepsTheFetchDestination(left: Bool, cursor: Double) throws {
    func mirror(_ x: Double) -> Double { left ? x : 800 - x }
    var game = Game()
    try game.catchThrow(at: mirror(620))
    game.send(caughtThrow, cursorX: mirror(200))
    game.ball = .moving(x: mirror(602), height: 20)
    game.send(.animationFinished(liftBall))
    game.send(.frame(delta: 5), cursorX: mirror(cursor))
    try #require(game.snapshot.animation == lowerBall)

    let resize = WorldEvent.place(
        facingLeft: 24...760, facingRight: 40...776, vertical: 20...448, center: 400,
        hiding: .init(left: -24, right: 824), size: .small)
    // У самого края оставляем место для носа. При 1× мячик всё ещё можно взять.
    let drop = max(6, cursor)
    #expect(game.send(resize) == [.position(x: mirror(drop + 18), y: 20, facesLeft: left)])
    #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: mirror(drop)))))
}

@Test func fetchTurnsOnceAndDoesNotChaseTheCursorBackAndForth() throws {
    var game = Game()
    try game.catchThrow(at: 620)
    game.send(caughtThrow, cursorX: 200)
    game.ball = .moving(x: 566, height: 20)
    game.send(.animationFinished(liftBall))
    game.send(.frame(delta: 1))
    #expect(
        game.send(.frame(delta: 0.5), cursorX: 700) == [
            .position(x: 524, y: 20, facesLeft: false)
        ])
    // Даже после разворота можно пройти за близкий курсор и положить мячик с другой стороны.
    var close = game
    #expect(close.send(.frame(delta: 0.5), cursorX: 540).contains(.play(lowerBall)))
    #expect(close.send(.animationFinished(lowerBall)).contains(.ball(.place(x: 540))))
    #expect(game.send(.frame(delta: 0.5), cursorX: 110).contains(.play(lowerBall)))
    #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: 560))))
}

@Test(arguments: [false, true])
func fetchPlacesCloseThrowsUnderTheCursor(mirrored: Bool) throws {
    func mirror(_ x: Double) -> Double { mirrored ? 800 - x : x }
    for (caught, cursor) in [(620.0, 580.0), (620, 600), (14, 70), (14, 55)] {
        var game = Game()
        try game.catchThrow(at: mirror(caught))
        let goal = mirror(cursor)
        try #require(game.send(caughtThrow, cursorX: goal).contains(.play(liftBall)))
        game.ball = .moving(x: mirror(caught > 310 ? caught - 18 : caught + 18), height: 20)
        game.send(.animationFinished(liftBall))
        for _ in 0..<120 where game.snapshot.animation == .pose(.fetch) {
            game.send(.frame(delta: 1.0 / 60), cursorX: goal)
        }
        try #require(game.snapshot.animation == lowerBall)
        #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: goal))))
    }
}

@Test(arguments: [false, true])
func fetchCanPlaceTheBallJustBehindSeneca(mirrored: Bool) throws {
    func mirror(_ x: Double) -> Double { mirrored ? 800 - x : x }
    for goal in [500.0, 490.0] {
        var game = Game()
        try game.catchThrow(at: mirror(620))
        game.send(caughtThrow, cursorX: mirror(200))
        game.ball = .moving(x: mirror(602), height: 20)
        game.send(.animationFinished(liftBall))
        game.send(.frame(delta: 1))
        let arrival = game.send(.frame(delta: 0.25), cursorX: mirror(goal))
        #expect(arrival.contains(.position(x: mirror(goal - 36), y: 20, facesLeft: mirrored)))
        try #require(game.snapshot.animation == lowerBall)
        #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: mirror(goal)))))
    }
}

@Test(arguments: [false, true])
func fetchKeepsTheTailOnScreenAtBothEdges(left: Bool) throws {
    func mirror(_ x: Double) -> Double { left ? 800 - x : x }
    var game = Game()
    try game.catchThrow(at: mirror(14))
    game.send(caughtThrow, cursorX: mirror(786))
    game.ball = .moving(x: mirror(32), height: 20)
    let turn = game.send(.animationFinished(liftBall))
    #expect(turn.contains(.position(x: mirror(80), y: 20, facesLeft: left)))
    let arrival = game.send(.frame(delta: 10))
    #expect(arrival.contains(.position(x: mirror(750), y: 20, facesLeft: left)))
    #expect(game.send(.animationFinished(lowerBall)).contains(.ball(.place(x: mirror(786)))))
}

@Test func fetchSkipsAnAbsentOwnerOrABallAlreadyAtTheCursor() throws {
    for cursorX: Double? in [nil, .nan, .infinity, 620, 630, 634] {
        var game = Game()
        try game.catchThrow(at: 620)
        #expect(game.send(caughtThrow, cursorX: cursorX) == [.play(sit), .schedule(.none)])
        #expect(game.send(.animationFinished(sit)).contains(.play(.idleClip("wash"))))
    }
    #expect(!Game().pet.needsCursor(for: .animationFinished(.idleClip("catchBall"))))
}

@Test func fetchLetsGoOnInterruptionAndAcceptsAQuickRethrow() throws {
    var game = Game()
    try game.catchThrow(at: 14)
    game.send(caughtThrow, cursorX: 640)
    game.ball = .moving(x: 32, height: 20)
    var lifted = game
    #expect(lifted.send(.pickUp(x: 50, y: 40)).contains(.ball(.drop)))
    game.send(.animationFinished(liftBall))
    game.ball = .moving(x: 98, height: 20)
    for event in [WorldEvent.feed, .systemWake, .pickUp(x: 80, y: 40)] {
        var interrupted = game
        #expect(interrupted.send(event).contains(.ball(.drop)))
        #expect(interrupted.snapshot.occupation != .play)
    }
    var hidden = game
    hidden.send(.suspend)
    #expect(hidden.send(.resume).contains(.ball(.drop)))
    var removed = game
    removed.ball = .stashed
    #expect(removed.send(.status) == [.play(sit), .schedule(.none)])
    game.ball = .held
    #expect(game.send(.ballGrabbed) == [.play(sit), .schedule(.none)])
    game.ball = .moving(x: 550)
    #expect(game.send(.ballThrown).isEmpty)
    #expect(game.send(.animationFinished(sit)).contains(.play(spring)))
}
