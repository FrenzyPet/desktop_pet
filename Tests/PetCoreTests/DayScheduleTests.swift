import Foundation
import Testing

@testable import PetCore

@Test(arguments: [false, true])
func dailyWindowsIncludeBothEndpoints(latest: Bool) throws {
    struct EndpointRandom: RandomNumberGenerator {
        let value: UInt64
        mutating func next() -> UInt64 { value }
    }
    var rng = EndpointRandom(value: latest ? .max : 1)
    var pet = PetSimulation(at: utc(8), using: &rng)
    let plan = try #require(pet.sleep.schedule)
    #expect(plan.wake == (latest ? 10 * 60 + 25 : 9 * 60))
    #expect(plan.nextWake == plan.wake)
    #expect(plan.lunch == (latest ? 13 * 60 + 10 : 12 * 60 + 50))
    #expect(plan.lunchEnd == (latest ? 14 * 60 + 10 : 13 * 60 + 50))
    #expect(plan.nap == (latest ? 15 * 60 : 14 * 60 + 30))
    #expect(plan.eveningNap == (latest ? 19 * 60 : 18 * 60 + 30))
    _ = pet.handle(.status, elapsed: 2 * 3600 + 25 * 60, using: &rng)
    #expect(!pet.sleep.isSleeping)
}

@Test func earlierDraftScheduleKeepsValidTimesAndMovesOnlyOutliers() throws {
    let json = """
        {"isSleeping":true,"mood":"content","elapsed":3600,
         "phaseStart":{"satiety":0.6,"energy":0.5,"mood":1},
         "schedule":{"day":0,"wake":660,"lunch":765,"lunchEnd":855,
                     "nap":855,"eveningNap":1080,"bedtime":1445,"nextWake":611}}
        """
    let cycle = try JSONDecoder().decode(SleepCycle.self, from: Data(json.utf8))
    #expect(
        cycle.schedule
            == DaySchedule(
                day: 0, wake: 625, lunch: 770, lunchEnd: 850,
                nap: 870, eveningNap: 1110, bedtime: 1445, nextWake: 611))
    #expect(cycle.needs.energy == 0.7)
}

@Test func midnightKeepsLateBedtimeAndTheChosenWakeAcrossRestart() throws {
    var rng = TestRandom(state: 4)
    var pet = PetSimulation(at: utc(22), using: &rng)
    let schedule = try #require(pet.sleep.schedule)
    try #require(schedule.bedtime > 1440)
    _ = pet.handle(.status, elapsed: 7200, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(pet.timeUntilTransition == Double(schedule.bedtime - 1440) * 60)
    let data = try JSONEncoder().encode(PetState(sleep: pet.sleep, savedAt: pet.localTime.date))
    let state = try JSONDecoder().decode(PetState.self, from: data)
    let seed = rng.state
    var restored = PetSimulation(saved: state, at: utc(24), using: &rng)
    #expect(restored.sleep.schedule == schedule && rng.state == seed)
    _ = restored.handle(.status, elapsed: restored.timeUntilTransition, using: &rng)
    #expect(restored.sleep.isSleeping)
    let night = Double(1440 + schedule.nextWake - schedule.bedtime) * 60
    #expect(restored.timeUntilTransition == night)
    _ = restored.handle(.systemWake, elapsed: night, systemSleep: night, using: &rng)
    #expect(!restored.sleep.isSleeping)
    let next = try #require(restored.sleep.schedule)
    #expect(next.day == schedule.day + 1 && next.wake == schedule.nextWake)
    #expect(next.isValid)
}

@Test func changingZonesPreservesLocalTimesAndReplacesTheNightTimer() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(2), using: &rng)
    let night = try #require(pet.sleep.schedule)
    let start = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(start.first == .play(.pose(.sleep)))
    let remaining = pet.timeUntilTransition
    let east = LocalTime(
        date: pet.localTime.date, zone: try #require(TimeZone(secondsFromGMT: 7200)))
    let commands = pet.handle(.systemWake, elapsed: 0, at: east, using: &rng)
    #expect(commands == [.schedule(.after(remaining - 7200))])
    #expect(pet.sleep.schedule == night && pet.sleep.needs == Needs())
    let noon = LocalTime(date: east.date, zone: try #require(TimeZone(secondsFromGMT: 36000)))
    let wake = pet.handle(.systemWake, elapsed: 0, at: noon, using: &rng)
    #expect(wake.first == .play(.pose(.sit)))
    #expect(!pet.sleep.isSleeping && pet.sleep.needs == Needs())
    let day = try #require(pet.sleep.schedule)
    let west = LocalTime(date: east.date, zone: try #require(TimeZone(secondsFromGMT: 32400)))
    _ = pet.handle(.status, elapsed: 0, at: west, using: &rng)
    #expect(pet.sleep.schedule == day)
    #expect(pet.timeUntilTransition == Double(day.nap - 11 * 60) * 60)
}

@Test(arguments: [("2026-03-29T00:00:00Z", -1), ("2026-10-24T23:00:00Z", 1)])
func wakeUsesLocalClockAcrossDST(instant: String, extraHours: Int) throws {
    let time = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: instant)),
        zone: try #require(TimeZone(identifier: "Europe/Berlin")))
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    let wake = try #require(pet.sleep.schedule).nextWake
    #expect(time.hour == 1 && pet.sleep.isSleeping)
    let duration = Double(wake - 60 + extraHours * 60) * 60
    #expect(pet.timeUntilTransition == duration)
    _ = pet.handle(.status, elapsed: duration - 1, using: &rng)
    #expect(pet.sleep.isSleeping && pet.timeUntilTransition == 1)
    _ = pet.handle(.status, elapsed: 1, using: &rng)
    #expect(!pet.sleep.isSleeping && pet.localTime.hour == wake / 60)
}

@Test func missedLunchDoesNotFeedOrReplayAnythingOnLaunch() throws {
    var rng = TestRandom()
    let pet = PetSimulation(at: utc(12), using: &rng)
    let day = try #require(pet.sleep.schedule)
    let state = PetState(sleep: pet.sleep, savedAt: pet.localTime.date)
    var restored = PetSimulation(saved: state, at: utc(16), using: &rng)
    #expect(restored.sleep.schedule == day)
    #expect(abs(restored.sleep.needs.satiety - 0.5) < 1e-12)
    #expect(restored.timeUntilTransition == Double(day.eveningNap - 16 * 60) * 60)
    let start = restored.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(start.count == 2 && start.first == .play(.pose(.sit)))
}

@Test func longMacSleepCanEndAtNightEvenWhenSixHoursWouldLeaveSenecaAwake() {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(11), using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    let commands = pet.handle(.systemWake, elapsed: 15 * 3600, systemSleep: 15 * 3600, using: &rng)
    #expect(commands.first == .play(.pose(.sleep)))
    #expect(pet.isNapping && abs(pet.sleep.needs.satiety - 0.25) < 1e-12)
}

@Test func restartAfterFlightKeepsTheDayAndMatchesSleepingMac() throws {
    // Полдень в UTC+10. В поясе прилёта в этот же момент было два часа ночи.
    let departure = LocalTime(
        date: utc(2).date, zone: try #require(TimeZone(secondsFromGMT: 36000)))
    let arrival = utc(12)
    var rng = TestRandom()
    var pet = PetSimulation(at: departure, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    let data = try JSONEncoder().encode(PetState(sleep: pet.sleep, savedAt: departure.date))
    let state = try JSONDecoder().decode(PetState.self, from: data)
    let restored = PetSimulation(saved: state, at: arrival, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 36000, systemSleep: 36000, at: arrival, using: &rng)
    #expect(restored.sleep.schedule == plan)
    #expect(restored.sleep.needs == pet.sleep.needs)
    #expect(restored.timeUntilTransition == pet.timeUntilTransition)
}

@Test func repeatingBedtimeHourDoesNotWakeSenecaOrScheduleANegativeDelay() throws {
    // В Каире часы вернулись с полуночи на 23:00. Первые 23:15 уже прошли.
    let time = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: "2026-10-29T21:00:00Z")),
        zone: try #require(TimeZone(identifier: "Africa/Cairo")))
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    try #require(time.hour == 23 && (1381..<1440).contains(plan.bedtime))
    let delay = Double(60 + plan.nextWake) * 60
    #expect(pet.timeUntilTransition == delay)
    let start = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    #expect(start == [.play(.pose(.sleep)), .schedule(.after(delay))])
}

@Test func skippedLastHourMovesBedtimeToMidnight() throws {
    // В Нууке после 22:59 наступает 00:00. Отбой в пропущенном часу переносим на 00:00.
    let time = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: "2026-03-29T00:50:00Z")),
        zone: try #require(TimeZone(identifier: "America/Nuuk")))
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    try #require(time.hour == 22 && (1380..<1440).contains(plan.bedtime))
    #expect(pet.timeUntilTransition == 600)
    _ = pet.handle(.status, elapsed: 600, using: &rng)
    #expect(pet.localTime.hour == 0 && pet.sleep.isSleeping)
    #expect(pet.timeUntilTransition == Double(plan.nextWake) * 60)
}
