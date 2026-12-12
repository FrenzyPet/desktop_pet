import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test func hiddenQuitAndRestartPreserveTheCurrentNap() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    #expect(try store.load() == nil)
    var time = 0.0
    let first = PetController(
        pet: try PetSprite(), store: store, now: { .init(total: time, awake: time) })
    first.suspend()
    time += 30 * 60
    let exit = Date(timeIntervalSince1970: 1_800_000_000)
    first.terminate(at: exit)
    let saved = try #require(try store.load())
    #expect(saved.savedAt == exit)
    #expect(saved.sleep.isSleeping)
    #expect(saved.sleep.timeUntilTransition == 1800)

    let second = PetController(
        pet: try PetSprite(), store: store, launchedAt: exit.addingTimeInterval(7 * 24 * 3600),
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
@Test(arguments: [
    "invalid", stateJSON(version: 2, elapsed: 0), stateJSON(version: 1, elapsed: 1200),
])
func unreadableStateIsNotOverwrittenOnQuit(json: String) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let invalid = Data(json.utf8)
    try invalid.write(to: url)
    let controller = PetController(pet: try PetSprite(), store: PetStore(url: url))
    controller.terminate()
    #expect(try Data(contentsOf: url) == invalid)
}
