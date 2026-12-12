import PetCore
import Testing

@Test(arguments: [0.0, 1_200, 21_599, 21_600, 21_601, 7 * 24 * 3600.0])
func launchAndSystemSleepShareTheSameLimit(seconds: Double) {
    var before = SleepCycle(needs: Needs(energy: 0.18))
    before.advance(by: 15 * 60)
    var expected = before
    expected.advance(by: min(seconds, 6 * 3600))

    let relaunched = PetSimulation(sleep: before, offlineFor: seconds)
    var running = PetSimulation(sleep: before)
    var rng = TestRandom()
    let commands = running.handle(.resume, elapsed: seconds, systemSleep: seconds, using: &rng)
    #expect(commands.isEmpty)
    for cycle in [relaunched.sleep, running.sleep] {
        #expect(cycle.needs == expected.needs)
        #expect(cycle.mood == expected.mood)
        #expect(cycle.isSleeping == expected.isSleeping)
        #expect(cycle.timeUntilTransition == expected.timeUntilTransition)
    }
}

@Test func invalidAbsenceDoesNotChangeSavedState() {
    var saved = SleepCycle()
    saved.advance(by: 900)
    for interval in [-1.0, .nan, .infinity, -.infinity] {
        let pet = PetSimulation(sleep: saved, offlineFor: interval)
        #expect(pet.sleep.needs == saved.needs)
        #expect(pet.sleep.timeUntilTransition == saved.timeUntilTransition)
    }
}

@Test func offlineLimitNeverCutsAwakeTime() {
    var pet = PetSimulation()
    var rng = TestRandom()
    _ = pet.handle(.suspend, elapsed: 0, using: &rng)
    _ = pet.handle(.resume, elapsed: 7 * 3600, using: &rng)
    #expect(abs(pet.sleep.needs.satiety - 0.125) < 1e-12)
}
