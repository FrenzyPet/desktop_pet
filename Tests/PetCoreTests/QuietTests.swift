import Foundation
import Testing

@testable import PetCore

private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)

private struct Scene {
    var pet: PetSimulation
    var rng: TestRandom
    var decision: BehaviorSnapshot.Decision? {
        pet.behavior(localHour: pet.localTime.hour).lastDecision
    }

    init(
        needs: Needs = Needs(), quiet: Bool = true, seed: UInt64 = 1, at time: LocalTime = utc(12)
    ) {
        rng = TestRandom()
        let saved = PetState(
            sleep: SleepCycle(needs: needs), savedAt: time.date,
            quietUntil: quiet ? time.adding(3600).date : nil)
        let sayings = [
            Saying(text: "Мур", tone: .ironic, occupation: .petting),
            Saying(text: "Кхм", tone: .ironic, occupation: .petting),
        ]
        pet = PetSimulation(saved: saved, sayings: sayings, at: time, using: &rng)
        // Из крайней четверти экрана возможен и тыгыдык.
        send(
            .place(
                facingLeft: 48...1120, facingRight: 80...1152, vertical: 20...400, center: 100,
                hiding: .init(left: -48, right: 1248)))
        send(.start(walkingTo: nil))
        rng = TestRandom(state: seed)
    }

    @discardableResult
    mutating func send(_ event: WorldEvent, after seconds: Double = 0, idle: Double = 0)
        -> [PetCommand]
    {
        pet.handle(
            event, elapsed: seconds, userIdle: idle, cursorX: 800,
            at: pet.localTime.adding(seconds), using: &rng)
    }
}

@Test func quietPeriodsEndInAnHourNextMorningOrNever() throws {
    #expect(QuietPeriod.hour.end(after: utc(12)) == utc(13).date)
    #expect(QuietPeriod.tomorrow.end(after: utc(12)) == utc(30).date)
    #expect(QuietPeriod.tomorrow.end(after: utc(1)) == utc(6).date)
    #expect(QuietPeriod.tomorrow.end(after: utc(6)) == utc(30).date)
    #expect(QuietPeriod.indefinite.end(after: utc(12)) == .distantFuture)
    // В ночь на 29 марта 2026 года в Берлине на час меньше.
    let zone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let evening = LocalTime(
        date: try Date("2026-03-28T22:00:00+01:00", strategy: .iso8601), zone: zone)
    #expect(QuietPeriod.tomorrow.end(after: evening) == evening.adding(7 * 3600).date)
}

@Test(arguments: [false, true])
func quietSenecaKeepsHisRoutineButStopsSeekingAttention(quiet: Bool) {
    var calm = false
    var intrusive = Set<String>()
    for needs in [Needs(), Needs(mood: 0.4)] {
        for seed in UInt64(1)...256 {
            var scene = Scene(needs: needs, quiet: quiet, seed: seed)
            scene.send(.status, after: 120)
            for _ in 0...8 where scene.decision == nil {
                scene.send(.idlePauseFinished)
                if scene.decision == nil {
                    scene.send(.animationFinished(scene.pet.behavior(localHour: 12).animation))
                }
            }
            switch scene.decision {
            case .spontaneous(.ball): intrusive.insert("ball")
            case .spontaneous(.zoomies): intrusive.insert("zoomies")
            case .spontaneous(.sage(.observe)): intrusive.insert("observe")
            case .spontaneous(.sage(.request)): intrusive.insert("request")
            case .hiding: intrusive.insert("hide")
            case .spontaneous(.habit), .spontaneous(.sage(.contemplate)),
                .spontaneous(.sage(.longLook)), .automatic:
                calm = true
            default: Issue.record("Неожиданный выбор: \(String(describing: scene.decision))")
            }
        }
    }
    #expect(calm)
    #expect(intrusive == (quiet ? [] : ["ball", "zoomies", "observe", "request", "hide"]))
}

@Test func quietSenecaIgnoresTheCursorAndAppsButAcceptsCare() {
    var scene = Scene()
    #expect(scene.pet.attentivePose == nil)
    #expect(scene.send(.cursorDart(x: 260)).isEmpty)
    #expect(scene.send(.applicationChanged).isEmpty)
    var fed = scene
    #expect(fed.pet.canFeed && fed.send(.feed).contains(.play(stand)))
    var held = scene
    held.send(.pickUp(x: 100, y: 20))
    #expect(held.pet.behavior(localHour: 12).occupation == .pickup)
    #expect(scene.send(.pet).first == .play(.idleClip("purr")))
    scene.send(.animationFinished(.idleClip("purr")))
    #expect(scene.send(.cursorDart(x: 260), after: 3600).contains(.play(.idleClip("listen"))))
}

@Test(arguments: [false, true])
func quietSenecaDoesNotGreetTheReturningOwner(quiet: Bool) {
    var scene = Scene(quiet: quiet)
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.pet.behavior(localHour: 12).animation))
    scene.send(.idlePauseFinished, after: 5)
    #expect(scene.decision == (quiet ? nil : .greeting))
}

@Test(arguments: [false, true])
func quietSenecaDoesNotAskForFoodEvenWithAGaze(quiet: Bool) {
    var scene = Scene(needs: Needs(satiety: 0.25), quiet: quiet)
    let commands = scene.send(.idlePauseFinished, after: 5)
    #expect(scene.pet.sleep.mood == .hungry)
    #expect(commands.first == .play(.idleClip(quiet ? "blink" : "hungry_stare")))
}

@Test func quietSenecaWaitsForLunchSilentlyUntilThePeriodEnds() throws {
    var scene = Scene(needs: Needs(satiety: 0.2), at: utc(13, 10))
    scene.send(.animationFinished(stand))
    scene.send(.frame(delta: 3))
    scene.send(.animationFinished(sit))
    try #require(scene.pet.isWaitingForLunch)
    let hint = PetCommand.play(.idleClip("bowlTap"))
    #expect(!scene.send(.idlePauseFinished, after: 300).contains(hint))
    scene.send(.animationFinished(scene.pet.behavior(localHour: 13).animation))
    #expect(scene.pet.canFeed && scene.pet.sleep.lunchHintRemaining == nil)
    scene.pet.quietUntil = nil
    #expect(scene.send(.idlePauseFinished, after: 5).contains(hint))
}

@Test func quietPeriodSilencesSayingsAndSurvivesRestartAndMacSleep() throws {
    var scene = Scene()
    scene.send(.status, after: 1800)
    #expect(scene.send(.manualSaying).isEmpty && !scene.pet.canSay)
    let state = PetState(
        sleep: scene.pet.sleep, savedAt: scene.pet.localTime.date,
        quietUntil: scene.pet.quietUntil)
    let saved = try JSONDecoder().decode(PetState.self, from: JSONEncoder().encode(state))
    var restored = PetSimulation(
        saved: saved, at: scene.pet.localTime.adding(1799), using: &scene.rng)
    #expect(restored.isQuiet)
    _ = restored.handle(.systemWake, elapsed: 1, systemSleep: 1, using: &scene.rng)
    #expect(!restored.isQuiet)

    #expect(!scene.send(.pet).contains { if case .say = $0 { true } else { false } })
    scene.send(.animationFinished(.idleClip("purr")), after: 1800)
    #expect(scene.send(.pet).contains { if case .say = $0 { true } else { false } })
}
