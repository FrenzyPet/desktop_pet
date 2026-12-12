import AppKit
import PetCore
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: ["ginger", nil] as [String?])
func appearanceSurvivesRestartAndFlagsOverrideOneColorAtATime(coat: String?) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let quit = Notification(name: NSApplication.willTerminateNotification)

    let first = try Overlay(store: store, coat: "silver", eyes: "green")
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
