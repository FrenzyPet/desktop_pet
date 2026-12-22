import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test func quietMenuSilencesSenecaUntilTurnedOffAndSurvivesRestart() throws {
    _ = NSApplication.shared
    let store = PetStore(
        url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.url) }
    var time = 0.0
    let now = { PetController.EventTime(total: time, awake: time) }
    try store.save(PetState(sleep: SleepCycle(), savedAt: now().local.date, soundEnabled: true))
    let overlay = try Overlay(store: store, now: now)
    let controller = try #require(overlay.scene.controller)
    let purr = TestSound()
    controller.purr = purr
    overlay.scene.size = CGSize(width: 600, height: 300)
    controller.place(in: overlay.scene.frame)
    controller.start(walkingTo: nil)

    func open(_ overlay: Overlay) throws -> (item: NSMenuItem, choices: NSMenu) {
        let menu = overlay.makeMenu()
        overlay.menuWillOpen(menu)
        menu.update()
        let item = try #require(menu.items.first { $0.title.hasPrefix("Не беспокоить") })
        let choices = try #require(item.submenu)
        choices.update()
        return (item, choices)
    }
    func choose(_ title: String) throws {
        let choices = try open(overlay).choices
        let index = choices.indexOfItem(withTitle: title)
        try #require(index >= 0 && choices.items[index].isEnabled)
        choices.performActionForItem(at: index)
    }

    var quiet = try open(overlay)
    #expect(quiet.item.isEnabled && quiet.item.state == .off)
    #expect(quiet.choices.item(withTitle: "Выключить")?.isEnabled == false)
    controller.showSaying()
    try #require(controller.bubble != nil)
    controller.strokePet()
    try #require(purr.playing)
    try choose("На час")
    #expect(controller.bubble == nil && !purr.playing)
    controller.showSaying()
    #expect(controller.bubble == nil)

    let restored = try Overlay(store: store, now: now)
    quiet = try open(restored)
    let end = now().local.date.addingTimeInterval(3600)
    let title = "Не беспокоить до " + end.formatted(date: .omitted, time: .shortened)
    #expect(quiet.item.state == .on && quiet.item.title == title)
    #expect(quiet.choices.item(withTitle: "Выключить")?.isEnabled == true)
    let next = try #require(restored.scene.controller)
    let nextPurr = TestSound()
    next.purr = nextPurr
    restored.scene.size = overlay.scene.size
    next.place(in: restored.scene.frame)
    next.start(walkingTo: nil)
    next.strokePet()
    #expect(next.currentBehavior().animation == .idleClip("purr") && nextPurr.starts == 0)
    #expect(next.soundEnabled)

    time = 3600
    #expect(try open(restored).item.state == .off)
    next.setQuiet(.indefinite)
    quiet = try open(restored)
    #expect(quiet.item.state == .on && quiet.item.title == "Не беспокоить")
    #expect(try store.load()?.quietUntil == .distantFuture)
    let off = quiet.choices.indexOfItem(withTitle: "Выключить")
    quiet.choices.performActionForItem(at: off)
    #expect(try store.load()?.quietUntil == nil)
    #expect(try open(restored).item.state == .off && next.soundEnabled)
    next.showSaying()
    #expect(next.bubble != nil)
}
