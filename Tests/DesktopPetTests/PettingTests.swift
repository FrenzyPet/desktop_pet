import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
final class TestSound: SoundPlaying {
    private(set) var starts = 0
    private(set) var playing = false

    func prepare() {}

    func play() {
        starts += 1
        playing = true
    }

    func stop() { playing = false }
}

@MainActor
@Test func bundledPurrMatchesAnimation() throws {
    let player = try PetSound("purr").makePlayer()
    let clip = try #require(PetSprite().manifest.clips["purr"])
    let duration = Double(clip.frames.reduce(0) { $0 + $1.ms }) / 1000
    #expect(abs(player.duration - duration) < 0.01)
}

enum PurrInterruption: CaseIterable {
    case hide, sleep, wake, pickUp, mute, terminate
}

@MainActor
@Test(arguments: PurrInterruption.allCases)
func interruptedPurrDoesNotRestart(interruption: PurrInterruption) throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    let purr = TestSound()
    controller.purr = purr
    controller.saveNow(soundEnabled: true)
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    controller.strokePet()
    controller.strokePet()
    #expect(purr.starts == 1 && purr.playing)
    switch interruption {
    case .hide:
        controller.suspend()
        #expect(!purr.playing)
        controller.resume()
    case .sleep: controller.systemWillSleep()
    case .wake: controller.systemDidWake()
    case .pickUp: controller.pickUp(at: pet.position)
    case .mute:
        controller.saveNow(soundEnabled: false)
        #expect(!purr.playing)
        controller.saveNow(soundEnabled: true)
    case .terminate: controller.terminate()
    }
    #expect(!purr.playing && purr.starts == 1)
}

@MainActor
@Test(arguments: [false, true])
func fifthStrokeMakesSenecaLeaveAndSitAgain(mixWithButton: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 400)
    renderer.scene = scene
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { _, _ in }, now: { .init(total: time, awake: time) })
    let purr = TestSound()
    controller.purr = purr
    controller.saveNow(soundEnabled: true)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let sitting = pet.texture
    for pass in 1...5 {
        if mixWithButton && pass % 2 == 1 {
            controller.strokePet()
        } else {
            for x in [296, 310, 296] {
                time += 0.1
                controller.movePointer(over: CGPoint(x: x, y: 60), at: time)
            }
        }
        #expect(!controller.simulation.canPet)
        #expect(purr.playing == (pass < 5))
        #expect(purr.starts == min(pass, 4))
        for _ in 0..<(pass == 5 ? 300 : 150) {
            time += 1.0 / 60
            renderer.update(atTime: time)
        }
        #expect(controller.simulation.canPet && !controller.needsUpdate)
        #expect(!purr.playing)
        #expect(pet.texture === sitting && pet.children.isEmpty)
        #expect(pet.position.x == (pass == 5 ? 444 : 300))
    }
    #expect(controller.simulation.sleep.needs.mood < 0.95)
}

@MainActor
@Test(arguments: [false, true])
func strokingTheSilhouetteWakesPausedSceneWithoutStealingDrag(left: Bool) throws {
    _ = NSApplication.shared
    let area = CGRect(x: 0, y: 0, width: 600, height: 400)
    let panel = NSPanel(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: area)
    panel.contentView = view
    let pet = try PetSprite()
    if left { pet.xScale *= -1 }
    let scene = OverlayScene(pet: pet)
    scene.size = area.size
    view.presentScene(scene)
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet, schedule: { _, work in ticks.append(work) }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: area)
    controller.start(walkingTo: nil)
    view.isPaused = true
    let first = try #require(ticks.first)

    func send(_ x: CGFloat, _ time: Double, _ type: NSEvent.EventType = .mouseMoved) throws {
        let point = CGPoint(x: 300 + (left ? -x : x), y: 60)
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: time,
                windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
        scene.handleMouseEvent(event)
    }
    // Прозрачная часть кадра над хвостом разрывает жест.
    try send(-4, 0)
    try send(16, 0.1)
    try send(-50, 0.15)
    try send(-4, 0.2)
    try send(16, 0.3)
    try send(16, 0.31, .rightMouseDown)
    try send(16, 0.32, .rightMouseUp)
    try send(-4, 0.4)
    try send(16, 0.5)
    // Взгляд уже сменил кадр, но поглаживание ещё не началось.
    #expect(pet.look != nil && !pet.hasActions() && !first.isCancelled)
    let attention = try #require(ticks.last)
    #expect(attention !== first && !attention.isCancelled)
    view.isPaused = true
    try send(-4, 0.6)
    #expect(!view.isPaused && first.isCancelled)
    #expect(pet.look == nil && attention.isCancelled)
    #expect(pet.hasActions() && !controller.simulation.canPet)
    #expect(pet.position == CGPoint(x: 300, y: 0))
    try send(-4, 0.7, .leftMouseDown)
    try send(36, 0.8, .leftMouseDragged)
    #expect(pet.position.x == (left ? 260 : 340))
    try send(36, 0.9, .leftMouseUp)
    #expect(ticks.last === attention)
}

@MainActor
@Test func purrUsesClosedEyesAndClickThroughRipplesThenReturnsToRest() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite(coat: "silver", eyes: "green")
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 400)
    renderer.scene = scene
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet, schedule: { _, work in ticks.append(work) }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let sitting = pet.texture
    let purr = TestSound()
    controller.purr = purr
    func stroke() {
        for step in 0...2 {
            controller.movePointer(
                over: CGPoint(x: step == 1 ? 316 : 296, y: 60), at: Double(step) / 10)
        }
    }
    stroke()
    #expect(purr.starts == 0)
    var poses = Set<ObjectIdentifier>()
    for i in 0...28 {
        renderer.update(atTime: 1 + Double(i) / 60)
        if !pet.children.isEmpty, let texture = pet.texture {
            poses.insert(ObjectIdentifier(texture))
        }
    }
    // Вместе со штрихами мурчания движется и сам кот.
    #expect(poses.count > 1)
    #expect(pet.texture !== sitting)
    #expect(pet.children.count == 1)
    #expect(!pet.hits(CGPoint(x: 19, y: 28)))
    stroke()
    for i in 29...180 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(pet.children.isEmpty && pet.texture === sitting)
    #expect(!pet.hasActions() && controller.simulation.canPet)
    #expect(ticks.count == 2)

    controller.saveNow(soundEnabled: true)
    stroke()
    for i in 181...209 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(pet.children.count == 1)
    #expect(purr.playing)
    controller.feed()
    #expect(!purr.playing)
    #expect(pet.children.isEmpty)
    #expect(!controller.canFeed && !controller.canPet)
    try #require(scene.children.count == 2)
    let start = pet.position
    controller.pickUp(at: start)
    #expect(scene.children.count == 1)
    controller.release()
    // Успели бы закончиться и подъём к миске, и прерванное мурчание.
    for i in 210...360 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(pet.position == start && pet.texture === sitting)
    #expect(pet.children.isEmpty && !pet.hasActions() && !controller.needsUpdate)
    #expect(controller.canFeed && controller.canPet)
    #expect(ticks.filter { !$0.isCancelled }.count == 1)
}
