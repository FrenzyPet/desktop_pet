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
    #expect(abs(restored.sleep.needs.satiety - 0.9) < 1e-12)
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
    #expect(pet.isNapping && abs(pet.sleep.needs.satiety - 0.85) < 1e-12)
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

@Test(arguments: [DayShift.early, .regular, .late])
func dayShiftMovesEveryBoundaryTogether(shift: DayShift) throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(5), using: &rng)
    let wake = try #require(pet.sleep.schedule).nextWake
    _ = pet.handle(.setDayShift(shift), elapsed: 0, using: &rng)
    let offset = shift.rawValue
    #expect(shift.wakeWindow == (540 + offset)...(625 + offset))
    #expect(shift.wakeWindow.lowerBound > 360 && 1500 + offset < 1800)
    #expect(pet.timeUntilTransition == Double(wake + offset - 300) * 60)
    _ = pet.handle(.status, elapsed: pet.timeUntilTransition, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    #expect(plan.shift == shift && plan.wake == wake && !pet.sleep.isSleeping)
    func date(_ minutes: Int) -> Date { utc(0, minutes + offset).date }
    #expect(pet.sleep.lunch == date(plan.lunch)..<date(plan.lunchEnd))
    for boundary in [
        plan.nap, plan.nap + 30, plan.eveningNap, plan.eveningNap + 30,
        plan.bedtime, 1440 + plan.nextWake,
    ] {
        let sleeping = pet.sleep.isSleeping
        #expect(pet.localTime.date.addingTimeInterval(pet.timeUntilTransition) == date(boundary))
        _ = pet.handle(.status, elapsed: pet.timeUntilTransition, using: &rng)
        #expect(pet.sleep.isSleeping != sleeping)
    }
}

@Test func dayShiftAtSixKeepsThisMorningsAlarmEvenWithoutATickAtSix() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(5, 59), using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    let delay = pet.timeUntilTransition - 7200
    let early = pet.handle(.setDayShift(.early), elapsed: 0, using: &rng)
    #expect(early == [.schedule(.after(delay))])
    let late = pet.handle(.setDayShift(.late), elapsed: 60, using: &rng)
    #expect(late.isEmpty && pet.isNapping && pet.timeUntilTransition == delay - 60)
    let data = try JSONEncoder().encode(PetState(sleep: pet.sleep, savedAt: pet.localTime.date))
    let state = try JSONDecoder().decode(PetState.self, from: data)
    var restored = PetSimulation(saved: state, at: utc(6), using: &rng)
    #expect(restored.sleep.schedule?.shift == .early && restored.sleep.dayShift == .late)
    #expect(restored.timeUntilTransition == delay - 60)
    _ = restored.handle(.systemWake, elapsed: 24 * 3600, systemSleep: 24 * 3600, using: &rng)
    let plan = try #require(restored.sleep.schedule)
    #expect(plan.shift == .late && restored.sleep.isSleeping)
    #expect(restored.timeUntilTransition == Double(plan.wake + 120 - 360) * 60)
}

@Test func dayShiftLeavesCurrentNapAndTodaysRemainingPlansAlone() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(12), using: &rng)
    _ = pet.handle(.status, elapsed: pet.timeUntilTransition + 60, using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    let seed = rng.state
    let commands = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    #expect(commands.isEmpty && pet.isNapping && pet.timeUntilTransition == 1740)
    #expect(pet.sleep.schedule == plan && rng.state == seed)
    _ = pet.handle(.status, elapsed: 7200, using: &rng)
    #expect(!pet.sleep.isSleeping)
    #expect(pet.timeUntilTransition == Double(plan.eveningNap - plan.nap - 121) * 60)
}

@Test(arguments: [("2026-03-29T00:00:00Z", -1), ("2026-10-24T23:00:00Z", 1)])
func shiftedWakeSurvivesMacSleepAcrossDST(instant: String, extraHours: Int) throws {
    let time = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: instant)),
        zone: try #require(TimeZone(identifier: "Europe/Berlin")))
    var rng = TestRandom()
    var pet = PetSimulation(at: time, using: &rng)
    _ = pet.handle(.setDayShift(.early), elapsed: 0, using: &rng)
    let wake = try #require(pet.sleep.schedule).nextWake - 120
    let duration = Double(wake - 60 + extraHours * 60) * 60
    #expect(pet.timeUntilTransition == duration)
    _ = pet.handle(.systemWake, elapsed: duration, systemSleep: duration, using: &rng)
    #expect(!pet.sleep.isSleeping && pet.localTime.hour == wake / 60)
    #expect(pet.sleep.schedule?.shift == .early)
}

@Test func shiftedDayAfterFlightUsesLocalTimeAndKeepsTheSamePlan() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(4), using: &rng)
    _ = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 9 * 3600, systemSleep: 9 * 3600, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    let lunch = try #require(pet.sleep.lunch)
    let east = LocalTime(
        date: pet.localTime.date, zone: try #require(TimeZone(secondsFromGMT: 7200)))
    _ = pet.handle(.systemWake, elapsed: 0, at: east, using: &rng)
    #expect(pet.sleep.schedule == plan && plan.shift == .late)
    #expect(pet.sleep.lunch?.lowerBound == lunch.lowerBound.addingTimeInterval(-7200))
    #expect(pet.timeUntilTransition == Double(plan.nap + 120 - 15 * 60) * 60)
}

@Test func versionOneWithoutDayShiftKeepsItsPlan() throws {
    let json = """
        {"version":1,"savedAt":43200,
         "sleep":{"isSleeping":false,"mood":"content","elapsed":3600,
          "phaseStart":{"satiety":0.6,"energy":0.5,"mood":1},
          "zone":{"identifier":"GMT"},
          "schedule":{"day":0,"wake":600,"lunch":780,"lunchEnd":840,
                      "nap":890,"eveningNap":1120,"bedtime":1445,"nextWake":611}}}
        """
    let saved = try JSONDecoder().decode(PetState.self, from: Data(json.utf8))
    var rng = TestRandom()
    let pet = PetSimulation(saved: saved, at: utc(12), using: &rng)
    #expect(pet.sleep.dayShift == .regular && pet.sleep.needs == saved.sleep.needs)
    #expect(pet.sleep.schedule == saved.sleep.schedule && rng.state == TestRandom().state)
    #expect(pet.timeUntilTransition == 170 * 60)
    #expect(pet.sleep.lunch == utc(13).date..<utc(14).date)
}

@Test(arguments: [("2026-03-29T00:00:00Z", 60), ("2026-10-24T23:00:00Z", 90)])
func shiftedBedtimeInMissingOrRepeatedHour(instant: String, minutes: Int) throws {
    // Поздний отбой в 02:30. Весной он переходит на 03:00, осенью берём первые 02:30.
    struct FixedRandom: RandomNumberGenerator {
        mutating func next() -> UInt64 { UInt64.max / 4 * 3 }
    }
    let one = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: instant)),
        zone: try #require(TimeZone(identifier: "Europe/Berlin")))
    var rng = FixedRandom()
    var pet = PetSimulation(at: one.adding(-21 * 3600), using: &rng)
    _ = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 21 * 3600, systemSleep: 21 * 3600, using: &rng)
    let plan = try #require(pet.sleep.schedule)
    try #require(plan.bedtime == 1470 && plan.shift == .late)
    #expect(!pet.sleep.isSleeping && pet.timeUntilTransition == Double(minutes * 60))
    _ = pet.handle(.status, elapsed: Double(minutes * 60), using: &rng)
    #expect(pet.sleep.isSleeping)
    let saved = PetState(sleep: pet.sleep, savedAt: pet.localTime.date)
    let restored = PetSimulation(saved: saved, at: pet.localTime.adding(1800), using: &rng)
    #expect(
        restored.sleep.isSleeping && restored.timeUntilTransition == pet.timeUntilTransition - 1800)
}

@Test func dayShiftStaysPendingWhenMovingWestAcrossSix() throws {
    var rng = TestRandom()
    let morning = utc(6, 15)
    let west = LocalTime(
        date: morning.date, zone: try #require(TimeZone(secondsFromGMT: -5 * 3600)))
    var pet = PetSimulation(at: morning, using: &rng)
    let today = try #require(pet.sleep.schedule)
    let remaining = pet.timeUntilTransition
    _ = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 0, at: west, using: &rng)
    #expect(pet.sleep.isSleeping && pet.sleep.schedule?.shift == .regular)
    #expect(pet.timeUntilTransition == remaining + 5 * 3600)

    let data = try JSONEncoder().encode(PetState(sleep: pet.sleep, savedAt: west.date))
    let state = try JSONDecoder().decode(PetState.self, from: data)
    var restored = PetSimulation(saved: state, at: west, using: &rng)
    let seed = rng.state
    _ = restored.handle(.systemWake, elapsed: 0, at: morning, using: &rng)
    #expect(restored.sleep.schedule == today && restored.timeUntilTransition == remaining)
    #expect(rng.state == seed && restored.sleep.dayShift == .late)
    _ = restored.handle(.systemWake, elapsed: 86400, systemSleep: 86400, using: &rng)
    #expect(restored.sleep.schedule?.shift == .late)
}

@Test func dayShiftBeforeSixPreservesTheNightAcrossRestartAndFlight() throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(5, 59), using: &rng)
    let night = try #require(pet.sleep.schedule)
    _ = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    _ = pet.handle(.autosave, elapsed: 16 * 60, using: &rng)
    let saved = PetState(sleep: pet.sleep, savedAt: pet.localTime.date)
    var restored = PetSimulation(saved: saved, at: pet.localTime, using: &rng)
    let morning = try #require(restored.sleep.schedule)
    let west = LocalTime(
        date: saved.savedAt, zone: try #require(TimeZone(secondsFromGMT: -5 * 3600)))
    _ = pet.handle(.systemWake, elapsed: 0, at: west, using: &rng)
    _ = restored.handle(.systemWake, elapsed: 0, at: west, using: &rng)
    #expect(restored.sleep.schedule == night && restored.sleep.isSleeping)
    #expect(restored.timeUntilTransition == pet.timeUntilTransition)
    // Новый выбор до местных 06:00 заменяет сдвиг уже знакомого утреннего плана.
    _ = restored.handle(.setDayShift(.early), elapsed: 0, using: &rng)
    #expect(restored.timeUntilTransition == pet.timeUntilTransition - 4 * 3600)
    _ = restored.handle(.status, elapsed: restored.timeUntilTransition, using: &rng)
    #expect(restored.sleep.schedule?.shift == .early && !restored.sleep.isSleeping)
    #expect(restored.sleep.schedule?.wake == morning.wake)
}

@Test func shiftedBedtimeInMissingHalfHourUsesFirstAvailableMinute() throws {
    struct FixedRandom: RandomNumberGenerator {
        mutating func next() -> UInt64 { UInt64.max / 8 * 5 }
    }
    // На острове Лорд-Хау за 01:59 наступает 02:30. Отбой выбран на 02:15.
    let start = LocalTime(
        date: try #require(ISO8601DateFormatter().date(from: "2026-10-03T15:00:00Z")),
        zone: try #require(TimeZone(identifier: "Australia/Lord_Howe")))
    var rng = FixedRandom()
    var pet = PetSimulation(at: start.adding(-21 * 3600), using: &rng)
    _ = pet.handle(.setDayShift(.late), elapsed: 0, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 21 * 3600, systemSleep: 21 * 3600, using: &rng)
    try #require(pet.sleep.schedule?.bedtime == 1455)
    #expect(!pet.sleep.isSleeping && pet.timeUntilTransition == 1800)
    _ = pet.handle(.status, elapsed: 1799, using: &rng)
    #expect(!pet.sleep.isSleeping && pet.timeUntilTransition == 1)
    _ = pet.handle(.status, elapsed: 1, using: &rng)
    #expect(pet.sleep.isSleeping)
    let saved = PetState(sleep: pet.sleep, savedAt: pet.localTime.date)
    let restored = PetSimulation(saved: saved, at: start.adding(3600), using: &rng)
    #expect(
        restored.sleep.isSleeping && restored.timeUntilTransition == pet.timeUntilTransition - 1800)
}

@Test func dayShiftSurvivesTwoDayBoundariesAcrossTheDateLine() throws {
    let date = utc(16, 15).date
    let east = LocalTime(date: date, zone: try #require(TimeZone(secondsFromGMT: 14 * 3600)))
    let west = LocalTime(date: date, zone: try #require(TimeZone(secondsFromGMT: -12 * 3600)))
    var rng = TestRandom()
    var pet = PetSimulation(at: east, using: &rng)
    let today = try #require(pet.sleep.schedule)
    _ = pet.handle(.setDayShift(.late), elapsed: 0, at: east, using: &rng)
    _ = pet.handle(.systemWake, elapsed: 0, at: west, using: &rng)
    #expect(pet.sleep.schedule?.day == today.day - 2 && pet.sleep.schedule?.shift == .regular)
    _ = pet.handle(.systemWake, elapsed: 0, at: east, using: &rng)
    #expect(pet.sleep.schedule == today && pet.sleep.dayShift == .late)
}

@Test(arguments: DayShift.allCases)
func activeHoursMoveWithTheDayShift(shift: DayShift) throws {
    var rng = TestRandom()
    var pet = PetSimulation(at: utc(5), using: &rng)
    _ = pet.handle(.setDayShift(shift), elapsed: 0, using: &rng)
    _ = pet.handle(.status, elapsed: pet.timeUntilTransition, using: &rng)
    try #require(pet.sleep.schedule?.shift == shift && !pet.sleep.isSleeping)
    _ = pet.handle(
        .place(facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500),
        elapsed: 0, using: &rng)
    _ = pet.handle(.start(walkingTo: nil), elapsed: 0, using: &rng)
    func settle(_ hour: Int) throws -> Double {
        try #require(pet.behavior(localHour: (hour + shift.rawValue / 60 + 24) % 24).scores).settle
    }
    // Часы обычного режима: дневное окно 9..<23 сдвигается вместе с подъёмом и отбоем.
    let day = try settle(15)
    #expect(try settle(9) == day && settle(22) == day)
    #expect(try settle(8) > day && settle(23) > day)
}
