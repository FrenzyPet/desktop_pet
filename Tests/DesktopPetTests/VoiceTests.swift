import AppKit
import SpriteKit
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

enum InterruptedSound: CaseIterable {
    case purr, food, greeting, chirp
}

@MainActor
@Test(arguments: SoundInterruption.allCases, InterruptedSound.allCases)
func interruptedSoundDoesNotRestart(interruption: SoundInterruption, kind: InterruptedSound) throws
{
    _ = NSApplication.shared
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 800, height: 400)
    let view = SKView(frame: scene.frame)
    defer { view.presentScene(nil) }
    var time = 0.0
    var tick: DispatchWorkItem?
    let controller = PetController(
        pet: pet, schedule: { _, work in tick = work }, now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.keyDownCount = { 0 }
    let sound = TestSound()
    let isTrill = kind != .purr
    switch kind {
    case .purr: controller.purr = sound
    case .food: controller.foodTrill = sound
    case .greeting: controller.greetingTrill = sound
    case .chirp: controller.chirp = sound
    }
    controller.saveNow(soundEnabled: !isTrill, trillsEnabled: isTrill)
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    switch kind {
    case .purr:
        for _ in 0..<2 { controller.strokePet() }
    case .food:
        for _ in 0..<2 { controller.feed() }
    case .greeting:
        controller.userIdle = { 600 }
        try #require(tick).perform()
        let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
        renderer.scene = scene
        for i in 0...120 { renderer.update(atTime: 1 + Double(i) / 60) }
        renderer.scene = nil
        try #require(controller.currentBehavior().animation == .pose(.sit))
        // Хозяин вернулся, курсор уже рядом: Сенека здоровается, не сходя с места.
        let panel = TestPanel(
            contentRect: scene.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.cursor = CGPoint(x: pet.position.x + 100, y: 64)
        panel.contentView = view
        view.presentScene(scene)
        controller.userIdle = { 0 }
        try #require(tick).perform()
        try #require(controller.currentBehavior().animation == .idleClip("stretch"))
    case .chirp:
        controller.moveCursor(at: CGPoint(x: 454, y: 64), in: scene.frame)
        time = 0.14
        controller.moveCursor(at: CGPoint(x: 566, y: 64), in: scene.frame)
        pet.resumeTimedClip()
        let frame = try #require(pet.pendingFrame)
        frame.perform()
        frame.cancel()
        try #require(controller.currentBehavior().animation == .idleClip("stalk"))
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
        controller.saveNow(soundEnabled: !isTrill, trillsEnabled: isTrill)
    case .quiet:
        controller.setQuiet(.hour)
        controller.setQuiet(nil)
    case .terminate: controller.terminate()
    }
    #expect(!sound.playing && sound.starts == 1)
}
