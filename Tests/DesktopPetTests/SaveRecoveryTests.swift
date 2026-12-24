import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [false, true])
func firstMeetingPreservesFileRestoredDuringPreview(damaged: Bool) throws {
    _ = NSApplication.shared
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    let overlay = try Overlay(store: store)
    let welcome = try openWelcome(overlay)
    welcome.preview.select(coat: "silver")
    try store.save(PetState(sleep: SleepCycle(needs: Needs(satiety: 0.3)), savedAt: Date()))
    if damaged { try Data("{".utf8).write(to: store.url) }
    let original = try Data(contentsOf: store.url)

    welcome.apply()
    #expect(welcome.preview.failure == .existingSave)
    #expect(overlay.settingsPanel?.isVisible == true)
    #expect(overlay.scene.controller == nil && overlay.scene.view == nil)
    #expect(try Data(contentsOf: store.url) == original)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(try Data(contentsOf: store.url) == original)
    #expect(try files.contentsOfDirectory(atPath: directory.path) == ["state.json"])
}

@MainActor
@Test func firstMeetingCanRetryAfterWriteFailure() throws {
    _ = NSApplication.shared
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    let item = TestLoginItem()
    let overlay = try Overlay(store: store, loginItem: item, now: PetController.EventTime.noon)
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        overlay.scene.view?.window?.orderOut(nil)
    }
    let welcome = try openWelcome(overlay)
    let menu = overlay.makeMenu()
    welcome.preview.select(coat: "silver", eyes: "green")
    welcome.preview.size = .large
    welcome.login?.enabled = true
    // Файл на месте каталога мешает записи даже при запуске теста с полными правами.
    try Data().write(to: directory)
    welcome.apply()
    #expect(welcome.preview.failure == .save)
    #expect(item.changes.isEmpty)
    #expect(overlay.scene.controller == nil && overlay.scene.view == nil)
    #expect(menu.item(withTitle: "Познакомиться с Сенекой") != nil)
    #expect(overlay.settingsPanel?.isVisible == true)

    try files.removeItem(at: directory)
    welcome.preview.failure = nil
    welcome.apply()
    #expect(item.changes == [true])
    let saved = try #require(try store.load())
    #expect(saved.coat == "silver" && saved.eyes == "green" && saved.petSize == .large)
    #expect(overlay.settingsPanel == nil && overlay.scene.view != nil)
    #expect(menu.item(withTitle: "Настройки") != nil)
    #expect(try files.contentsOfDirectory(atPath: directory.path) == ["state.json"])
    let controller = try #require(overlay.scene.controller)
    controller.resize(to: .small)
    controller.saveNow()
    #expect(try store.load()?.petSize == .small)
}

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
@Test func danglingSymlinkIsUnreadableInsteadOfFirstMeeting() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let url = directory.appending(path: "state.json")
    try FileManager.default.createSymbolicLink(
        at: url, withDestinationURL: directory.appending(path: "missing.json"))
    let overlay = try Overlay(store: PetStore(url: url))
    // Без знакомства кот выходит сразу, а сохранение отключено с понятной причиной.
    #expect(overlay.scene.controller != nil)
    #expect(overlay.makeMenu().item(withTitle: "Не удалось прочитать файл") != nil)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    let target = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
    #expect(target.hasSuffix("missing.json"))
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

@Test func onlyOneCopyOwnsTheSave() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    // До знакомства папки ещё нет.
    #expect(store.lock())
    #expect(!store.lock())
    // Запись подменяет файл сохранения, но блокировку не снимает.
    try store.save(PetState(sleep: SleepCycle(needs: Needs()), savedAt: .now))
    #expect(!store.lock())
    #expect(PetStore(url: directory.appending(path: "other/state.json")).lock())
}
