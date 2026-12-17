import Testing

@testable import PetCore

@Test func gazeFollowsThePointerWhileOneEarListens() {
    var attention = CursorAttention()
    attention.move(x: -160, y: 0, at: 0)
    #expect(attention.look == nil && attention.nextChange == nil)
    attention.move(x: -120, y: 0, at: 1)
    #expect(attention.look == .init(x: -1, y: 0, ear: 0))
    attention.move(x: -40, y: 40, at: 2)
    #expect(attention.look == .init(x: -1, y: 1, ear: -1))
    attention.move(x: 40, y: -40, at: 2.5)
    #expect(attention.look == .init(x: 1, y: -1, ear: -1))
    #expect(attention.nextChange == 2.8)
    attention.advance(to: 2.8)
    #expect(attention.look == .init(x: 1, y: -1, ear: 0))
    attention.advance(to: 3.9)
    #expect(attention.look == nil && attention.nextChange == nil)
    // Новый проход до конца перерыва, затем долгая возня рядом.
    attention.move(x: 170, y: 0, at: 4)
    attention.move(x: 30, y: 0, at: 5)
    #expect(attention.look?.ear == 0)
    attention.move(x: 30, y: 0, at: 11)
    #expect(attention.look?.ear == 0)
    attention.move(x: 120, y: 0, at: 12)
    attention.move(x: 30, y: 0, at: 13)
    #expect(attention.look?.ear == 1)
}

@Test func blinkKeepsCursorProximityButWakeAndLeavingRestForgetIt() {
    var attention = CursorAttention()
    var pet = PetSimulation()
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> Bool {
        _ = pet.handle(event, elapsed: 0, using: &rng)
        return attention.sync(after: event, in: pet)
    }
    _ = send(.place(facingLeft: 48...920, facingRight: 80...952, vertical: 0...400, center: 500))
    _ = send(.start(walkingTo: nil))
    attention.move(x: 40, y: 0, at: 0)
    #expect(!send(.status))
    #expect(attention.look?.ear == 1)
    #expect(send(.idlePauseFinished))
    #expect(attention.look == nil && attention.nextChange == nil)
    #expect(!send(.animationFinished(.idleClip("blink"))))
    attention.move(x: 40, y: 0, at: 9)
    #expect(attention.look?.ear == 0)
    #expect(send(.systemWake))
    #expect(attention.look == nil)
    attention.move(x: 40, y: 0, at: 10)
    #expect(attention.look?.ear == 1)
    #expect(send(.suspend))
    #expect(!send(.resume))
    attention.move(x: 40, y: 0, at: 19)
    #expect(attention.look?.ear == 1)
}

@Test func gazeHasAQuietCenterAndDoesNotFlickerAtSectorBoundaries() {
    var attention = CursorAttention()
    attention.move(x: 0, y: 0, at: 0)
    #expect(attention.look == .init(x: 0, y: 0, ear: 0))
    attention.move(x: 7, y: 0, at: 0.1)
    attention.move(x: 5, y: 0, at: 0.2)
    #expect(attention.look?.x == 1)
    attention.move(x: 3, y: 0, at: 0.3)
    #expect(attention.look?.x == 0)
    attention.move(x: 5, y: 0, at: 0.4)
    #expect(attention.look?.x == 0)
}

@Test func onlyAnAvailableRestingCatTracksTheCursor() {
    var rng = TestRandom()
    var pet = PetSimulation()
    func send(_ event: WorldEvent, after seconds: Double = 0) {
        _ = pet.handle(event, elapsed: seconds, using: &rng)
    }
    #expect(pet.attentivePose == nil)
    let place = WorldEvent.place(
        facingLeft: 48...920, facingRight: 80...952, vertical: 0...400, center: 500)
    send(place)
    send(.start(walkingTo: nil))
    #expect(pet.attentivePose == .sit)
    send(.manualActivity(.settle))
    #expect(pet.attentivePose == nil)
    send(.animationFinished(.transition(from: .sit, to: .walk)))
    send(.frame(delta: 12))
    send(.animationFinished(.transition(from: .walk, to: .sit)))
    send(.animationFinished(.transition(from: .sit, to: .loaf)))
    #expect(pet.attentivePose == .loaf)
    send(.hover)
    #expect(pet.attentivePose == nil)
    send(.animationFinished(.idleClip("loafBlink")))
    #expect(pet.attentivePose == .loaf)
    send(.suspend)
    #expect(pet.attentivePose == nil)
    send(.resume, after: 1250)
    #expect(pet.isNapping && pet.attentivePose == nil)
    for needs in [Needs(satiety: 0.2), Needs(mood: 0.1)] {
        pet = PetSimulation(sleep: SleepCycle(needs: needs))
        send(place)
        send(.start(walkingTo: nil))
        #expect(pet.attentivePose == nil)
    }
}
