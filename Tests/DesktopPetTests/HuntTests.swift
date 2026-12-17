import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [false, true])
func cursorHuntRunsThroughTheRealClipsAndHitMask(left: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite(coat: "silver", eyes: "green")
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 800, height: 400)
    renderer.scene = scene
    var ticks: [DispatchWorkItem] = []
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let side: CGFloat = left ? -1.0 : 1.0
    controller.moveCursor(at: CGPoint(x: 454, y: 64), in: scene.frame)
    try #require(pet.look?.ear == 1)
    time = 0.14
    controller.moveCursor(at: CGPoint(x: 406 + side * 160, y: 64), in: scene.frame)
    #expect(pet.look == nil && ticks.allSatisfy(\.isCancelled))
    #expect((pet.xScale < 0) == left)
    var animation: PetCommand.Animation { controller.simulation.behavior(localHour: 12).animation }
    func playTimedClip(_ name: String) throws {
        try #require(animation == .idleClip(name))
        let clip = try #require(pet.manifest.clips[name])
        #expect(!controller.needsUpdate && !pet.hasActions())
        pet.resumeTimedClip()
        for frame in clip.frames {
            let item = try #require(pet.pendingFrame)
            time += Double(frame.ms) / 1000
            item.perform()
            item.cancel()
        }
    }
    let tip = CGPoint(x: left ? -14 : 19, y: 45)
    #expect(pet.hits(tip))
    try playTimedClip(left ? "listenBack" : "listen")
    #expect(pet.hits(tip))
    try #require(animation == .idleClip("stalk"))
    for _ in 0..<180 {
        if animation == .idleClip("wiggle") { break }
        render()
    }
    try #require(animation == .idleClip("wiggle"))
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
                #expect(scene.hitsPet(at: CGPoint(x: pet.position.x, y: peak + 54)))
            }
        }
        if animation == .idleClip("miss") { break }
    }
    #expect(peak > 51 && pet.position.y == 0)
    let landingX: CGFloat = 406 + side * (160 - 56)
    #expect(pet.position.x == landingX)
    try playTimedClip("miss")
    #expect(animation == .idleClip("wash"))
    for _ in 0..<360 { render() }
    #expect(animation == .pose(.sit) && !controller.needsUpdate)
    #expect(ticks.last?.isCancelled == false)
}
