import Foundation
import Testing

@testable import PetCore

@Test(arguments: [
    (1.0, 0.90, 0.90, 1.0),
    (0.95, 0.85, 0.90, 1.0),
    (0.50, 0.40, 0.50, 0.60),
    (0.02, 0.00, 0.02, 0.12),
])
func pettingDuringRecoveryAppliesToBaseMood(
    initial: Double, disturbed: Double, petted: Double, recovered: Double
) {
    var cycle = SleepCycle(needs: Needs(mood: initial))
    cycle.disturb()
    #expect(abs(cycle.needs.mood - disturbed) < 1e-12)
    cycle.pet()
    #expect(abs(cycle.needs.mood - petted) < 1e-12)
    cycle.advance(by: 60)
    #expect(!cycle.isRecovering)
    #expect(abs(cycle.needs.mood - (recovered - 0.05 * 60 / 3600)) < 1e-12)
}

@Test func pettingHalfwayThroughRecoveryKeepsTheOriginalDeadline() {
    var cycle = SleepCycle(needs: Needs(mood: 0.95))
    cycle.disturb()
    cycle.advance(by: 30)
    cycle.pet()
    #expect(abs(cycle.needs.mood - 0.95) < 1e-12)
    #expect(cycle.isRecovering)
    cycle.advance(by: 30)
    #expect(!cycle.isRecovering)
    #expect(abs(cycle.needs.mood - (1 - 0.05 * 30 / 3600)) < 1e-12)
}

@Test(arguments: [0.02, 0.22, 0.46, 0.95])
func repeatedDisturbanceOnlyRenewsTheTemporaryMoodLoss(level: Double) {
    var cycle = SleepCycle(needs: Needs(mood: level))
    var control = cycle
    cycle.disturb()
    cycle.advance(by: 30)
    control.advance(by: 30)
    cycle.disturb()
    #expect(cycle.needs.mood == max(0, control.needs.mood - 0.1))
    if level == 0.22 { #expect(cycle.mood == .aloof) }
    if level == 0.46 { #expect(cycle.mood == .bored) }
    for _ in 0..<60 { cycle.advance(by: 1) }
    control.advance(by: 60)
    #expect(!cycle.isRecovering)
    #expect(cycle.needs == control.needs && cycle.mood == control.mood)
}

@Test func sleepStartsAndEndsAtPhaseBoundaries() {
    var pet = PetSimulation()
    var rng = TestRandom()
    func advance(_ seconds: Double) {
        _ = pet.handle(.status, elapsed: seconds, using: &rng)
    }
    advance(1199.5)
    #expect(!pet.sleep.isSleeping && pet.timeUntilTransition == 0.5)
    advance(0.5)
    #expect(pet.sleep.isSleeping && pet.timeUntilTransition == 1800)
    #expect(pet.sleep.needs.energy < 1)
    advance(1799)
    #expect(pet.sleep.isSleeping && pet.sleep.needs.energy == 1)
    advance(1)
    #expect(!pet.sleep.isSleeping && pet.timeUntilTransition > 2 * 3600)
}

@Test func tiredSenecaSleepsThroughHungerAtNight() {
    var cycle = SleepCycle(needs: Needs(satiety: 0.2, energy: 0.30))
    var rng = TestRandom()
    _ = cycle.align(at: utc(2), using: &rng)
    #expect(cycle.mood == .hungry && cycle.isSleeping)
    cycle.advance(by: 1800)
    #expect(abs(cycle.needs.energy - 0.40) < 1e-12)
    #expect(abs(cycle.needs.satiety - 0.1875) < 1e-12)
    #expect(abs(cycle.needs.mood - 0.975) < 1e-12)
    #expect(cycle.mood == .hungry && cycle.isSleeping)
}

@Test func wakingUpSpendsTheRestOfTheIntervalAwake() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(energy: 0.30)))
    var rng = TestRandom()
    #expect(pet.sleep.mood == .sleepy && !pet.sleep.isSleeping)
    _ = pet.handle(.status, elapsed: 65 * 60, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(abs(pet.sleep.needs.energy - (0.30 + 0.10 - 0.10 * 35 / 60)) < 1e-12)
}

@Test func fullDayRestoresEnergyRegardlessOfTickSize() {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(12), using: &rng)
    var stepped = pet
    var smallRng = rng
    _ = pet.handle(.status, elapsed: 24 * 3600, using: &rng)
    var sleepingMinutes = 0
    for _ in 0..<(24 * 60) {
        if stepped.sleep.isSleeping { sleepingMinutes += 1 }
        _ = stepped.handle(.status, elapsed: 60, using: &smallRng)
    }
    #expect((9 * 60...13 * 60).contains(sleepingMinutes))
    #expect(!pet.sleep.isSleeping && !stepped.sleep.isSleeping)
    #expect(pet.timeUntilTransition == stepped.timeUntilTransition)
    #expect(pet.sleep.needs == stepped.sleep.needs)
    #expect(pet.sleep.mood == stepped.sleep.mood && pet.sleep.mood == .aloof)
    #expect(rng.state == smallRng.state)
}

@Test func sleepIgnoresInvalidTime() {
    var pet = PetSimulation(offlineFor: 1500)
    var rng = TestRandom()
    let before = pet
    for seconds in [0.0, -1, .nan, .infinity, -.infinity] {
        _ = pet.handle(.status, elapsed: seconds, using: &rng)
        #expect(pet.sleep.needs == before.sleep.needs)
        #expect(pet.sleep.mood == before.sleep.mood)
        #expect(pet.sleep.isSleeping == before.sleep.isSleeping)
        #expect(pet.timeUntilTransition == before.timeUntilTransition)
    }
}

@Test func oneLongTickPreservesSerenityReachedDuringSleep() {
    var cycle = SleepCycle(needs: Needs(satiety: 0.82, energy: 0.78))
    var rng = TestRandom()
    _ = cycle.align(at: utc(2), using: &rng)
    var stepped = cycle
    cycle.advance(by: 3600)
    stepped.advance(by: 2400)
    #expect(stepped.mood == .serene)
    stepped.advance(by: 1200)
    #expect(stepped.mood == .serene)
    #expect(cycle.mood == stepped.mood)
}

@Test func longAbsenceKeepsTheLastPartialPhase() {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(12), using: &rng)
    _ = pet.handle(.status, elapsed: 365 * 24 * 3600 + 600, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(pet.sleep.mood == .aloof)
    #expect(pet.sleep.needs.satiety == 0 && pet.sleep.needs.mood == 0)
    #expect((0.68...0.89).contains(pet.sleep.needs.energy))
}
