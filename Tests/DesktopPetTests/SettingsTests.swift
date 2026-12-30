import AppKit
import PetCore
import ServiceManagement
import SpriteKit
import SwiftUI
import Testing

@testable import DesktopPet

final class TestLoginItem: LoginItem {
    var status = SMAppService.Status.notRegistered
    var changes: [Bool] = []
    var deny = false
    var statusOnUnregisterFailure = SMAppService.Status.enabled

    func register() throws {
        changes.append(true)
        status = deny ? .requiresApproval : .enabled
    }

    func unregister() throws {
        changes.append(false)
        if deny {
            status = statusOnUnregisterFailure
            throw POSIXError(.EPERM)
        }
        status = .notRegistered
    }
}

@MainActor
func openWelcome(_ overlay: Overlay) throws -> SettingsView {
    let menu = overlay.makeMenu()
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    let panel = try #require(overlay.settingsPanel)
    #expect(panel.isVisible)
    let index = menu.indexOfItem(withTitle: "Познакомиться с Сенекой")
    try #require(index >= 0)
    menu.performActionForItem(at: index)
    #expect(overlay.settingsPanel === panel)
    let host = try #require(panel.contentViewController as? NSHostingController<SettingsView>)
    #expect(host.rootView.welcome)
    return host.rootView
}

@MainActor
@Test(arguments: [0.0, 14 * 3600.0])
func firstMeetingStartsAtConfirmationAndSavesImmediately(time: Double) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    var clock = PetController.EventTime.noon()
    let item = TestLoginItem()
    let overlay = try Overlay(store: store, loginItem: item, now: { clock })
    let menu = overlay.makeMenu()
    let scene = overlay.scene
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        scene.view?.window?.orderOut(nil)
    }
    let welcome = try openWelcome(overlay)
    #expect(welcome.login?.enabled == false)
    #expect(
        menu.items.compactMap { $0.isSeparatorItem ? nil : $0.title } == [
            "Познакомиться с Сенекой", "Выйти",
        ])
    welcome.preview.select(coat: "blackSmoke", eyes: "blue")
    welcome.preview.size = .large
    clock = .init(total: time, awake: time)
    #expect(scene.controller == nil && scene.view == nil)
    #expect(try store.load() == nil)
    welcome.apply()
    #expect(item.changes.isEmpty)
    #expect(overlay.settingsPanel == nil && scene.view?.window?.isVisible == true)
    #expect(menu.item(withTitle: "Настройки") != nil)
    #expect(menu.item(withTitle: "Познакомиться с Сенекой") == nil)
    #expect(scene.pet.coat == "blackSmoke" && scene.pet.eyes == "blue")
    #expect(scene.pet.petSize == .large && scene.pet.frame.minY == scene.playArea.minY)
    #expect(scene.controller?.currentBehavior().animation == .pose(.walk))
    #expect(!scene.playArea.contains(scene.pet.frame))
    let saved = try #require(try store.load())
    #expect(saved.coat == "blackSmoke" && saved.eyes == "blue" && saved.petSize == .large)
    #expect(saved.savedAt == clock.local.date && saved.sleep.needs == Needs())
    #expect(saved.sleep.isSleeping == (time > 0))
    let restored = try Overlay(store: store, now: { clock })
    #expect(restored.scene.controller != nil)
    #expect(restored.scene.pet.petSize == .large && restored.scene.pet.eyes == "blue")
    #expect(restored.makeMenu().item(withTitle: "Познакомиться с Сенекой") == nil)
    restored.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        restored.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        restored.scene.view?.window?.orderOut(nil)
    }
    #expect(restored.scene.playArea.contains(restored.scene.pet.frame))
    #expect(
        restored.scene.controller?.currentBehavior().animation == .pose(time > 0 ? .sleep : .sit))
}

@MainActor
@Test(arguments: PetSize.allCases, [false, true])
func firstEntranceWalksInOppositeTheDockAndLooksAroundBeforeSleep(
    size: PetSize, dockOnLeft: Bool
) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    pet.petSize = size
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 300)
    renderer.scene = scene
    let night = PetController.EventTime(total: 14 * 3600, awake: 14 * 3600)
    let controller = PetController(pet: pet, schedule: { _, _ in }, now: { night })
    scene.controller = controller
    let area = CGRect(x: dockOnLeft ? 60 : 0, y: 20, width: 540, height: 280)
    controller.place(in: area, screenWidth: scene.size.width)
    controller.start(walkingTo: nil, firstMeeting: true)
    #expect((pet.xScale < 0) == dockOnLeft)
    #expect(pet.frame.intersection(area).width == CGFloat(16 * size.scale))
    #expect(pet.frame.minY == area.minY)
    for i in 0...420 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(area.contains(pet.frame) && pet.frame.minY == area.minY)
    try #require(controller.currentBehavior().animation == .idleClip("glance"))
    pet.resumeTimedClip()
    for _ in try #require(pet.manifest.clips["glance"]?.frames) {
        let frame = try #require(pet.pendingFrame)
        frame.perform()
        frame.cancel()
    }
    #expect(controller.currentBehavior().animation == .transition(from: .sit, to: .sleep))
    for i in 421...540 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(controller.currentStatus().isNapping && !controller.needsUpdate)
}

@MainActor
@Test(arguments: ["button", "close", "quit"])
func leavingBeforeMeetingDoesNotCreateSave(action: String) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let item = TestLoginItem()
    let overlay = try Overlay(store: store, loginItem: item)
    var quits = 0
    overlay.quit = { quits += 1 }
    let welcome = try openWelcome(overlay)
    welcome.login?.enabled = true
    welcome.preview.select(eyes: "gold")
    if action == "button" { welcome.cancel() }
    if action == "close" { overlay.settingsPanel?.close() }
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(quits == (action == "quit" ? 0 : 1))
    #expect(item.changes.isEmpty)
    #expect(overlay.settingsPanel == nil && overlay.scene.controller == nil)
    #expect(try store.load() == nil)
    #expect(try Overlay(store: store).makeMenu().item(withTitle: "Познакомиться с Сенекой") != nil)
}

@MainActor
private func openSettings(_ overlay: Overlay) throws -> NSHostingController<SettingsView> {
    let menu = overlay.makeMenu()
    let index = menu.indexOfItem(withTitle: "Настройки")
    try #require(index >= 0)
    menu.performActionForItem(at: index)
    let panel = try #require(overlay.settingsPanel)
    #expect(panel.isVisible)
    return try #require(panel.contentViewController as? NSHostingController<SettingsView>)
}

@MainActor
@Test(arguments: [SMAppService.Status.notRegistered, .notFound])
func loginAtMeetingAndInSettingsChangesOnlyOnConfirmation(initial: SMAppService.Status) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let item = TestLoginItem()
    item.status = initial
    let overlay = try Overlay(store: PetStore(url: url), loginItem: item)
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        overlay.scene.view?.window?.orderOut(nil)
    }
    let welcome = try openWelcome(overlay)
    welcome.login?.enabled = true
    #expect(item.changes.isEmpty)
    welcome.apply()
    #expect(item.changes == [true])
    let settings = try openSettings(overlay).rootView
    #expect(settings.login?.enabled == true)
    settings.login?.enabled = false
    settings.cancel()
    #expect(item.changes == [true])
    let reopened = try openSettings(overlay).rootView
    #expect(reopened.login?.enabled == true)
    reopened.login?.enabled = false
    reopened.apply()
    #expect(item.changes == [true, false])
    #expect(try openSettings(overlay).rootView.login?.enabled == false)
}

@MainActor
@Test func loginFollowsSystemChangesAndKeepsUnconfirmedChoiceWhileAway() throws {
    _ = NSApplication.shared
    let item = TestLoginItem()
    let overlay = try Overlay(loginItem: item)
    defer { overlay.settingsPanel?.close() }
    let settings = try openSettings(overlay).rootView
    let login = try #require(settings.login)
    let notification = Notification(
        name: NSWindow.didBecomeKeyNotification, object: overlay.settingsPanel)
    login.enabled = true
    overlay.windowDidBecomeKey(notification)
    #expect(login.enabled)
    item.status = .requiresApproval
    overlay.windowDidBecomeKey(notification)
    #expect(!login.enabled && login.status == .requiresApproval)
    item.status = .enabled
    overlay.windowDidBecomeKey(notification)
    #expect(login.enabled)
    item.status = .notRegistered
    settings.preview.size = .small
    settings.apply()
    #expect(item.changes.isEmpty)
}

@MainActor
@Test(arguments: ["beforeApply", "onReturn", "afterFailure"])
func loginCannotConfirmDisablingWhenServiceIsMissing(when: String) throws {
    _ = NSApplication.shared
    let item = TestLoginItem()
    item.status = .enabled
    let overlay = try Overlay(loginItem: item)
    defer { overlay.settingsPanel?.close() }
    let settings = try openSettings(overlay).rootView
    let login = try #require(settings.login)
    login.enabled = false
    if when == "afterFailure" {
        item.deny = true
        item.statusOnUnregisterFailure = .notFound
    } else {
        item.status = .notFound
        if when == "onReturn" { login.refresh() }
    }
    settings.apply()
    #expect(item.changes == (when == "afterFailure" ? [false] : []))
    #expect(login.status == .notFound)
    #expect(settings.preview.failure == .disableLogin)
    #expect(overlay.settingsPanel?.isVisible == true)
}

@MainActor
@Test(arguments: [false, true])
func loginFailureShowsActualStateAndDoesNotUndoMeeting(wasEnabled: Bool) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let item = TestLoginItem()
    item.status = wasEnabled ? .enabled : .notRegistered
    item.deny = true
    let overlay = try Overlay(store: PetStore(url: url), loginItem: item)
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        overlay.scene.view?.window?.orderOut(nil)
    }
    let welcome = try openWelcome(overlay)
    welcome.login?.enabled = !wasEnabled
    welcome.apply()
    #expect(item.changes == [!wasEnabled])
    #expect(welcome.preview.failure == (wasEnabled ? .disableLogin : .enableLogin))
    #expect(welcome.login?.enabled == wasEnabled)
    #expect(overlay.scene.controller != nil && overlay.scene.view != nil)
    #expect(try PetStore(url: url).load() != nil)
    welcome.cancel()
    let settings = try openSettings(overlay).rootView
    #expect(settings.login?.status == (wasEnabled ? .enabled : .requiresApproval))
    settings.apply()
    #expect(item.changes == [!wasEnabled])
}

private func pixels(_ image: CGImage?) throws -> Data {
    let bitmap = NSBitmapImageRep(cgImage: try #require(image))
    return try #require(bitmap.representation(using: .png, properties: [:]))
}

@MainActor
@Test func settingsOfferEveryCoatAndEyeColorInPalette() throws {
    let palette = try #require(PetSprite().palette)
    #expect(Set(SettingsView.coats.map(\.key)) == Set(palette.coats.keys))
    #expect(Set(SettingsView.eyes.map(\.key)) == Set(palette.eyes.keys))
    #expect(palette.coats.values.allSatisfy { $0["fur"] != nil })
}

@MainActor
@Test func tryingAppearanceIsLocalToOnePanelUntilApplied() throws {
    _ = NSApplication.shared
    #expect(try Overlay(previewClip: "sit").makeMenu().item(withTitle: "Настройки") == nil)
    #expect(try Overlay(fps: 60).makeMenu().item(withTitle: "Настройки") == nil)
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    try store.save(PetState(sleep: SleepCycle(), savedAt: Date(), coat: "silver", eyes: "green"))
    let before = try Data(contentsOf: url)
    let overlay = try Overlay(store: store)
    defer { overlay.settingsPanel?.close() }
    let host = try openSettings(overlay)
    let preview = host.rootView.preview
    let pet = overlay.scene.pet
    let original = pet.texture
    overlay.settingsPanel?.layoutIfNeeded()
    #expect(host.view.bounds.width >= host.view.fittingSize.width)
    #expect(host.view.bounds.height >= host.view.fittingSize.height)
    #expect(try pixels(preview.image) == pixels(pet.portrait))
    preview.size = .small
    let palette = try #require(pet.palette)
    var images = Set<Data>()
    for coat in SettingsView.coats.map(\.key) {
        preview.select(coat: coat)
        for eyes in SettingsView.eyes.map(\.key) {
            preview.select(eyes: eyes)
            #expect(preview.pet.coat == coat && preview.pet.eyes == eyes)
            images.insert(try pixels(preview.image))
        }
    }
    #expect(images.count == palette.coats.count * palette.eyes.count)
    preview.select(coat: "ginger", eyes: "amber")
    #expect(try openSettings(overlay) === host)
    #expect(pet.coat == "silver" && pet.eyes == "green")
    #expect(preview.size == .small && pet.petSize == .regular)
    #expect(pet.texture === original)
    host.rootView.cancel()
    #expect(overlay.settingsPanel == nil)
    #expect(try Data(contentsOf: url) == before)
    let reopened = try openSettings(overlay).rootView.preview
    #expect(reopened.pet.coat == "silver" && reopened.pet.eyes == "green")
    #expect(reopened.size == .regular)
    reopened.select(coat: "ginger")
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(overlay.settingsPanel == nil)
    let saved = try #require(try store.load())
    #expect(saved.coat == "silver" && saved.eyes == "green")
}

@MainActor
@Test func applyingAppearancePreservesSleepAndUpdatesStatusAndSave() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let night = PetController.EventTime(total: 14 * 3600, awake: 14 * 3600)
    try store.save(PetState(sleep: SleepCycle(), savedAt: night.local.date))
    let overlay = try Overlay(store: store, now: { night })
    let scene = overlay.scene
    let controller = try #require(scene.controller)
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 600, height: 300))
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    controller.place(in: view.bounds)
    controller.start(walkingTo: nil)
    try #require(controller.simulation.isNapping)
    let wake = controller.simulation.timeUntilTransition
    let pet = scene.pet
    let breath = try #require(pet.pendingFrame)
    let position = pet.position
    let settings = try openSettings(overlay).rootView
    defer { overlay.settingsPanel?.close() }
    settings.preview.size = .large
    settings.preview.select(coat: "silver", eyes: "blue")
    let preview = settings.preview.pet
    let panel = NSPanel(
        contentRect: CGRect(x: 300, y: 400, width: 30, height: 24),
        styleMask: .borderless, backing: .buffered, defer: false)
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    let menu = overlay.makeMenu(relativeTo: panel.contentView)
    menu.performActionForItem(at: menu.indexOfItem(withTitle: "Статус Сенеки"))
    let status = try #require(
        overlay.statusPopover.contentViewController as? NSHostingController<StatusView>)
    let before = try pixels(status.rootView.portrait)
    view.isPaused = true
    settings.apply()
    let applied = try #require(try store.load())
    #expect(applied.coat == "silver" && applied.eyes == "blue")
    #expect(applied.petSize == .large && pet.yScale == 3)
    #expect(applied.sleep.isSleeping)
    #expect(overlay.settingsPanel == nil && !view.isPaused)
    #expect(controller.simulation.isNapping && controller.simulation.timeUntilTransition == wake)
    #expect(pet.position == position && pet.pendingFrame === breath)
    try preview.play("sleep")
    #expect(pet.texture === preview.texture)
    #expect(try pixels(status.rootView.portrait) != before)
    #expect(try pixels(status.rootView.portrait) == pixels(preview.portrait))
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    let restored = try Overlay(store: store)
    #expect(restored.scene.pet.yScale == 3)
    #expect(restored.scene.pet.coat == "silver" && restored.scene.pet.eyes == "blue")
}

@MainActor
@Test func appliedSheetKeepsCurrentTailAndLook() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let preview = try PetSprite(coat: "silver", eyes: "green")
    for sprite in [pet, preview] {
        try sprite.play("sit")
        sprite.tail = .raised
        sprite.look = .init(x: 1, y: -1, ear: -1)
    }
    pet.applyAppearance(of: preview)
    #expect(pet.texture === preview.texture)
    pet.look = nil
    preview.look = nil
    #expect(pet.texture === preview.texture)
    let tail = pet.texture
    pet.tail = nil
    preview.tail = nil
    #expect(pet.texture === preview.texture && pet.texture !== tail)
}

@MainActor
@Test func applyingWhileHiddenSavesCurrentTimeAndShowsNewColorsOnResume() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    var time = 0.0
    try store.save(
        PetState(sleep: SleepCycle(), savedAt: PetController.EventTime.noon().local.date))
    let overlay = try Overlay(store: store, now: { .init(total: time, awake: time) })
    let scene = overlay.scene
    let controller = try #require(scene.controller)
    let menu = overlay.makeMenu()
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        scene.view?.window?.orderOut(nil)
    }
    let toggle = menu.indexOfItem(withTitle: "Спрятать Сенеку")
    try #require(toggle >= 0)
    menu.performActionForItem(at: toggle)
    time = 25
    let settings = try openSettings(overlay).rootView
    settings.preview.size = .small
    settings.preview.select(eyes: "gold")
    settings.apply()
    let saved = try #require(try store.load())
    #expect(saved.savedAt == PetController.EventTime.noon().local.date.addingTimeInterval(time))
    #expect(saved.coat == "ginger" && saved.eyes == "gold")
    #expect(saved.petSize == .small)
    #expect(controller.simulation.isSuspended && scene.view == nil)
    menu.performActionForItem(at: toggle)
    #expect(!controller.simulation.isSuspended && scene.view != nil)
    #expect(scene.pet.yScale == 1 && scene.pet.frame.minY == scene.playArea.minY)
    #expect(try pixels(scene.pet.portrait) == pixels(settings.preview.image))
}

@MainActor
@Test func applyingColorsLeavesUnreadableSaveAlone() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let original = Data("{".utf8)
    try original.write(to: url)
    let overlay = try Overlay(store: PetStore(url: url))
    defer { overlay.settingsPanel?.close() }
    let settings = try openSettings(overlay).rootView
    settings.preview.select(coat: "silver")
    settings.apply()
    #expect(overlay.scene.pet.coat == "silver")
    #expect(try Data(contentsOf: url) == original)
}

@MainActor
@Test(arguments: [false, true])
func resizingAtTheEdgeKeepsPawsClicksAndSpeechOnScreen(left: Bool) throws {
    _ = NSApplication.shared
    let overlay = try Overlay(flip: left, now: PetController.EventTime.noon)
    let scene = overlay.scene
    let pet = scene.pet
    let controller = try #require(scene.controller)
    scene.size = CGSize(width: 720, height: 360)
    let area = scene.frame.insetBy(dx: 30, dy: 35)
    // Ставим маленького кота носом к краю, затем увеличиваем на месте.
    controller.resize(to: .small)
    controller.place(in: CGRect(x: left ? 0 : 660, y: 35, width: 60, height: 290))
    controller.place(in: area, screenWidth: scene.size.width)
    controller.start(walkingTo: nil)
    controller.showSaying()
    let bubble = try #require(controller.bubble)
    for size in PetSize.allCases {
        let settings = try openSettings(overlay).rootView
        settings.preview.size = size
        settings.apply()
        let scale = CGFloat(size.scale)
        let signed = left ? -scale : scale
        #expect(pet.frame.width == CGFloat(pet.manifest.width) * scale)
        #expect(pet.frame.minY == area.minY)
        #expect(left ? pet.frame.minX == area.minX : pet.frame.maxX == area.maxX)
        #expect(pet.texture?.filteringMode == .nearest)
        let face = CGPoint(x: pet.position.x + 3 * signed, y: area.minY + 30 * scale)
        let corner = CGPoint(x: pet.position.x - 35 * signed, y: area.minY + 40 * scale)
        #expect(scene.hitsPet(at: face) && !scene.hitsPet(at: corner))
        let bounds = bubble.node.calculateAccumulatedFrame()
        #expect(!bubble.node.isHidden && area.contains(bounds) && bounds.minY > pet.frame.maxY)
    }
}

@MainActor
@Test func soundChangesOnlyOnApplyAndSurvivesRestart() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let noon = PetController.EventTime.noon()
    try store.save(PetState(sleep: SleepCycle(), savedAt: noon.local.date))
    let overlay = try Overlay(store: store, now: { noon })
    let controller = try #require(overlay.scene.controller)
    let settings = try openSettings(overlay).rootView
    #expect(!settings.preview.soundEnabled)
    #expect(!settings.preview.bowlSoundEnabled)
    #expect(!settings.preview.meowEnabled)
    #expect(!settings.preview.trillsEnabled)
    settings.preview.soundEnabled = true
    settings.preview.bowlSoundEnabled = true
    settings.preview.meowEnabled = true
    settings.preview.trillsEnabled = true
    controller.saveNow()
    settings.cancel()
    #expect(!controller.soundEnabled)
    #expect(!controller.bowlSoundEnabled)
    #expect(!controller.simulation.meowEnabled)
    #expect(!controller.simulation.trillsEnabled)
    #expect(try store.load()?.trillsEnabled == false)
    #expect(try store.load()?.meowEnabled == false)
    #expect(try store.load()?.bowlSoundEnabled == false)
    #expect(try store.load()?.soundEnabled == false)

    let reopened = try openSettings(overlay).rootView
    reopened.preview.soundEnabled = true
    reopened.preview.trillsEnabled = true
    reopened.apply()
    #expect(controller.soundEnabled)
    #expect(controller.simulation.trillsEnabled)
    let restored = try Overlay(store: store, now: { noon })
    let afterRestart = try openSettings(restored).rootView
    #expect(afterRestart.preview.soundEnabled)
    #expect(afterRestart.preview.trillsEnabled)
    #expect(!afterRestart.preview.bowlSoundEnabled)
    afterRestart.preview.soundEnabled = false
    afterRestart.preview.trillsEnabled = false
    afterRestart.preview.bowlSoundEnabled = true
    afterRestart.apply()
    #expect(try store.load()?.soundEnabled == false)
    let bowlOnly = try Overlay(store: store, now: { noon })
    #expect(bowlOnly.scene.controller?.bowlSoundEnabled == true)
    #expect(bowlOnly.scene.controller?.soundEnabled == false)
    let sounds = try openSettings(bowlOnly).rootView
    #expect(!sounds.preview.meowEnabled)
    #expect(!sounds.preview.trillsEnabled)
    sounds.preview.bowlSoundEnabled = false
    sounds.preview.meowEnabled = true
    sounds.apply()
    #expect(bowlOnly.scene.controller?.simulation.meowEnabled == true)
    let meowOnly = try Overlay(store: store, now: { noon })
    let preview = try openSettings(meowOnly).rootView.preview
    #expect(preview.meowEnabled && !preview.soundEnabled && !preview.bowlSoundEnabled)
}

@MainActor
@Test func sayingFrequencyWaitsForApplySilencesAtOnceAndSurvivesRestart() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let noon = PetController.EventTime.noon()
    try store.save(PetState(sleep: SleepCycle(), savedAt: noon.local.date))
    let overlay = try Overlay(store: store, now: { noon })
    let controller = try #require(overlay.scene.controller)
    overlay.scene.size = CGSize(width: 600, height: 300)
    controller.place(in: overlay.scene.frame)
    controller.start(walkingTo: nil)
    controller.showSaying()
    try #require(controller.bubble != nil)
    let settings = try openSettings(overlay).rootView
    #expect(settings.preview.sayingFrequency == .regular)
    settings.preview.sayingFrequency = .off
    settings.cancel()
    #expect(controller.bubble != nil && controller.simulation.canSay)

    let reopened = try openSettings(overlay).rootView
    #expect(reopened.preview.sayingFrequency == .regular)
    reopened.preview.sayingFrequency = .off
    reopened.apply()
    #expect(controller.bubble == nil && !controller.simulation.canSay)
    controller.showSaying()
    #expect(controller.bubble == nil)

    let restored = try Overlay(store: store, now: { noon })
    let next = try #require(restored.scene.controller)
    let afterRestart = try openSettings(restored).rootView
    #expect(afterRestart.preview.sayingFrequency == .off)
    // Тихий режим не трогает выбранную частоту.
    next.setQuiet(.hour)
    next.setQuiet(nil)
    #expect(next.simulation.sayingFrequency == .off)
    afterRestart.preview.sayingFrequency = .rare
    afterRestart.apply()
    #expect(try store.load()?.sayingFrequency == .rare)
}

@MainActor
@Test func dayShiftWaitsForApplyAndSurvivesRestart() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let noon = PetController.EventTime.noon()
    try store.save(PetState(sleep: SleepCycle(), savedAt: noon.local.date))
    let overlay = try Overlay(store: store, now: { noon })
    let controller = try #require(overlay.scene.controller)
    let original = controller.simulation.timeUntilTransition
    let settings = try openSettings(overlay).rootView
    #expect(settings.preview.dayShift == .regular)
    settings.preview.dayShift = .early
    controller.saveNow()
    #expect(try store.load()?.sleep.dayShift == .regular)
    settings.cancel()
    let reopened = try openSettings(overlay).rootView
    #expect(reopened.preview.dayShift == .regular)
    reopened.preview.dayShift = .late
    reopened.apply()
    #expect(try store.load()?.sleep.dayShift == .late)
    #expect(controller.simulation.timeUntilTransition == original)
    let restored = try Overlay(store: store, now: { noon })
    defer { restored.settingsPanel?.close() }
    #expect(try openSettings(restored).rootView.preview.dayShift == .late)
    #expect(restored.scene.controller?.simulation.timeUntilTransition == original)
}
