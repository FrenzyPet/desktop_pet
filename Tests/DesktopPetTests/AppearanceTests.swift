import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test func m3SaveSkipsFirstMeetingAndKeepsNeedsAndColors() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let needs = Needs(satiety: 0.3, energy: 0.8, mood: 0.5)
    let state = PetState(
        sleep: SleepCycle(needs: needs), savedAt: PetController.EventTime.noon().local.date,
        coat: "silver", eyes: "green")
    let data = try JSONEncoder().encode(state)
    var m3 = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    m3.removeValue(forKey: "size")
    try JSONSerialization.data(withJSONObject: m3).write(to: url)

    let overlay = try Overlay(store: store, now: PetController.EventTime.noon)
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer { overlay.scene.view?.window?.orderOut(nil) }
    #expect(overlay.settingsPanel == nil && overlay.scene.view != nil)
    let pet = overlay.scene.pet
    #expect(pet.coat == "silver" && pet.eyes == "green" && pet.petSize == .regular)
    #expect(overlay.scene.controller?.simulation.sleep.needs == needs)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(try store.load()?.sleep.needs == needs)
}

@MainActor
@Test(arguments: ["ginger", nil] as [String?])
func appearanceSurvivesRestartAndFlagsOverrideOneColorAtATime(coat: String?) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let quit = Notification(name: NSApplication.willTerminateNotification)

    let first = try Overlay(store: store, coat: "silver", eyes: "green")
    try openWelcome(first).apply()
    defer { first.scene.view?.window?.orderOut(nil) }
    first.applicationWillTerminate(quit)
    let saved = try #require(try store.load())
    #expect(saved.coat == "silver" && saved.eyes == "green")

    let restored = try Overlay(store: store)
    #expect(restored.scene.pet.coat == "silver" && restored.scene.pet.eyes == "green")
    restored.applicationWillTerminate(quit)

    let eyes = coat == nil ? "amber" : nil
    let changed = try Overlay(store: store, coat: coat, eyes: eyes)
    changed.applicationWillTerminate(quit)
    let final = try #require(try store.load())
    #expect(final.coat == (coat ?? "silver"))
    #expect(final.eyes == (eyes ?? "green"))
}

@MainActor
@Test func previewAndMeasurementsIgnoreSavedColorsAndLeaveFileAlone() throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    try store.save(PetState(sleep: SleepCycle(), savedAt: Date(), coat: "silver", eyes: "green"))
    let before = try Data(contentsOf: url)

    let preview = try Overlay(store: store, previewClip: "sit", eyes: "green")
    #expect(preview.scene.pet.coat == "ginger" && preview.scene.pet.eyes == "green")
    let measurement = try Overlay(store: store, fps: 60, coat: "silver")
    #expect(measurement.scene.pet.coat == "silver" && measurement.scene.pet.eyes == "amber")
    for overlay in [preview, measurement] {
        #expect(overlay.scene.controller == nil)
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        #expect(try Data(contentsOf: url) == before)
    }
}

@MainActor
@Test func missingPaletteKeysFallBackIndependentlyOnlyForSavedColors() throws {
    _ = NSApplication.shared
    let coat = try PetSprite(savedCoat: "missing", savedEyes: "green")
    #expect(coat.coat == "ginger" && coat.eyes == "green")
    let eyes = try PetSprite(savedCoat: "silver", savedEyes: "missing")
    #expect(eyes.coat == "silver" && eyes.eyes == "amber")
    #expect(throws: SpriteError.unknownCoat("missing")) {
        _ = try PetSprite(coat: "missing", savedCoat: "silver")
    }
}
