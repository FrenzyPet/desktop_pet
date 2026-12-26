import AppKit
import Testing

@testable import DesktopPet

@MainActor
@Test func voiceRecordingsMatchScenesAndFitTheirClips() throws {
    let pet = try PetSprite()
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    func check(_ sound: any SoundPlaying, _ file: String, during clips: String...) throws {
        let recording = try #require(sound as? PetSound)
        let player = try recording.makePlayer()
        #expect(player.url?.lastPathComponent == file)
        for name in clips {
            let clip = try #require(pet.manifest.clips[name])
            let duration = Double(clip.frames.reduce(0) { $0 + $1.ms }) / 1000
            #expect(player.duration > 0 && player.duration < duration)
        }
    }
    try check(controller.greetingTrill, "trill1.wav", during: "stretch")
    try check(controller.foodTrill, "trill2.wav", during: "eat")
    try check(controller.chirp, "chirp.wav", during: "stalk", "stalkLoaf")
}

@MainActor
@Test func clockChangeBeforeWakeKeepsSoundsMuted() throws {
    _ = NSApplication.shared
    let controller = PetController(pet: try PetSprite(), now: PetController.EventTime.noon)
    let purr = TestSound()
    let trill = TestSound()
    controller.purr = purr
    controller.foodTrill = trill
    controller.saveNow(soundEnabled: true, trillsEnabled: true)
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    controller.systemWillSleep()
    controller.systemDidWake(clockChanged: true)
    controller.strokePet()
    #expect(controller.currentBehavior().animation == .idleClip("purr"))
    controller.feed()
    #expect(controller.currentBehavior().occupation == .meal)
    controller.systemDidWake()
    #expect(purr.starts == 0 && trill.starts == 0)
}

enum SoundInterruption: CaseIterable {
    case hide, sleep, wake, pickUp, mute, quiet, terminate
}

@MainActor
@Test(arguments: SoundInterruption.allCases, [false, true])
func interruptedSoundDoesNotRestart(interruption: SoundInterruption, feeding: Bool) throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    let sound = TestSound()
    if feeding { controller.foodTrill = sound } else { controller.purr = sound }
    controller.saveNow(soundEnabled: !feeding, trillsEnabled: feeding)
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    for _ in 0..<2 {
        if feeding { controller.feed() } else { controller.strokePet() }
    }
    #expect(sound.starts == 1 && sound.playing)
    switch interruption {
    case .hide:
        controller.suspend()
        #expect(!sound.playing)
        controller.resume()
    case .sleep: controller.systemWillSleep()
    case .wake: controller.systemDidWake()
    case .pickUp: controller.pickUp(at: pet.position)
    case .mute:
        controller.saveNow(soundEnabled: false, trillsEnabled: false)
        #expect(!sound.playing)
        controller.saveNow(soundEnabled: !feeding, trillsEnabled: feeding)
    case .quiet:
        controller.setQuiet(.hour)
        controller.setQuiet(nil)
    case .terminate: controller.terminate()
    }
    #expect(!sound.playing && sound.starts == 1)
}
