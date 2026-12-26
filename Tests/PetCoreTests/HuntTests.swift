import Testing

@testable import PetCore

@Test(arguments: [-1.0, 1.0])
func onlyAFastPassByTheFaceTriggersOneHunt(side: Double) {
    var attention = CursorAttention()
    @discardableResult func move(x: Double, y: Double, at time: Double) -> CursorAttention.Dart? {
        attention.move(x: x, y: y, at: time)
    }
    #expect(move(x: -78 * side, y: 0, at: 0) == nil)
    #expect(move(x: -8 * side, y: 0, at: 0.1) == nil)
    #expect(move(x: 55 * side, y: 0, at: 0.2) == nil)
    #expect(move(x: 62 * side, y: 0, at: 0.22) == .across)
    #expect(move(x: 90 * side, y: 0, at: 0.25) == nil)
    // Ушёл и вернулся во время перерыва между поворотами уха.
    move(x: 120, y: 0, at: 1)
    move(x: 20, y: 0, at: 2)
    #expect(move(x: 80, y: 0, at: 2.2) == nil)
    for (x, y, time) in [(70.0, 0.0, 0.5), (70, 60, 0.2), (32, 0, 0.2), (160, 0, 0.2)] {
        attention = CursorAttention()
        move(x: 25, y: 0, at: 0)
        #expect(move(x: x, y: y, at: time) == nil)
    }
}

private struct HuntScene {
    var pet: PetSimulation
    var rng = TestRandom()
    var behavior: BehaviorSnapshot { pet.behavior(localHour: 12) }
    init(needs: Needs = Needs(), center: Double = 500) {
        pet = PetSimulation(sleep: SleepCycle(needs: needs))
        send(
            .place(facingLeft: 48...920, facingRight: 80...952, vertical: 20...400, center: center))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0, cursor: Double? = nil)
        -> [PetCommand]
    {
        let now = pet.localTime.adding(seconds)
        return pet.handle(event, elapsed: seconds, cursorX: cursor, at: now, using: &rng)
    }

    mutating func launch() throws {
        send(.cursorDart(x: 650))
        send(.animationFinished(.idleClip("listen")))
        send(.animationFinished(.idleClip("stalk")))
        try #require(
            send(.animationFinished(.idleClip("wiggle"))) == [
                .play(.pose(.pounce)), .schedule(.frame),
            ])
    }
}

@Test func huntAimsOnceThenMissesPausesAndWashes() {
    var scene = HuntScene()
    #expect(
        scene.send(.cursorDart(x: 360)) == [
            .position(x: 500, y: 20, facesLeft: true), .play(.idleClip("listen")), .schedule(.none),
        ])
    #expect(scene.behavior.occupation == .hunt && scene.behavior.lastDecision == .cursorDart)
    #expect(scene.pet.restingPose == nil && scene.send(.hover).isEmpty)
    #expect(scene.send(.idlePauseFinished).isEmpty)
    #expect(scene.send(.animationFinished(.idleClip("listen"))).first == .play(.idleClip("stalk")))
    #expect(scene.send(.animationFinished(.idleClip("stalk"))).first == .play(.idleClip("wiggle")))
    let takeoff = WorldEvent.animationFinished(.idleClip("wiggle"))
    #expect(scene.pet.needsCursor(for: takeoff))
    #expect(scene.send(takeoff, cursor: 244) == [.play(.pose(.pounce)), .schedule(.frame)])
    #expect(!scene.pet.canFeed && !scene.pet.canPet)
    #expect(scene.send(.feed).isEmpty && scene.send(.pet).isEmpty)
    #expect(
        scene.send(.frame(delta: 0.24), cursor: 800) == [.position(x: 400, y: 72, facesLeft: true)])
    #expect(
        scene.send(.frame(delta: 0.3)) == [
            .position(x: 300, y: 20, facesLeft: true), .play(.idleClip("miss")), .schedule(.none),
        ])
    #expect(scene.pet.canFeed && scene.pet.canPet)
    #expect(scene.send(.animationFinished(.idleClip("miss"))).first == .play(.idleClip("wash")))
    #expect(scene.behavior.occupation == .hunt)
    #expect(scene.send(.animationFinished(.idleClip("wash"))).first == .play(.pose(.sit)))
    #expect(scene.send(.cursorDart(x: 600), after: 119).isEmpty)
    #expect(scene.send(.cursorDart(x: 600), after: 1).contains(.play(.idleClip("listen"))))
}

@Test(arguments: [-1.0, 1.0])
func approachingCursorCancelsFlightButKeepsThePauseAndWash(side: Double) throws {
    var scene = HuntScene()
    scene.send(.cursorDart(x: 500 + side * 126))
    scene.send(.animationFinished(.idleClip("listen")))
    scene.send(.animationFinished(.idleClip("stalk")))
    try #require(scene.behavior.animation == .idleClip("wiggle"))
    let takeoff = WorldEvent.animationFinished(.idleClip("wiggle"))

    // Курсор остановился ровно на прежнем месте посадки.
    var close = scene
    #expect(
        close.send(takeoff, cursor: 500 + side * 70) == [
            .play(.idleClip("miss")), .schedule(.none),
        ])
    #expect(close.send(.frame(delta: 1)).isEmpty)
    #expect(close.send(.animationFinished(.idleClip("miss"))).first == .play(.idleClip("wash")))

    // На границе хватает места для минимального прыжка и промаха.
    var enough = scene
    #expect(enough.send(takeoff, cursor: 500 + side * 104).first == .play(.pose(.pounce)))
    #expect(
        enough.send(.frame(delta: 1)).first
            == .position(x: 500 + side * 48, y: 20, facesLeft: side < 0))

    // Если мышь ушла за спину, перед котом по-прежнему свободно.
    #expect(scene.send(takeoff, cursor: 500 - side * 200).first == .play(.pose(.pounce)))
    #expect(
        scene.send(.frame(delta: 1)).first
            == .position(x: 500 + side * 70, y: 20, facesLeft: side < 0))
}

@Test func loafHuntYieldsToPettingAndFood() throws {
    var scene = HuntScene()
    scene.pet.trillsEnabled = true
    scene.send(.manualActivity(.settle))
    scene.send(.animationFinished(.transition(from: .sit, to: .walk)))
    scene.send(.frame(delta: 30))
    scene.send(.animationFinished(.transition(from: .walk, to: .sit)))
    scene.send(.animationFinished(.transition(from: .sit, to: .loaf)))
    try #require(scene.pet.attentivePose == .loaf)
    let stalk = PetCommand.Animation.idleClip("listenLoaf")
    if !scene.send(.cursorDart(x: 50)).contains(.play(stalk)) {
        try #require(scene.send(.cursorDart(x: 950)).contains(.play(stalk)))
    }
    var hunting = scene
    #expect(hunting.send(.animationFinished(stalk)).contains(.voice(.chirp)))
    for event in [WorldEvent.feed, .pet] {
        var interrupted = scene
        #expect(interrupted.send(event).contains(.play(.transition(from: .loaf, to: .sit))))
        #expect(interrupted.send(.animationFinished(stalk)).isEmpty)
        #expect(interrupted.behavior.occupation == (event == .feed ? .meal : .petting))
    }
}

@Test func oneChirpPerHuntWithTwoMinutesBetweenAttempts() {
    var scene = HuntScene()
    scene.pet.trillsEnabled = true
    for attempt in 0..<3 {
        let dart = WorldEvent.cursorDart(x: 650)
        if attempt > 0 { #expect(scene.send(dart, after: 119).isEmpty) }
        let listen = PetCommand.Animation.idleClip("listen")
        #expect(scene.send(dart, after: 1) == [.play(listen), .schedule(.none)])
        var quiet = scene
        quiet.pet.quietUntil = .distantFuture
        #expect(!quiet.send(.animationFinished(listen)).contains(.voice(.chirp)))
        #expect(
            scene.send(.animationFinished(listen)) == [
                .play(.idleClip("stalk")), .voice(.chirp), .schedule(.none),
            ])
        #expect(scene.send(.animationFinished(listen)).isEmpty)
        scene.send(.pet)
        scene.send(.animationFinished(.idleClip("purr")))
    }
}

@Test func huntNeedsRestEnergyTimeAndSpace() {
    for needs in [Needs(energy: 0.1), Needs(satiety: 0.2), Needs(mood: 0.1)] {
        var scene = HuntScene(needs: needs)
        #expect(scene.send(.cursorDart(x: 700)).isEmpty)
    }
    var scene = HuntScene(center: 920)
    #expect(scene.send(.cursorDart(x: 1100)).isEmpty)
    #expect(scene.send(.cursorDart(x: .nan)).isEmpty)
    #expect(scene.send(.cursorDart(x: 750)).contains(.play(.idleClip("listen"))))
    scene = HuntScene()
    #expect(scene.send(.cursorDart(x: 700), after: 1195).isEmpty)
    scene.send(.status, after: 5)
    #expect(scene.send(.cursorDart(x: 700)).isEmpty)
    #expect(Pounce(from: 100, cursorX: 400, bounds: 0...500, roomAbove: 12) == nil)
}

@Test func pickupAndRoutineChangesEndTheFlight() throws {
    var scene = HuntScene()
    try scene.launch()
    #expect(scene.send(.frame(delta: 0.24)) == [.position(x: 547, y: 72, facesLeft: false)])
    var held = scene
    held.send(.pickUp(x: 553, y: 100))
    #expect(held.send(.drag(x: 553, y: 100)).isEmpty)
    #expect(held.send(.release).first == .play(.pose(.fall)))
    #expect(held.send(.frame(delta: 1)).first == .position(x: 547, y: 20, facesLeft: false))
    for event in [WorldEvent.systemWake, .resume] {
        var interrupted = scene
        if event == .resume { interrupted.send(.suspend) }
        #expect(
            interrupted.send(event).prefix(2) == [
                .position(x: 547, y: 20, facesLeft: false), .play(.pose(.sit)),
            ])
        #expect(interrupted.send(.frame(delta: 1)).isEmpty)
    }
    #expect(
        scene.send(
            .place(facingLeft: 48...320, facingRight: 80...352, vertical: 40...200, center: 200)
        ).first == .position(x: 352, y: 40, facesLeft: false))
    #expect(scene.behavior.occupation == .idle)
}

@Test func jumpStaysInsideTheWorkAreaAndDoesNotDependOnFrameRate() throws {
    for frames in [1, 15, 60, 120] {
        var jump = try #require(Pounce(from: 500, cursorX: 800, bounds: 80...650, roomAbove: 36))
        for _ in 0..<frames {
            let frame = jump.advance(by: 0.48 / Double(frames))
            #expect((500...650).contains(frame.x) && (0...36).contains(frame.lift))
        }
        let last = jump.advance(by: 0.001)
        #expect(last.x == 650 && last.lift == 0 && last.landed)
    }
}
