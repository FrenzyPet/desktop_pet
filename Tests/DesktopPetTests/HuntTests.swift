import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [false, true])
func turningAtTheEdgeKeepsTheDartUntilThereIsRoom(left: Bool) throws {
    _ = NSApplication.shared
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 400)
    func mirrored(_ x: CGFloat) -> CGFloat { left ? x : screen.width - x }
    for path in [[82, 202], [82, 162, 202]] {
        let pet = try PetSprite()
        if left { pet.xScale *= -1 }
        var time = 0.0
        let controller = PetController(
            pet: pet, schedule: { _, _ in },
            now: { .init(total: time, awake: time) })
        // Ставим кота носом к краю, затем возвращаем весь экран.
        controller.place(in: CGRect(x: mirrored(48) - 48, y: 0, width: 96, height: 400))
        controller.place(in: screen)
        controller.start(walkingTo: nil)
        try #require(pet.position.x == mirrored(48))
        for x in path {
            time = Double(x - 82) / 750
            controller.moveCursor(at: CGPoint(x: mirrored(CGFloat(x)), y: 64), in: screen)
            if x < 202 { #expect(controller.simulation.attentivePose == .sit) }
        }
        #expect(controller.simulation.behavior(localHour: 12).occupation == .hunt)
        #expect(pet.position.x == mirrored(80))
    }
}

@MainActor
@Test func huntTimerCannotStartChirpingWhileMacFallsAsleep() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let screen = CGRect(x: 0, y: 0, width: 800, height: 400)
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { _, _ in }, now: { .init(total: time, awake: time) })
    let chirp = TestSound()
    let trill = TestSound()
    controller.chirp = chirp
    controller.foodTrill = trill
    controller.saveNow(trillsEnabled: true)
    controller.place(in: screen)
    controller.start(walkingTo: nil)
    controller.moveCursor(at: CGPoint(x: 454, y: 64), in: screen)
    time = 0.14
    controller.moveCursor(at: CGPoint(x: 566, y: 64), in: screen)
    try #require(controller.currentBehavior().animation == .idleClip("listen"))
    pet.resumeTimedClip()
    let timer = try #require(pet.pendingFrame)
    controller.systemWillSleep()
    time += 0.82
    timer.perform()
    timer.cancel()
    #expect(controller.currentBehavior().animation == .idleClip("stalk"))
    #expect(chirp.starts == 0)
    controller.systemDidWake()
    #expect(chirp.starts == 0)
    controller.feed()
    #expect(trill.starts == 1)
}

@MainActor
@Test(arguments: [false, true], PetSize.allCases)
func cursorHuntRunsThroughTheRealClipsAndHitMask(left: Bool, size: PetSize) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite(coat: "silver", eyes: "green")
    pet.petSize = size
    let scale = pet.yScale
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 800, height: 400)
    renderer.scene = scene
    var ticks: [DispatchWorkItem] = []
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    scene.controller = controller
    let chirp = TestSound()
    controller.chirp = chirp
    controller.saveNow(trillsEnabled: true)
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let side: CGFloat = left ? -1.0 : 1.0
    let faceX = pet.position.x + 3 * scale
    controller.moveCursor(at: CGPoint(x: faceX + 24 * scale, y: 32 * scale), in: scene.frame)
    try #require(pet.look?.ear == 1)
    time = 0.14
    // Взмах заканчивается на высоте вытянутой лапы. Клик должен пройти сквозь сцену.
    let cursor = CGPoint(x: faceX + side * 80 * scale, y: 3 * scale)
    controller.moveCursor(at: cursor, in: scene.frame)
    #expect(pet.look == nil && ticks.allSatisfy(\.isCancelled))
    #expect((pet.xScale < 0) == left)
    var animation: PetCommand.Animation { controller.simulation.behavior(localHour: 12).animation }
    func playTimedClip(_ name: String) throws {
        try #require(animation == .idleClip(name))
        let clip = try #require(pet.manifest.clips[name])
        #expect(!controller.needsUpdate && !pet.hasActions())
        pet.resumeTimedClip()
        for frame in clip.frames {
            if name == "miss" { #expect(!scene.hitsPet(at: cursor)) }
            let item = try #require(pet.pendingFrame)
            time += Double(frame.ms) / 1000
            item.perform()
            item.cancel()
        }
    }
    let tip = CGPoint(x: left ? -14 : 19, y: 45)
    #expect(chirp.starts == 0)
    #expect(pet.hits(tip))
    try playTimedClip(left ? "listenBack" : "listen")
    #expect(pet.hits(tip))
    try #require(animation == .idleClip("stalk"))
    #expect(chirp.playing && chirp.starts == 1)
    for _ in 0..<180 {
        if animation == .idleClip("wiggle") { break }
        render()
    }
    try #require(animation == .idleClip("wiggle"))
    #expect(!chirp.playing)
    func render() {
        time += 1.0 / 60
        renderer.update(atTime: time)
    }
    var peak: CGFloat = 0
    for _ in 0..<180 {
        render()
        if animation == .pose(.pounce) {
            #expect(controller.needsUpdate)
            if pet.position.y > peak {
                peak = pet.position.y
                #expect(scene.hitsPet(at: CGPoint(x: pet.position.x, y: peak + 27 * scale)))
            }
        }
        if animation == .idleClip("miss") { break }
    }
    #expect(peak > 51 && pet.position.y == 0)
    let landingX = cursor.x - side * 28 * scale
    #expect(pet.position.x == landingX)
    try playTimedClip("miss")
    #expect(animation == .idleClip("wash"))
    for _ in 0..<360 { render() }
    #expect(animation == .pose(.sit) && !controller.needsUpdate)
    #expect(ticks.last?.isCancelled == false)
    #expect(chirp.starts == 1)
}
