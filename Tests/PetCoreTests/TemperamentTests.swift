import Testing

@testable import PetCore

@Test func temperamentControlsAllScoreAdjustments() {
    let temperament = Temperament(
        walkWeight: 1, settleWeight: 2, boredomBonus: 3, fatigueWeight: 4, nightBonus: 5,
        mealBonus: 6, recentLoafPenalty: 7, activeHours: 10..<20)
    var brain = Brain(temperament: temperament)
    func scores(_ hour: Int) -> (walk: Double, settle: Double) {
        brain.scores(needs: Needs(energy: 0.5), mood: .bored, localHour: hour)
    }

    #expect(scores(10).walk == 4)
    #expect(scores(10).settle == 4)
    #expect(scores(20).settle == 9)
    brain.reset(after: .meal)
    #expect(scores(20).settle == 15)
    brain.reset(after: .settled)
    #expect(scores(20).settle == 2)
}

/// Обычная прогулка после двух вставок. Убираем разброс и управляем шансом продолжения.
private struct Strolls {
    var brain: Brain
    var rng = TestRandom()

    init(chance: Double = 1, loaf: Bool = false) throws {
        brain = Brain(
            temperament: Temperament(
                clipsBeforeWalk: 2...2, walkWeight: loaf ? 0 : 2, variation: 0,
                extraWalkChance: chance))
        try #require(nextTarget() == nil)
        try #require(nextTarget() == nil)
        try #require(nextTarget() != nil)
    }

    mutating func nextTarget(
        hour: Int = 12, energy: Double = 1, mood: Mood = .serene, width: Double = 400
    ) -> Double? {
        brain.choose(
            from: width / 2, facingLeft: 0...width, facingRight: 0...width,
            needs: Needs(energy: energy), mood: mood, localHour: hour, using: &rng)?.target
    }
}

@Test(arguments: [9, 22], [Mood.serene, .content, .bored])
func extraWalkSkipsOneWaitOnly(hour: Int, mood: Mood) throws {
    var scene = try Strolls()
    #expect(scene.nextTarget(hour: hour, energy: 0.8, mood: mood) != nil)
    #expect(scene.nextTarget() == nil)
    #expect(scene.nextTarget() == nil)
    #expect(scene.nextTarget() != nil)
}

@Test func extraWalkUsesCurrentConditionsOnlyOnce() throws {
    let first = try Strolls()
    for hour in [8, 23] {
        var scene = first
        #expect(scene.nextTarget(hour: hour) == nil)
        #expect(scene.nextTarget() == nil)
        #expect(scene.nextTarget() != nil)
    }
    for mood in [Mood.hungry, .sleepy, .aloof] {
        var scene = first
        #expect(scene.nextTarget(mood: mood) == nil)
    }
    var tired = first
    #expect(tired.nextTarget(energy: 0.79) == nil)
    var calm = try Strolls(chance: 0)
    #expect(calm.nextTarget() == nil)
}

@Test func restInterruptionOrLackOfRoomCancelsExtraWalk() throws {
    var resting = try Strolls(loaf: true)
    #expect(resting.nextTarget() == nil)
    var interrupted = try Strolls()
    interrupted.brain.reset()
    #expect(interrupted.nextTarget() == nil)
    var fed = try Strolls()
    fed.brain.reset(after: .meal)
    #expect(fed.nextTarget() == nil)
    var blocked = try Strolls()
    #expect(blocked.nextTarget(width: 100) == nil)
    #expect(blocked.nextTarget() == nil)
    #expect(blocked.nextTarget() == nil)
    #expect(blocked.nextTarget() != nil)
}
