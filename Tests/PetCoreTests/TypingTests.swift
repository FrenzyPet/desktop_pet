import Testing

@testable import PetCore

@Test func typingNeedsASustainedPaceAndIgnoresOldOrResetCounters() {
    var typing = TypingActivity()
    typing.advance(by: 0) { 1_000 }
    for _ in 0..<20 {
        typing.advance(by: 0.1) {
            Issue.record("Лишний опрос на кадре")
            return 0
        }
    }
    typing.advance(by: 2) { 1_003 }
    typing.advance(by: 10) { 1_011 }
    #expect(!typing.isActive)
    typing.advance(by: 4) { 1_019 }
    #expect(typing.isActive)
    typing.advance(by: 4) { 0 }
    #expect(!typing.isActive)
    typing.advance(by: 60) { 300 }
    #expect(!typing.isActive)
}

@Test func shortTypingSamplesRespectTheRateAndResetAfterAPause() {
    var typing = TypingActivity()
    typing.advance(by: 0) { 0 }
    typing.advance(by: 3) { 4 }
    typing.advance(by: 3) { 8 }
    #expect(!typing.isActive)
    typing.advance(by: 3) { 8 }
    typing.advance(by: 3) { 14 }
    #expect(!typing.isActive)
    typing.advance(by: 3) { 20 }
    #expect(typing.isActive)
    typing.advance(by: 3) { 24 }
    typing.advance(by: 12) { 24 }
    #expect(!typing.isActive)
}

private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let lie = PetCommand.Animation.transition(from: .sit, to: .loaf)
private let rise = PetCommand.Animation.transition(from: .loaf, to: .sit)

private struct Desk {
    var pet: PetSimulation
    var rng = TestRandom()
    var count: UInt32 = 100
    var snapshot: BehaviorSnapshot { pet.behavior(localHour: pet.localTime.hour) }

    init(pet: PetSimulation = PetSimulation(), width: Double = 1000, center: Double = 500) {
        self.pet = pet
        send(
            .place(
                facingLeft: 48...(width - 80), facingRight: 80...(width - 48),
                vertical: 20...400, center: center))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, presses: UInt32 = 0, cursor: Double? = nil
    ) -> [PetCommand] {
        count += presses
        return pet.handle(
            event, elapsed: seconds, userIdle: 0, keyDownCount: count, cursorX: cursor,
            at: pet.localTime.adding(seconds), using: &rng)
    }
}

@Test(arguments: [3, 6])
func steadyTypingSurvivesFrequentSamplesDuringALongWalk(seconds: Int) throws {
    var desk = Desk(width: 1920, center: 200)
    desk.send(.idlePauseFinished, after: 6, presses: 12, cursor: 1784)
    desk.send(.animationFinished(stand))
    for _ in 0..<(30 / seconds) {
        desk.send(
            .frame(delta: Double(seconds)), after: Double(seconds), presses: UInt32(2 * seconds))
    }
    desk.send(.frame(delta: 1), after: 1, presses: 2)
    desk.send(.animationFinished(sit))
    desk.send(.animationFinished(lie))
    try #require(desk.snapshot.animation == .pose(.loaf))
    #expect(desk.pet.isTyping)
    #expect(desk.send(.cursorDart(x: 1784)).isEmpty)
    #expect(desk.snapshot.animation == .pose(.loaf))
}

@Test func endingTypingStopsTheApproachWithoutLyingDown() throws {
    var desk = Desk(width: 1920, center: 200)
    desk.send(.idlePauseFinished, after: 4, presses: 12, cursor: 1784)
    desk.send(.animationFinished(stand))
    for _ in 0..<4 { desk.send(.frame(delta: 3), after: 3) }
    try #require(desk.snapshot.animation == .pose(.walk))
    #expect(desk.send(.frame(delta: 3), after: 3).contains(.play(sit)))
    #expect(desk.send(.animationFinished(sit)).first == .play(.pose(.sit)))
    #expect(desk.snapshot.occupation == .idle)
}

@Test func typingCanEndDuringTheLastStepBeforeLyingDown() throws {
    var desk = Desk(width: 1920, center: 200)
    desk.send(.idlePauseFinished, after: 4, presses: 12, cursor: 992)
    desk.send(.animationFinished(stand))
    desk.send(.frame(delta: 14.5), after: 14.5)
    try #require(desk.snapshot.animation == sit)
    #expect(desk.send(.animationFinished(sit), after: 0.5).first == .play(.pose(.sit)))
    #expect(desk.snapshot.occupation == .idle)
}

@Test func typingLeadsToOneApproachAndQuietRestAcrossShortPauses() {
    var desk = Desk()
    #expect(desk.send(.idlePauseFinished, after: 4, presses: 12, cursor: 788).first == .play(stand))
    #expect(desk.snapshot.lastDecision == .typing)
    desk.send(.animationFinished(stand))
    #expect(
        desk.send(.frame(delta: 4), after: 4, presses: 10, cursor: 100).first
            == .position(x: 692, y: 20, facesLeft: false))
    #expect(desk.send(.animationFinished(sit)).first == .play(lie))
    #expect(desk.send(.animationFinished(lie)) == [.play(.pose(.loaf)), .schedule(.after(5))])
    #expect(desk.pet.attentivePose == nil)
    #expect(desk.send(.cursorDart(x: 800)).isEmpty)
    for _ in 0..<5 {
        #expect(
            desk.send(.idlePauseFinished, after: 5, presses: 12, cursor: 100) == [
                .schedule(.after(5))
            ])
    }
    for _ in 0..<2 {
        #expect(desk.send(.idlePauseFinished, after: 5) == [.schedule(.after(5))])
    }
    #expect(desk.send(.idlePauseFinished, after: 5).first == .play(rise))
    desk.send(.animationFinished(rise))
    #expect(desk.snapshot.occupation == .idle && !desk.pet.isTyping)
    // Новый абзац не заставит кота снова идти через весь экран.
    #expect(desk.send(.idlePauseFinished, after: 4, presses: 10, cursor: 100).first == .play(lie))
}

@Test func typingWithoutACursorAllowsCareAndResetsAfterHidingOrWake() {
    var desk = Desk()
    #expect(desk.send(.idlePauseFinished, after: 4, presses: 9).first == .play(lie))
    desk.send(.animationFinished(lie))
    var fed = desk
    #expect(fed.send(.feed).contains(.play(rise)))
    var stroked = desk
    #expect(stroked.send(.pet).first == .play(rise))
    stroked.send(.animationFinished(rise))
    #expect(stroked.snapshot.animation == .idleClip("purr"))
    var held = desk
    held.send(.pickUp(x: 500, y: 20))
    #expect(held.snapshot.occupation == .pickup)
    var awake = desk
    awake.send(.systemWake, after: 6, presses: 50)
    #expect(!awake.pet.isTyping && awake.snapshot.occupation == .idle)
    desk.send(.suspend)
    desk.send(.resume, after: 6, presses: 50)
    #expect(!desk.pet.isTyping && desk.snapshot.occupation == .idle)
}

@Test func typingDoesNotDelayANapOrWakeTheCat() {
    var desk = Desk()
    desk.send(.status, after: desk.pet.timeUntilTransition - 30)
    desk.send(.idlePauseFinished, after: 5, presses: 12)
    desk.send(.animationFinished(lie))
    #expect(desk.snapshot.animation == .pose(.loaf))
    for _ in 0..<5 { desk.send(.idlePauseFinished, after: 5, presses: 12) }
    #expect(desk.snapshot.animation == rise)
    desk.send(.animationFinished(rise))
    desk.send(.animationFinished(.transition(from: .sit, to: .sleep)))
    desk.send(.status, after: 5, presses: 20)
    #expect(desk.pet.isNapping && !desk.pet.isTyping)
}

@Test func typingSuppressesLunchTapsUntilAPause() throws {
    let noon = utc(13, 30)
    var rng = TestRandom()
    let saved = PetState(sleep: SleepCycle(needs: Needs(satiety: 0.2)), savedAt: noon.date)
    var desk = Desk(pet: PetSimulation(saved: saved, at: noon, using: &rng))
    desk.send(.animationFinished(stand))
    desk.send(.frame(delta: 3))
    desk.send(.animationFinished(sit))
    try #require(desk.pet.isWaitingForLunch)
    desk.send(.status, after: 295)
    desk.send(.idlePauseFinished, after: 5, presses: 16)
    #expect(desk.snapshot.animation == .pose(.sit) && desk.pet.canFeed)
    #expect(desk.pet.sleep.lunchHintRemaining == nil)
    desk.send(.idlePauseFinished, after: 15)
    #expect(desk.snapshot.animation == .idleClip("bowlTap"))
}

@Test(arguments: [false, true])
func typingAtEitherEdgeLeavesRoomBesideThePointer(left: Bool) {
    var desk = Desk()
    desk.send(.idlePauseFinished, after: 4, presses: 12, cursor: left ? 0 : 999)
    desk.send(.animationFinished(stand))
    #expect(
        desk.send(.frame(delta: 10), after: 10, presses: 25).first
            == .position(x: left ? 96 : 903, y: 20, facesLeft: left))
    #expect(desk.send(.animationFinished(sit)).first == .play(lie))
}

@Test func typingExtendsAnExistingLoafInsteadOfMovingIt() {
    var desk = Desk()
    desk.send(.manualActivity(.settle))
    desk.send(.animationFinished(stand))
    desk.send(.frame(delta: 7))
    desk.send(.animationFinished(sit))
    desk.send(.animationFinished(lie))
    #expect(
        desk.send(.idlePauseFinished, after: 30, presses: 85, cursor: 0) == [.schedule(.after(5))])
    #expect(desk.snapshot.animation == .pose(.loaf))
    #expect(desk.send(.idlePauseFinished, after: 15).first == .play(rise))
}
