import Foundation
import Testing

@testable import PetCore

@Test func sixHoursWithoutFoodIncludeNapsAndHiddenTime() {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(11), using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(pet.sleep.mood == .serene)

    // Через два часа сытость уже ниже порога входа в безмятежность, но выше порога выхода.
    _ = pet.handle(.suspend, elapsed: 2 * 3600, using: &rng)
    #expect(abs(pet.sleep.needs.satiety - 0.75) < 1e-12)
    #expect(pet.sleep.mood == .serene)

    // Сытость достигает 30% через 5 ч 36 мин, после первой дремоты.
    _ = pet.handle(.resume, elapsed: 3 * 3600 + 36 * 60 - 1, using: &rng)
    #expect(pet.sleep.mood == .content)
    _ = pet.handle(.suspend, elapsed: 1, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(abs(pet.sleep.needs.satiety - 0.30) < 1e-12)
    #expect(pet.sleep.mood == .hungry)

    _ = pet.handle(.resume, elapsed: 24 * 60, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(pet.sleep.mood == .hungry)
    #expect(abs(pet.sleep.needs.satiety - 0.25) < 1e-12)
    #expect(abs(pet.sleep.needs.energy - 0.55) < 1e-12)
    #expect(abs(pet.sleep.needs.mood - 0.70) < 1e-12)
}

@Test func overnightRecoveryDependsOnWhetherTheMacSlept() {
    var rng = TestRandom()
    let start = utc(1)
    let saved = PetState(sleep: SleepCycle(needs: Needs(energy: 0.20)), savedAt: start.date)
    var pet = PetSimulation(saved: saved, at: start, using: &rng)
    #expect(pet.sleep.mood == .sleepy)
    _ = pet.handle(.suspend, elapsed: 0, using: &rng)
    var sleepingMac = pet

    let night = 7.5 * 3600
    _ = pet.handle(.resume, elapsed: night, using: &rng)
    _ = sleepingMac.handle(.resume, elapsed: night, systemSleep: night, using: &rng)
    #expect(abs(pet.sleep.needs.satiety - 0.0625) < 1e-12)
    #expect(abs(pet.sleep.needs.mood - 0.625) < 1e-12)
    #expect(abs(sleepingMac.sleep.needs.satiety - 0.25) < 1e-12)
    #expect(abs(sleepingMac.sleep.needs.mood - 0.70) < 1e-12)
    for cycle in [pet.sleep, sleepingMac.sleep] {
        #expect(cycle.isSleeping && cycle.needs.energy == 1)
        #expect(cycle.mood == .hungry)
    }
}

@Test func weekOfflineUsesTodaysScheduleAndCountsOnlySixHours() throws {
    var rng = TestRandom()
    var cycle = SleepCycle(needs: Needs(energy: 0.25))
    _ = cycle.align(at: utc(1), using: &rng)
    cycle.advance(by: 1800)
    let exit = utc(1, 30)
    let data = try JSONEncoder().encode(PetState(sleep: cycle, savedAt: exit.date))
    let saved = try JSONDecoder().decode(PetState.self, from: data)
    #expect(saved.savedAt == exit.date)
    #expect(abs(saved.sleep.needs.energy - 0.35) < 1e-12)
    #expect(saved.sleep.mood == .sleepy)
    let launch = utc(12).adding(7 * 24 * 3600)
    let restored = PetSimulation(saved: saved, at: launch, using: &rng)
    #expect(!restored.sleep.isSleeping)
    #expect(restored.sleep.schedule?.day == (saved.sleep.schedule?.day ?? 0) + 8)
    #expect(restored.sleep.mood == .hungry)
    #expect(restored.sleep.needs.energy == 1)
    #expect(abs(restored.sleep.needs.satiety - 0.1875) < 1e-12)
    #expect(abs(restored.sleep.needs.mood - 0.675) < 1e-12)
}
