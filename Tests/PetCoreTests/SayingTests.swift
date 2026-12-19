import Testing

@testable import PetCore

@Test func sayingMatchesAllConditionsAndNeverRepeatsTheLastText() {
    var rng = TestRandom()
    var sayings = Sayings(lines: [
        Saying(
            text: "Ещё?", tone: .ironic, occupation: .play, event: .invited, mood: .serene,
            period: .day),
        Saying(text: "Ещё?", tone: .stoic, occupation: .play, event: .invited),
        Saying(text: "Поймал.", tone: .ironic, occupation: .play),
        Saying(text: "Принёс.", tone: .stoic, occupation: .play, event: .delivered),
        Saying(text: "Утро.", tone: .stoic, occupation: .play, event: .invited, period: .morning),
        Saying(text: "Скучно.", tone: .stoic, occupation: .play, event: .invited, mood: .bored),
        Saying(text: "Пауза.", tone: .stoic, occupation: .idle),
    ])
    func say(_ event: Saying.Event?, _ mood: Mood = .serene, hour: Int = 12) -> String? {
        sayings.choose(
            for: .init(occupation: .play, event: event), mood: mood, hour: hour,
            manual: true, present: true, using: &rng)
    }
    #expect(say(.invited) == "Ещё?")
    #expect(say(.invited) == nil)
    #expect(say(.invited, hour: 11) == "Утро.")
    #expect(say(.invited) == "Ещё?")
    #expect(say(.invited, .bored) == "Скучно.")
    #expect(say(.delivered) == "Принёс.")
    #expect(say(nil) == "Поймал.")
}

@Test func sayingsWaitForPresenceAndKeepARandomPauseBetweenLines() throws {
    var rng = TestRandom()
    var sayings = Sayings(lines: [
        Saying(text: "Один", tone: .ironic, occupation: .petting),
        Saying(text: "Два", tone: .ironic, occupation: .petting),
    ])
    func say(present: Bool = true) -> String? {
        sayings.choose(
            for: .init(occupation: .petting), mood: .content, hour: 15,
            manual: false, present: present, using: &rng)
    }
    sayings.advance(by: 119)
    #expect(say() == nil)
    sayings.advance(by: 1)
    #expect(say(present: false) == nil)
    let first = try #require(say())
    let delay = sayings.remaining
    #expect((900...1800).contains(delay))
    sayings.advance(by: delay - 1)
    #expect(say() == nil)
    sayings.advance(by: 1)
    let next = try #require(say())
    #expect(next != first)
    #expect(sayings.remaining != delay)
}

private struct SpeakingPet {
    var rng = TestRandom()
    var simulation: PetSimulation

    init(_ lines: [Saying], hour: Int = 12) {
        simulation = PetSimulation(sayings: lines, at: utc(hour), using: &rng)
        send(.place(facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 300))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, idle: Double = 0, asleep: Double = 0
    ) -> [String] {
        let time = simulation.localTime.adding(seconds)
        return simulation.handle(
            event, elapsed: seconds, systemSleep: asleep, userIdle: idle,
            at: time, using: &rng
        ).compactMap {
            if case .say(let text) = $0 { return text }
            return nil
        }
    }
}

@Test func hiddenTimeAndMacSleepDoNotTriggerSpeechOrShortenThePause() {
    var pet = SpeakingPet([
        Saying(text: "Мур", tone: .ironic, occupation: .petting),
        Saying(text: "Тишина", tone: .stoic, occupation: .idle),
    ])
    pet.send(.suspend)
    #expect(pet.send(.manualSaying, after: 300).isEmpty)
    pet.send(.resume)
    pet.send(.systemWake, after: 200, asleep: 200)
    #expect(pet.send(.pet).isEmpty)
    pet.send(.animationFinished(.idleClip("purr")))
    #expect(pet.send(.pet, after: 120, idle: 120).isEmpty)
    pet.send(.animationFinished(.idleClip("purr")))
    #expect(pet.send(.pet) == ["Мур"])
    #expect(pet.send(.status).isEmpty)
    pet.send(.animationFinished(.idleClip("purr")))
    #expect(pet.send(.manualSaying) == ["Тишина"])
}

@Test func aFifthStrokeGetsAnObjectionInsteadOfAPurr() {
    var pet = SpeakingPet([
        Saying(text: "Хватит", tone: .ironic, occupation: .petting, event: .overstimulated),
        Saying(text: "Мур", tone: .stoic, occupation: .petting),
    ])
    for _ in 0..<4 {
        pet.send(.pet)
        pet.send(.animationFinished(.idleClip("purr")))
    }
    pet.send(.pet)
    pet.send(.animationFinished(.transition(from: .sit, to: .walk)))
    #expect(pet.send(.manualSaying) == ["Хватит"])
}

@Test func sleepingCatIsSilentUntilDisturbed() {
    var pet = SpeakingPet(
        [
            Saying(text: "Спокойной ночи", tone: .stoic, occupation: .sleep),
            Saying(text: "Приземлился", tone: .ironic, occupation: .pickup),
            Saying(text: "Я спал", tone: .ironic, occupation: .waking, event: .disturbed),
        ], hour: 3)
    #expect(pet.send(.manualSaying).isEmpty)
    pet.send(.pickUp(x: 300, y: 0))
    pet.send(.release)
    pet.send(.frame(delta: 1))
    #expect(pet.send(.manualSaying).isEmpty)
    pet.send(.animationFinished(.transition(from: .fall, to: .sit)))
    #expect(pet.send(.manualSaying) == ["Я спал"])
}

@Test func theHuntStaysSilentUntilTheMiss() {
    var pet = SpeakingPet([
        Saying(text: "Отпустил.", tone: .ironic, occupation: .hunt, event: .missed)
    ])
    pet.send(.cursorDart(x: 450), after: 120)
    for clip in ["listen", "stalk", "wiggle"] {
        #expect(!pet.simulation.canSay)
        #expect(pet.send(.animationFinished(.idleClip(clip))).isEmpty)
    }
    #expect(!pet.simulation.canSay)
    #expect(pet.send(.frame(delta: 1)) == ["Отпустил."])
    #expect(pet.send(.animationFinished(.idleClip("miss"))).isEmpty)
    #expect(!pet.simulation.canSay)
}

@Test func silentStepsHideThePreviousSaying() {
    let silent: [PetCommand.Animation] = [
        .idleClip("hungry_stare"), .idleClip("request"), .pose(.held), .pose(.hide),
        BallStep.search.animation,
    ]
    for animation in silent { #expect(animation.hidesSaying) }
    #expect(!PetCommand.Animation.idleClip("blink").hidesSaying)
    #expect(!BallStep.lower().animation.hidesSaying)
}
