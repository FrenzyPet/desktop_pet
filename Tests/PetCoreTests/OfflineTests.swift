import Foundation
import Testing

@testable import PetCore

@Test(arguments: [0.0, 1_200, 21_599, 21_600, 21_601, 7 * 24 * 3600.0])
func launchAndSystemSleepShareTheSameLimit(seconds: Double) {
    var rng = TestRandom()
    let start = utc(1)
    var running = PetSimulation(at: start, using: &rng)
    let saved = PetState(sleep: running.sleep, savedAt: start.date)
    var launchRng = rng
    let relaunched = PetSimulation(saved: saved, at: start.adding(seconds), using: &launchRng)
    let commands = running.handle(.resume, elapsed: seconds, systemSleep: seconds, using: &rng)
    #expect(commands.isEmpty)
    #expect(relaunched.sleep.needs == running.sleep.needs)
    #expect(relaunched.sleep.mood == running.sleep.mood)
    #expect(relaunched.sleep.isSleeping && running.sleep.isSleeping)
    #expect(relaunched.timeUntilTransition == running.timeUntilTransition)
    #expect(abs(running.sleep.needs.satiety - (1 - 0.025 * min(seconds / 3600, 6))) < 1e-12)
}

@Test func invalidAbsenceDoesNotChangeNeeds() {
    var rng = TestRandom()
    let time = utc(12)
    var sleep = SleepCycle()
    sleep.advance(by: 900)
    for interval in [-1.0, .nan, .infinity, -.infinity] {
        let saved = PetState(sleep: sleep, savedAt: time.date.addingTimeInterval(-interval))
        let pet = PetSimulation(saved: saved, at: time, using: &rng)
        #expect(pet.sleep.needs == sleep.needs)
    }
}

@Test func offlineLimitNeverCutsAwakeTime() {
    var pet = PetSimulation()
    var rng = TestRandom()
    _ = pet.handle(.suspend, elapsed: 0, using: &rng)
    _ = pet.handle(.resume, elapsed: 7 * 3600, using: &rng)
    #expect(abs(pet.sleep.needs.satiety - 0.825) < 1e-12)
}
