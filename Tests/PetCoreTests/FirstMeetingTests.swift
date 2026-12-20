import Testing

@testable import PetCore

private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let look = PetCommand.Animation.idleClip("glance")
private let curl = PetCommand.Animation.transition(from: .sit, to: .sleep)
private let area = WorldEvent.place(
    facingLeft: 48...520, facingRight: 80...552, vertical: 20...400, center: 300,
    hiding: .init(left: -48, right: 648))

@Test(arguments: [utc(12), utc(13, 30), utc(2)])
func firstMeetingEndsInTheCurrentRoutine(time: LocalTime) {
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    func send(_ event: WorldEvent, after seconds: Double = 0) -> [PetCommand] {
        pet.handle(
            event, elapsed: seconds, userIdle: 0, cursorX: 80,
            at: pet.localTime.adding(seconds), using: &rng)
    }

    _ = send(area)
    #expect(
        send(.firstMeeting) == [
            .position(x: 616, y: 20, facesLeft: true), .play(.pose(.walk)), .schedule(.frame),
        ])
    #expect(send(.frame(delta: 1), after: 1) == [.position(x: 568, y: 20, facesLeft: true)])
    #expect(send(area).isEmpty)
    #expect(
        send(.frame(delta: 3), after: 3) == [
            .position(x: 424, y: 20, facesLeft: true), .play(sit), .schedule(.none),
        ])
    #expect(send(.animationFinished(sit)) == [.play(look), .schedule(.none)])
    #expect(pet.behavior(localHour: time.hour).occupation == .idle)
    #expect(send(.applicationChanged).isEmpty)
    #expect(!pet.isNapping && !pet.isWaitingForLunch)
    let result = send(.animationFinished(look), after: 2)
    #expect(pet.behavior(localHour: time.hour).lastDecision == nil)
    switch time.hour {
    case 2:
        #expect(result == [.play(curl), .schedule(.none)])
        #expect(send(.animationFinished(curl)).first == .play(.pose(.sleep)))
        #expect(pet.isNapping && !pet.canFeed)
    case 13:
        #expect(result.contains(.play(.transition(from: .sit, to: .walk))))
        #expect(pet.isWaitingForLunch)
    default:
        #expect(result.first == .play(.pose(.sit)))
        #expect(pet.canFeed && pet.canPet)
        #expect(send(.idlePauseFinished, after: 4).first == .play(.idleClip("blink")))
    }
}

@Test func firstMeetingWithoutAFreeEdgeLooksAroundInPlace() {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(2), using: &rng)
    _ = pet.handle(
        .place(facingLeft: 50...500, facingRight: 80...530, vertical: 20...400, center: 300),
        elapsed: 0, using: &rng)
    #expect(pet.handle(.firstMeeting, elapsed: 0, using: &rng).first == .play(look))
    #expect(pet.handle(.animationFinished(look), elapsed: 2, using: &rng).first == .play(curl))
}
