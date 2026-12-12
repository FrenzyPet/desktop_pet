import PetCore
import Testing

@Test func sleepStartsAndEndsAtPhaseBoundaries() {
    var cycle = SleepCycle()
    #expect(!cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 1200)
    cycle.advance(by: 1199.5)
    #expect(!cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 0.5)
    cycle.advance(by: 0.5)
    #expect(cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 2400)
    #expect(cycle.needs.energy < 1)
    cycle.advance(by: 2399)
    #expect(cycle.isSleeping)
    #expect(cycle.needs.energy == 1)
    cycle.advance(by: 1)
    #expect(!cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 1200)
}

@Test func tiredSenecaSleepsEvenWhenHungry() {
    var cycle = SleepCycle(needs: Needs(satiety: 0.2, energy: 0.30))
    #expect(cycle.mood == .hungry)
    #expect(cycle.isSleeping)
    cycle.advance(by: 1800)
    #expect(abs(cycle.needs.energy - 0.40) < 1e-12)
    #expect(abs(cycle.needs.satiety - 0.1375) < 1e-12)
    #expect(abs(cycle.needs.mood - 0.975) < 1e-12)
    #expect(cycle.mood == .hungry)
    #expect(cycle.isSleeping)
}

@Test func wakingUpSpendsTheRestOfTheIntervalAwake() {
    var cycle = SleepCycle(needs: Needs(energy: 0.30))
    #expect(cycle.mood == .sleepy)
    cycle.advance(by: 45 * 60)
    #expect(!cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 15 * 60)
    #expect(abs(cycle.needs.energy - 0.425) < 1e-12)
    #expect(cycle.mood == .content)
}

@Test func nightOfNapsRestoresEnergyRegardlessOfTickSize() {
    var night = SleepCycle(needs: Needs(energy: 0.2))
    var stepped = night
    night.advance(by: 8 * 3600)
    var sleepingMinutes = 0
    for _ in 0..<(8 * 60) {
        if stepped.isSleeping { sleepingMinutes += 1 }
        stepped.advance(by: 60)
    }
    #expect(sleepingMinutes == 320)
    #expect(night.isSleeping == stepped.isSleeping)
    #expect(night.timeUntilTransition == stepped.timeUntilTransition)
    #expect(night.needs == stepped.needs)
    #expect(night.mood == stepped.mood)
    #expect(abs(night.needs.energy - 29.0 / 30) < 1e-12)
    #expect(night.needs.satiety < 1e-12)
    #expect(abs(night.needs.mood - 0.6) < 1e-12)
    #expect(night.mood == .hungry)
}

@Test func sleepIgnoresInvalidTime() {
    var cycle = SleepCycle()
    cycle.advance(by: 1500)
    let before = cycle
    for seconds in [0.0, -1, .nan, .infinity, -.infinity] {
        cycle.advance(by: seconds)
        #expect(cycle.needs == before.needs)
        #expect(cycle.mood == before.mood)
        #expect(cycle.isSleeping == before.isSleeping)
        #expect(cycle.timeUntilTransition == before.timeUntilTransition)
    }
}

@Test func oneLongTickPreservesSerenityReachedDuringANap() {
    var cycle = SleepCycle(needs: Needs(satiety: 0.9, energy: 0.78))
    var stepped = cycle
    cycle.advance(by: 3600)
    stepped.advance(by: 2400)
    #expect(stepped.mood == .serene)
    stepped.advance(by: 1200)
    #expect(stepped.mood == .serene)
    #expect(cycle.mood == stepped.mood)
}

@Test func longAbsenceKeepsTheLastPartialPhase() {
    var cycle = SleepCycle()
    cycle.advance(by: 365 * 24 * 3600 + 600)
    #expect(!cycle.isSleeping)
    #expect(cycle.timeUntilTransition == 600)
    #expect(cycle.mood == .aloof)
    #expect(cycle.needs.satiety == 0)
    #expect(cycle.needs.mood == 0)
    #expect(abs(cycle.needs.energy - 59.0 / 60) < 1e-12)
}
