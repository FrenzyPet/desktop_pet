import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [
    ("{", "Файл сохранения повреждён"),
    (#"{"version":1}"#, "Файл сохранения повреждён"),
    (#"{"version":0}"#, "Устаревший формат сохранения (v0)"),
    (#"{"version":2,"sleep":"new format"}"#, "Сохранение из более новой версии (v2)"),
])
func invalidSaveExplainsTheProblemAndSurvivesQuit(json: String, message: String) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let original = Data(json.utf8)
    try original.write(to: url)
    let overlay = try Overlay(store: PetStore(url: url), coat: "silver")
    let controller = try #require(overlay.scene.controller)
    #expect(controller.simulation.sleep.needs == Needs())
    #expect(overlay.scene.pet.coat == "silver")
    let menu = overlay.makeMenu()
    menu.update()
    #expect(menu.item(withTitle: "Сохранение отключено") != nil)
    let reason = try #require(menu.item(withTitle: message))
    #expect(!reason.isEnabled)
    let reveal = try #require(menu.item(withTitle: "Показать сохранение в Finder"))
    #expect(reveal.isEnabled && reveal.target === overlay)
    #expect(menu.items.last?.title == "Выйти")
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(try Data(contentsOf: url) == original)
}

@MainActor
@Test func unreadablePathIsNotTreatedAsCorruptJSON() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    let overlay = try Overlay(store: PetStore(url: url))
    #expect(overlay.makeMenu().item(withTitle: "Не удалось прочитать файл") != nil)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(try FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty)
}

@MainActor
@Test func movingDamagedFileAsideRestoresSavingOnNextLaunch() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let store = PetStore(url: directory.appending(path: "state.json"))
    let backup = directory.appending(path: "state-old.json")
    let original = Data("invalid".utf8)
    try original.write(to: store.url)
    let quit = Notification(name: NSApplication.willTerminateNotification)
    let preview = try Overlay(store: store, previewClip: "sit")
    #expect(preview.makeMenu().item(withTitle: "Сохранение отключено") == nil)
    preview.applicationWillTerminate(quit)
    let first = try Overlay(store: store)
    try FileManager.default.moveItem(at: store.url, to: backup)
    first.applicationWillTerminate(quit)
    #expect(try store.load() == nil)

    let second = try Overlay(store: store, eyes: "green")
    #expect(second.makeMenu().item(withTitle: "Сохранение отключено") == nil)
    try openWelcome(second).apply()
    defer { second.scene.view?.window?.orderOut(nil) }
    second.applicationWillTerminate(quit)
    #expect(try store.load()?.eyes == "green")
    let restored = try Overlay(store: store)
    #expect(restored.makeMenu().item(withTitle: "Сохранение отключено") == nil)
    #expect(restored.scene.pet.eyes == "green")
    restored.applicationWillTerminate(quit)
    #expect(try Data(contentsOf: backup) == original)
}
