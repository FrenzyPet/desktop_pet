import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test func napTracksSpriteStatusAndMacSleepWithoutFrameTicks() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite(coat: "silver")
    let scene = OverlayScene(pet: pet)
    renderer.scene = scene
    var ticks: [(Double, DispatchWorkItem)] = []
    var time = PetController.EventTime(total: 0, awake: 0)
    let controller = PetController(
        pet: pet, schedule: { ticks.append(($0, $1)) }, now: { time })
    scene.controller = controller
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    let sitting = pet.texture
    let nap = controller.simulation.timeUntilTransition
    time = .init(total: nap, awake: nap)
    try #require(ticks.last).1.perform()
    #expect(pet.hasActions())
    for i in 0...120 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(controller.currentStatus().description == "Спит")
    #expect(!pet.hasActions() && !controller.needsUpdate)
    #expect(controller.canPet && !controller.canFeed)
    let curled = pet.texture
    #expect(curled !== sitting)
    #expect(!pet.hits(CGPoint(x: 0, y: 37)))
    #expect(pet.hits(CGPoint(x: 0, y: 10)))
    let initial = try #require(ticks.last)
    #expect(initial.0 == 1800)

    time = .init(total: nap + 600, awake: nap)
    controller.systemDidWake()
    #expect(initial.1.isCancelled && pet.texture === curled)
    let remaining = try #require(ticks.last)
    #expect(remaining.0 == 1200)
    time = .init(total: nap + 1800, awake: nap + 1200)
    remaining.1.perform()
    var clips: [String] = []
    controller.onBehaviorChange = { snapshot in
        if case .idleClip(let name) = snapshot.animation { clips.append(name) }
    }
    for i in 121...960 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(clips == ["yawn", "stretch", "wash"])
    // К этому времени хвост мог опуститься вместе с настроением.
    #expect(!pet.hasActions())
    let awake = pet.texture
    try pet.play("sit")
    #expect(pet.texture === awake)
    #expect(controller.currentStatus().description != "Спит")
    #expect(controller.canFeed)
    #expect(try #require(ticks.last).0 <= 4.5)
}

@MainActor
@Test func roughWakeChangesStatusAndAcceptsFoodDuringTheGlare() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    renderer.scene = scene
    var time = 14.0 * 3600
    let controller = PetController(pet: pet, now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    controller.pickUp(at: pet.position)
    controller.release()
    for i in 0...90 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(controller.currentBehavior().animation == .idleClip("sulk"))
    #expect(controller.currentStatus().mood == 90)
    #expect(!controller.needsUpdate && !pet.hasActions())
    controller.feed()
    #expect(scene.children.count == 2)
    time += 30
    #expect(controller.currentStatus().mood == 95)
    time += 30
    #expect(controller.currentStatus().mood == 100)
}

@MainActor
@Test func sleepingDisablesFeedingInMenuAndStatusUntilPurring() throws {
    _ = NSApplication.shared
    let overlay = try Overlay(now: { .init(total: 14 * 3600, awake: 14 * 3600) })
    let scene = overlay.scene
    let controller = try #require(scene.controller)
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    renderer.scene = scene
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    let menu = overlay.makeMenu()
    let item = try #require(menu.item(withTitle: "Покормить Сенеку"))
    menu.update()
    #expect(!item.isEnabled && !controller.currentStatus().canFeed)
    controller.feed()
    #expect(scene.children.count == 1 && controller.simulation.isNapping)
    let purr = TestSound()
    controller.purr = purr
    controller.saveNow(soundEnabled: true)
    controller.strokePet()
    #expect(purr.starts == 0)
    #expect(!controller.currentStatus().canFeed)
    for i in 0...180 {
        renderer.update(atTime: 1 + Double(i) / 60)
        if controller.canFeed { break }
    }
    menu.update()
    #expect(item.isEnabled && controller.currentStatus().canFeed)
    #expect(controller.currentBehavior().animation == .idleClip("purr"))
    #expect(purr.starts == 1 && purr.playing)
    menu.performActionForItem(at: menu.index(of: item))
    #expect(scene.children.count == 2)
}

@MainActor
@Test(arguments: [SoundInterruption.hide, .sleep, .wake, .mute])
func interruptedWakeUpKeepsPurrSilentUntilNextStroke(interruption: SoundInterruption) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    renderer.scene = scene
    let controller = PetController(pet: pet, now: { .init(total: 14 * 3600, awake: 14 * 3600) })
    scene.controller = controller
    let purr = TestSound()
    controller.purr = purr
    controller.saveNow(soundEnabled: true)
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 300))
    controller.start(walkingTo: nil)
    controller.strokePet()
    for i in 0...30 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .transition(from: .sleep, to: .sit))
    switch interruption {
    case .hide:
        controller.suspend()
        controller.resume()
    case .sleep: controller.systemWillSleep()
    case .wake: controller.systemDidWake()
    case .mute:
        controller.saveNow(soundEnabled: false)
        controller.saveNow(soundEnabled: true)
    default: Issue.record("Неожиданное прерывание")
    }
    for i in 31...120 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(controller.currentBehavior().animation == .idleClip("purr"))
    #expect(purr.starts == 0)
    if interruption == .sleep { controller.systemDidWake() }
    for i in 121...360 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.canPet)
    controller.strokePet()
    for i in 361...480 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(purr.starts == 1 && purr.playing)
}

@MainActor
@Test func breathingRefreshesAPausedViewAndStopsWhenDetached() throws {
    _ = NSApplication.shared
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    try pet.play("sleep")
    let first = pet.texture
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    scene.didFinishUpdate()
    scene.didFinishUpdate()
    #expect(view.isPaused && !pet.hasActions())
    // Дыхание меняет текстуру даже при остановленной сцене.
    let inhale = try #require(pet.pendingFrame)
    inhale.perform()
    inhale.cancel()
    #expect(pet.texture !== first && !view.isPaused)
    let exhale = try #require(pet.pendingFrame)
    view.presentScene(nil)
    #expect(exhale.isCancelled && pet.pendingFrame == nil)
    view.presentScene(scene)
    #expect(pet.texture === first)
    let resumed = try #require(pet.pendingFrame)
    try pet.play("wakeUp")
    #expect(resumed.isCancelled && pet.pendingFrame == nil)
}
