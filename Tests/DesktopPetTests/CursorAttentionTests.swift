import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [false, true])
func aPassingCursorLeavesTheIdleTimerAndTheFloorAlone(left: Bool) throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    if left { pet.xScale *= -1 }
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 800, height: 400)
    let view = SKView(frame: scene.frame)
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    var ticks: [DispatchWorkItem] = []
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let idle = try #require(ticks.first)
    let rest = pet.texture
    view.isPaused = true
    controller.moveCursor(at: CGPoint(x: 0, y: 350), in: scene.frame)
    #expect(view.isPaused && ticks.count == 1)
    controller.moveCursor(at: CGPoint(x: 500, y: 120), in: scene.frame)
    #expect(!view.isPaused && !controller.needsUpdate && !pet.hasActions())
    #expect(pet.look == .init(x: left ? -1 : 1, y: 1, ear: left ? -1 : 1))
    #expect(pet.texture !== rest)
    let listening = try #require(ticks.last)
    let first = pet.texture
    view.isPaused = true
    time = 0.4
    controller.moveCursor(at: CGPoint(x: 502, y: 120), in: scene.frame)
    #expect(view.isPaused && ticks.count == 2 && pet.texture === first)
    time = 0.8
    listening.perform()
    #expect(pet.look?.ear == 0 && pet.texture !== first && pet.texture !== rest)
    time = 1.81
    ticks.last?.perform()
    #expect(pet.texture === rest && pet.look == nil && !idle.isCancelled)
    #expect(pet.position == CGPoint(x: 400, y: 0))
    controller.moveCursor(at: CGPoint(x: 300, y: 60), in: scene.frame)
    let gaze = try #require(ticks.last)
    controller.suspend()
    #expect(gaze.isCancelled && pet.look == nil)
    controller.resume()
    #expect(pet.texture === rest)
}

@MainActor
@Test(arguments: ["sit", "loaf"])
func listeningMovesOnlyOneEarAndItsHitMask(pose: String) throws {
    let pet = try PetSprite(coat: "silver", eyes: "green")
    try pet.play(pose)
    let face = try #require(pet.manifest.faces?[pose])
    func hits(_ x: Int, _ y: Int) -> Bool {
        pet.hits(CGPoint(x: x + face.x - pet.manifest.pivot.x, y: y + face.y))
    }
    for side in [-1, 1] {
        let tip = side < 0 ? -17 : 16
        let other = side < 0 ? 11 : -12
        #expect(!hits(tip, 13) && hits(other, 15))
        pet.look = .init(x: side, y: 1, ear: side)
        #expect(hits(tip, 13) && hits(other, 15))
        let upright = pet.texture
        pet.tail = .raised
        #expect(hits(tip, 13) && hits(other, 15))
        if pose == "sit" { #expect(pet.texture !== upright) }
        pet.look = nil
        pet.tail = nil
        #expect(!hits(tip, 13))
    }
}

@MainActor
@Test(arguments: [false, true])
func idleClipsRememberWhetherTheCursorLeftDuringTheGesture(leftDuringClip: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 800, height: 400)
    renderer.scene = scene
    var ticks: [(Double, DispatchWorkItem)] = []
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { ticks.append(($0, $1)) },
        now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    var idle = try #require(ticks.last)
    let near = CGPoint(x: 486, y: 64)
    controller.moveCursor(at: near, in: scene.frame)
    try #require(pet.look?.ear == 1)
    // Обычное моргание и движение хвоста занимают вместе с паузами больше восьми секунд.
    for clip in ["blink", "tailTwitch"] {
        time += idle.0
        idle.1.perform()
        try #require(controller.simulation.behavior(localHour: 12).animation == .idleClip(clip))
        let point = leftDuringClip && clip == "tailTwitch" ? CGPoint(x: 700, y: 64) : near
        controller.moveCursor(at: point, in: scene.frame)
        #expect(pet.look == nil)
        for _ in 0..<60 {
            time += 1.0 / 60
            renderer.update(atTime: time)
        }
        try #require(controller.simulation.attentivePose == .sit)
        idle = try #require(ticks.last)
    }
    try #require(time > 8)
    controller.moveCursor(at: near, in: scene.frame)
    #expect(pet.look?.ear == (leftDuringClip ? 1 : 0))
    controller.moveCursor(at: CGPoint(x: 700, y: 64), in: scene.frame)
    controller.moveCursor(at: near, in: scene.frame)
    #expect(pet.look?.ear == 1 && !idle.1.isCancelled)
}

@MainActor
@Test(arguments: [false, true])
func crossingHungerBetweenTicksStopsAttentionWithoutOpeningStatus(alreadyWatching: Bool) throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let screen = CGRect(x: 0, y: 0, width: 800, height: 400)
    var time = 0.0
    var ticks: [DispatchWorkItem] = []
    let saved = PetState(
        sleep: SleepCycle(needs: Needs(satiety: 0.30001)),
        savedAt: PetController.EventTime.noon().local.date)
    let controller = PetController(
        pet: pet,
        session: .init(
            store: PetStore(url: URL.temporaryDirectory.appending(path: UUID().uuidString)),
            saved: saved),
        schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    controller.place(in: screen)
    controller.start(walkingTo: nil)
    let idle = try #require(ticks.last)
    if alreadyWatching {
        time = 1
        controller.moveCursor(at: CGPoint(x: 486, y: 64), in: screen)
        try #require(pet.look?.ear == 1)
    }
    let previous = try #require(ticks.last)
    time = 2
    controller.moveCursor(at: CGPoint(x: 488, y: 64), in: screen)
    #expect(controller.simulation.sleep.mood == .hungry)
    #expect(pet.look == nil && pet.tail == .hooked)
    #expect(!idle.isCancelled && ticks.last === previous)
    if alreadyWatching { #expect(previous.isCancelled) }
}

@MainActor
@Test func cursorIsNoticedAsSoonAsTheQuietPeriodEndsBetweenTicks() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let screen = CGRect(x: 0, y: 0, width: 800, height: 400)
    var time = 0.0
    var ticks: [DispatchWorkItem] = []
    let noon = PetController.EventTime.noon().local.date
    let saved = PetState(
        sleep: SleepCycle(), savedAt: noon, quietUntil: noon.addingTimeInterval(2))
    let controller = PetController(
        pet: pet,
        session: .init(
            store: PetStore(url: URL.temporaryDirectory.appending(path: UUID().uuidString)),
            saved: saved),
        schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    controller.place(in: screen)
    controller.start(walkingTo: nil)
    let idle = try #require(ticks.last)
    time = 1
    controller.moveCursor(at: CGPoint(x: 486, y: 64), in: screen)
    #expect(controller.simulation.isQuiet && pet.look == nil)
    time = 2
    controller.moveCursor(at: CGPoint(x: 488, y: 64), in: screen)
    #expect(!controller.simulation.isQuiet && pet.look?.ear == 1)
    #expect(!idle.isCancelled)
}
