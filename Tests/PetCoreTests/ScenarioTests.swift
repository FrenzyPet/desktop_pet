import Foundation
import PetCore
import Testing

@Test func sixHoursWithoutFoodIncludeNapsAndHiddenTime() {
    var pet = PetSimulation()
    var rng = TestRandom()
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(pet.sleep.mood == .serene)

    // Через два часа сытость уже ниже порога входа в безмятежность, но выше порога выхода.
    _ = pet.handle(.suspend, elapsed: 2 * 3600, using: &rng)
    #expect(abs(pet.sleep.needs.satiety - 0.75) < 1e-12)
    #expect(pet.sleep.mood == .serene)

    // Сытость достигает 30% через 5 ч 36 мин, посреди дремоты.
    _ = pet.handle(.resume, elapsed: 3 * 3600 + 36 * 60 - 1, using: &rng)
    #expect(pet.sleep.mood == .content)
    _ = pet.handle(.suspend, elapsed: 1, using: &rng)
    #expect(pet.sleep.isSleeping)
    #expect(abs(pet.sleep.needs.satiety - 0.30) < 1e-12)
    #expect(pet.sleep.mood == .hungry)

    _ = pet.handle(.resume, elapsed: 24 * 60, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(pet.sleep.mood == .hungry)
    #expect(abs(pet.sleep.needs.satiety - 0.25) < 1e-12)
    #expect(pet.sleep.needs.energy == 1)
    #expect(abs(pet.sleep.needs.mood - 0.70) < 1e-12)
}

@Test func overnightRecoveryDependsOnWhetherTheMacSlept() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(energy: 0.20)))
    var rng = TestRandom()
    #expect(pet.sleep.mood == .sleepy)
    _ = pet.handle(.suspend, elapsed: 0, using: &rng)
    var sleepingMac = pet

    let night = 8.0 * 3600
    _ = pet.handle(.resume, elapsed: night, using: &rng)
    _ = sleepingMac.handle(.resume, elapsed: night, systemSleep: night, using: &rng)

    // На работающем Mac проходят восемь циклов, на спящем — шесть.
    // В восьмом цикле энергия успевает достичь 100% до начала бодрствования.
    #expect(abs(pet.sleep.needs.energy - 29.0 / 30) < 1e-12)
    #expect(pet.sleep.needs.satiety < 1e-12)
    #expect(abs(pet.sleep.needs.mood - 0.60) < 1e-12)
    #expect(abs(sleepingMac.sleep.needs.energy - 0.80) < 1e-12)
    #expect(abs(sleepingMac.sleep.needs.satiety - 0.25) < 1e-12)
    #expect(abs(sleepingMac.sleep.needs.mood - 0.70) < 1e-12)
    for cycle in [pet.sleep, sleepingMac.sleep] {
        #expect(cycle.isSleeping)
        #expect(cycle.timeUntilTransition == 40 * 60)
        #expect(cycle.mood == .hungry)
    }
}

@Test func weekOfflineResumesSavedNapAndCountsOnlySixHours() throws {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(energy: 0.25)))
    var rng = TestRandom()
    _ = pet.handle(.suspend, elapsed: 30 * 60, using: &rng)
    let exit = Date(timeIntervalSince1970: 1_800_000_000)
    let data = try JSONEncoder().encode(PetState(sleep: pet.sleep, savedAt: exit))
    let saved = try JSONDecoder().decode(PetState.self, from: data)
    #expect(saved.savedAt == exit)

    // При 35% энергии сонливость сохраняется только благодаря истории Mood.
    #expect(abs(saved.sleep.needs.energy - 0.35) < 1e-12)
    #expect(saved.sleep.mood == .sleepy)
    let launch = exit.addingTimeInterval(7 * 24 * 3600)
    var restored = PetSimulation(
        sleep: saved.sleep, offlineFor: launch.timeIntervalSince(saved.savedAt))
    #expect(restored.sleep.isSleeping)
    #expect(restored.sleep.timeUntilTransition == 10 * 60)
    #expect(restored.sleep.mood == .hungry)
    #expect(abs(restored.sleep.needs.energy - 0.95) < 1e-12)
    #expect(abs(restored.sleep.needs.satiety - 0.1875) < 1e-12)
    #expect(abs(restored.sleep.needs.mood - 0.675) < 1e-12)

    _ = restored.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    _ = restored.handle(.suspend, elapsed: 10 * 60, using: &rng)
    #expect(!restored.sleep.isSleeping)
    #expect(restored.sleep.timeUntilTransition == 20 * 60)
    #expect(abs(restored.sleep.needs.satiety - 1.0 / 6) < 1e-12)
    #expect(abs(restored.sleep.needs.energy - 59.0 / 60) < 1e-12)
}
