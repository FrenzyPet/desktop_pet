import AppKit
import PetCore
import Testing

@testable import DesktopPet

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

    time = 60
    saves.removeFirst().perform()
    let first = try #require(try store.load())
    #expect(first.sleep.timeUntilTransition == 1140)
    #expect(first.coat == "silver" && first.eyes == "green")
    #expect(ticks.count == 1 && !ticks[0].isCancelled)
    controller.suspend()
    #expect(ticks[0].isCancelled)
    try #require(saves.count == 1)

    time = 30 * 60
    saves.removeFirst().perform()
    let saved = try #require(try store.load())
    #expect(saved.sleep.isSleeping)
    #expect(saved.sleep.timeUntilTransition == 1800)
    #expect(ticks.count == 1)
    try #require(saves.count == 1)

    time += 15
    let exit = saved.savedAt.addingTimeInterval(15)
    controller.terminate(at: exit)
    #expect(saves[0].isCancelled)
    #expect(try store.load()?.savedAt == exit)
    #expect(try store.load()?.sleep.timeUntilTransition == 1785)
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
    time += 30 * 60
    let exit = Date(timeIntervalSince1970: 1_800_000_000)
    first.terminate(at: exit)
    let saved = try #require(try store.load())
    #expect(saved.savedAt == exit)
    #expect(saved.sleep.isSleeping)
    #expect(saved.sleep.timeUntilTransition == 1800)

    let second = PetController(
        pet: try PetSprite(), session: try store.open(),
        launchedAt: exit.addingTimeInterval(7 * 24 * 3600),
        now: { .init(total: time, awake: time) })
    second.start(walkingTo: nil)
    let restored = second.simulation.sleep
    #expect(restored.isSleeping)
    #expect(restored.timeUntilTransition == 1800)
    #expect(restored.mood == .hungry)
    #expect(abs(restored.needs.satiety - 0.1875) < 1e-12)
    time += 60
    second.terminate(at: exit.addingTimeInterval(7 * 24 * 3600 + 60))
    #expect(try store.load()?.sleep.timeUntilTransition == 1740)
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
    #expect(abs(controller.simulation.sleep.needs.satiety - 0.1875) < 1e-12)
    time = .init(total: time.total + 60, awake: time.awake + 60)
    controller.suspend()
    #expect(controller.simulation.sleep.timeUntilTransition == 1740)
    #expect(abs(controller.simulation.sleep.needs.mood - (1 - 0.05 * (6.5 + 1 / 60.0))) < 1e-12)
}

private func stateJSON(version: Int, elapsed: Int) -> String {
    """
    {"version":\(version),"savedAt":0,
     "sleep":{"isSleeping":false,"mood":"serene","elapsed":\(elapsed),
              "phaseStart":{"satiety":1,"energy":1,"mood":1}}}
    """
}

@MainActor
@Test func legacyStateKeepsSleepAndGainsPaletteDefaults() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    try Data(stateJSON(version: 1, elapsed: 300).utf8).write(to: url)
    let session = try store.open()
    let legacy = try #require(session.saved)
    #expect(legacy.coat == nil && legacy.eyes == nil)
    let controller = PetController(
        pet: try PetSprite(), session: session, launchedAt: legacy.savedAt,
        now: { .init(total: 0, awake: 0) })
    controller.terminate(at: legacy.savedAt)
    let saved = try #require(try store.load())
    #expect(saved.version == 1)
    #expect(saved.sleep.timeUntilTransition == 900)
    #expect(saved.coat == "ginger" && saved.eyes == "amber")
}

@MainActor
@Test(arguments: [
    "invalid", stateJSON(version: 2, elapsed: 0), stateJSON(version: 1, elapsed: 1200),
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
