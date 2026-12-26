import AppKit
import Testing

@testable import DesktopPet
@testable import PetCore

@MainActor
@Test func autosaveKeepsIdleTickAndContinuesWhileHiddenUntilQuit() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    var time = 0.0
    var saves: [DispatchWorkItem] = []
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: try PetSprite(coat: "silver", eyes: "green"), session: try store.open(),
        schedule: { delay, work in
            if delay == 60 { saves.append(work) } else { ticks.append(work) }
        },
        now: { .init(total: time, awake: time) })
    controller.start(walkingTo: nil)
    try #require(saves.count == 1 && ticks.count == 1)
    #expect(try store.load() == nil)

    let nap = controller.simulation.timeUntilTransition
    time = 60
    saves.removeFirst().perform()
    let first = try #require(try store.load())
    #expect(controller.simulation.timeUntilTransition == nap - 60)
    #expect(first.coat == "silver" && first.eyes == "green")
    #expect(ticks.count == 1 && !ticks[0].isCancelled)
    controller.suspend()
    #expect(ticks[0].isCancelled)
    try #require(saves.count == 1)

    time = nap
    saves.removeFirst().perform()
    let saved = try #require(try store.load())
    #expect(saved.sleep.isSleeping)
    #expect(controller.simulation.timeUntilTransition == 1800)
    #expect(ticks.count == 1)
    try #require(saves.count == 1)

    time += 15
    let exit = saved.savedAt.addingTimeInterval(15)
    controller.terminate()
    #expect(saves[0].isCancelled)
    #expect(try store.load()?.savedAt == exit)
    #expect(controller.simulation.timeUntilTransition == 1785)
}

@MainActor
@Test func hiddenQuitAndRestartPreserveTheCurrentNap() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    #expect(try store.load() == nil)
    var time = 0.0
    let first = PetController(
        pet: try PetSprite(), session: try store.open(), now: { .init(total: time, awake: time) })
    first.suspend()
    time += first.simulation.timeUntilTransition
    let exit = PetController.EventTime.noon().local.date.addingTimeInterval(time)
    first.terminate()
    let saved = try #require(try store.load())
    #expect(saved.savedAt == exit)
    #expect(saved.sleep.isSleeping)
    #expect(first.simulation.timeUntilTransition == 1800)

    time += 600
    let second = PetController(
        pet: try PetSprite(), session: try store.open(),
        now: { .init(total: time, awake: time) })
    second.start(walkingTo: nil)
    let restored = second.simulation.sleep
    #expect(restored.isSleeping)
    #expect(second.simulation.timeUntilTransition == 1200)
    #expect(abs(restored.needs.satiety - (1 - 0.025 * time / 3600)) < 1e-12)
    time += 60
    second.terminate()
    #expect(try store.load()?.savedAt == exit.addingTimeInterval(660))
}

@MainActor
@Test func mixedIntervalKeepsTimeAwakeAndDiscardsExcessSleep() throws {
    _ = NSApplication.shared
    var time = PetController.EventTime(total: 100, awake: 80)
    let controller = PetController(pet: try PetSprite(), now: { time })
    controller.suspend()
    // Между событиями Mac работал полчаса и спал десять часов.
    time = .init(total: 100 + 10.5 * 3600, awake: 80 + 1800)
    controller.resume()
    #expect(abs(controller.simulation.sleep.needs.satiety - 0.8375) < 1e-12)
    time = .init(total: time.total + 60, awake: time.awake + 60)
    controller.suspend()
    #expect(!controller.simulation.sleep.isSleeping)
    #expect(abs(controller.simulation.sleep.needs.mood - (1 - 0.05 * (6.5 + 1 / 60.0))) < 1e-12)
}

private func stateJSON(version: Int, elapsed: Int, sleeping: Bool = false) -> String {
    """
    {"version":\(version),"savedAt":0,
     "sleep":{"isSleeping":\(sleeping),"mood":"serene","elapsed":\(elapsed),
              "phaseStart":{"satiety":1,"energy":1,"mood":1}}}
    """
}

@MainActor
@Test(arguments: [(false, 1199), (true, 2399)])
func legacyStateKeepsSleepAndGainsPaletteDefaults(sleeping: Bool, elapsed: Int) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let json = stateJSON(version: 1, elapsed: elapsed, sleeping: sleeping)
    try Data(json.utf8).write(to: url)
    let session = try store.open()
    let legacy = try #require(session.saved)
    #expect(legacy.petSize == .regular)
    #expect(legacy.soundEnabled == nil)
    #expect(legacy.bowlSoundEnabled == nil)
    #expect(legacy.meowEnabled == nil)
    #expect(legacy.trillsEnabled == nil)
    #expect(legacy.sayingFrequency == .regular)
    #expect(legacy.coat == nil && legacy.eyes == nil)
    let controller = PetController(
        pet: try PetSprite(), session: session,
        now: {
            .init(
                total: 0, awake: 0,
                local: .init(date: legacy.savedAt, zone: TimeZone(secondsFromGMT: 7200)!))
        })
    controller.terminate()
    let saved = try #require(try store.load())
    #expect(saved.version == 1)
    #expect(saved.soundEnabled == false)
    #expect(saved.bowlSoundEnabled == false)
    #expect(saved.meowEnabled == false)
    #expect(saved.trillsEnabled == false)
    #expect(saved.sleep.needs == legacy.sleep.needs && saved.sleep.isSleeping)
    #expect(saved.coat == "ginger" && saved.eyes == "amber")
}

@Test func unknownSayingFrequencyFallsBackToRegular() throws {
    let json = stateJSON(version: 1, elapsed: 0).replacing(
        #""version":1"#, with: #""version":1,"sayings":"often""#)
    try #require(json.contains("often"))
    let saved = try JSONDecoder().decode(PetState.self, from: Data(json.utf8))
    #expect(saved.sayingFrequency == .regular)
}

@MainActor
@Test(arguments: [
    "invalid", stateJSON(version: 2, elapsed: 0), stateJSON(version: 1, elapsed: 1200),
    stateJSON(version: 1, elapsed: 2400, sleeping: true),
    #"{"version":0}"#, #"{"version":2,"sleep":"new format"}"#,
])
func unreadableStateDisablesAutosaveAndIsNotOverwrittenOnQuit(json: String) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let invalid = Data(json.utf8)
    try invalid.write(to: url)
    let session = try? PetStore(url: url).open()
    #expect(session == nil)
    let controller = PetController(pet: try PetSprite(), session: session) { _, _ in
        Issue.record("При ошибке загрузки автосохранение должно быть отключено")
    }
    controller.terminate()
    #expect(try Data(contentsOf: url) == invalid)
}

@MainActor
@Test(arguments: [(720, "Asia/Tokyo"), (660, "Asia/Tokyo"), (600, "Unknown/Zone")])
func unusableRoutinePreservesPetAndAutosave(wake: Int, zone: String) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let json = """
        {"version":1,"savedAt":43200,"coat":"silver","eyes":"green",
         "sleep":{"isSleeping":false,"mood":"content","elapsed":3600,
          "phaseStart":{"satiety":0.6,"energy":0.5,"mood":1},
          "zone":{"identifier":"\(zone)"},
          "schedule":{"day":0,"wake":\(wake),"lunch":780,"lunchEnd":840,
                      "nap":890,"eveningNap":1120,"bedtime":1445,"nextWake":611}}}
        """
    try Data(json.utf8).write(to: url)
    let store = PetStore(url: url)
    let session = try store.open()
    let saved = try #require(session.saved)
    #expect(saved.sleep.schedule == nil && saved.sleep.zone == nil)
    #expect(saved.sleep.needs.energy == 0.4)
    var autosave: DispatchWorkItem?
    let controller = PetController(
        pet: try PetSprite(savedCoat: saved.coat, savedEyes: saved.eyes), session: session,
        schedule: { _, work in autosave = work }, now: PetController.EventTime.noon)
    defer { controller.terminate() }
    try #require(autosave).perform()
    let restored = try #require(try store.load())
    #expect(restored.sleep.schedule?.isValid == true && restored.sleep.zone == .gmt)
    #expect(restored.sleep.needs == saved.sleep.needs && restored.sleep.mood == saved.sleep.mood)
    #expect(restored.coat == "silver" && restored.eyes == "green")
}

#if compiler(>=6.2)
    @Test func timeZoneNotificationRefreshesTheRealClock() async {
        // TZ влияет на весь процесс, поэтому проверяем системные часы в отдельном процессе.
        await #expect(processExitsWith: .success) {
            try await MainActor.run {
                _ = NSApplication.shared
                let overlay = try Overlay()
                overlay.applicationDidFinishLaunching(
                    Notification(name: NSApplication.didFinishLaunchingNotification))
                defer {
                    overlay.applicationWillTerminate(
                        Notification(name: NSApplication.willTerminateNotification))
                    overlay.scene.view?.window?.orderOut(nil)
                }
                let controller = try #require(overlay.scene.controller)
                let old = controller.simulation.localTime.zone.identifier
                let next = old == "Asia/Tokyo" ? "Europe/London" : "Asia/Tokyo"
                setenv("TZ", next, 1)
                NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
                try #require(controller.simulation.localTime.zone.identifier == next)
            }
        }
    }
#endif
