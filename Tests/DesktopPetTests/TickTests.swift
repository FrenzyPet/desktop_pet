import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test func overnightGapAdvancesNeedsOnlyOnceAndKeepsFrameTimeSeparate() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    var time = 0.0
    let controller = PetController(pet: pet, now: { .init(total: time, awake: 0) })
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 600))
    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 300, y: 400))
    controller.release()
    controller.update(at: 10)

    // Mac спал 7,5 часа без перезапуска приложения и без скрытия панели.
    time += 7.5 * 3600
    controller.update(at: 10.1)
    let sleep = controller.simulation.sleep
    #expect(!sleep.isSleeping)
    #expect(abs(sleep.needs.satiety - 0.85) < 1e-12)
    #expect(abs(pet.position.y - 391) < 0.01)
    controller.update(at: 10.2)
    #expect(controller.simulation.sleep.needs == sleep.needs)
    #expect(abs(pet.position.y - 364) < 0.01)
}

@MainActor
@Test func needsUseElapsedTimeAcrossPausesWithoutAnotherTimer() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    var time = 100.0
    var pending: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet, schedule: { _, work in pending.append(work) },
        now: { .init(total: time, awake: time) })
    controller.start(walkingTo: nil)
    time += 600
    controller.suspend()
    try #require(pending.count == 1)
    #expect(pending[0].isCancelled)
    time += controller.simulation.timeUntilTransition
    controller.resume()
    #expect(controller.simulation.sleep.isSleeping)
    #expect(pending.count == 2)
    let wake = controller.simulation.timeUntilTransition
    time += wake
    controller.pickUp(at: pet.position)
    #expect(!controller.simulation.sleep.isSleeping)
    #expect(
        abs(controller.simulation.sleep.needs.satiety - (1 - 0.025 * (time - 100) / 3600)) < 1e-12)
    #expect(pending.count == 2)
}

@MainActor
@Test func idleTicksStopWhileHiddenAndResumeOnce() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    renderer.scene = scene
    var pending: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet,
        schedule: { delay, work in
            #expect((2...16).contains(delay))
            pending.append(work)
        }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.start(walkingTo: nil)
    #expect(!controller.needsUpdate)
    let first = try #require(pending.first)
    controller.suspend()
    #expect(first.isCancelled)
    controller.resume()
    controller.resume()
    try #require(pending.count == 2)
    first.perform()
    #expect(!pet.hasActions())

    pending[1].perform()
    #expect(pet.hasActions())
    controller.suspend()
    controller.resume()
    #expect(pending.count == 2)
    for frame in 0...60 { renderer.update(atTime: 1 + Double(frame) / 60) }
    #expect(!pet.hasActions())
    try #require(pending.count == 3)
    controller.pickUp(at: pet.position)
    #expect(pending[2].isCancelled)
}

@MainActor
@Test(arguments: [false, true])
func delayedTicksLeadToFrameTicksAndBackToRest(afterMeal: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 1000, height: 400)
    renderer.scene = scene
    try pet.play("loaf")
    let loaf = pet.texture
    try pet.play("sit")
    var pending: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet, schedule: { _, work in pending.append(work) }, now: PetController.EventTime.noon)
    scene.controller = controller
    // Оставляем место для прогулки, но исключаем случайный уход за край в прятки.
    controller.place(in: scene.frame.insetBy(dx: 1, dy: 0), screenWidth: scene.size.width)
    controller.start(walkingTo: nil)
    var frame = 0
    if afterMeal {
        controller.feed()
        try #require(pending.count == 1)
        let cancelled = pending.removeFirst()
        #expect(cancelled.isCancelled)
        for _ in 0..<480 {
            frame += 1
            renderer.update(atTime: Double(frame) / 60)
            if !pending.isEmpty { break }
        }
        try #require(controller.canFeed)
    }
    let sitting = pet.texture
    let start = pet.position
    var walked = false
    // Ускоряем только ожидание. Кадры и завершения клипов обрабатывает SpriteKit.
    for _ in 0...30 {
        try #require(pending.count == 1)
        let tick = pending.removeFirst()
        tick.perform()
        for _ in 0..<600 {
            frame += 1
            renderer.update(atTime: Double(frame) / 60)
            if controller.needsUpdate { walked = true }
            if !pending.isEmpty { break }
        }
        try #require(pending.count == 1)
        #expect(!controller.needsUpdate && !pet.hasActions())
        if walked { break }
    }
    #expect(walked)
    #expect(abs(pet.position.x - start.x) >= 96)
    #expect(pet.position.y == start.y)
    if afterMeal {
        try #require(pet.texture === loaf)
        #expect(pet.pendingFrame == nil && controller.canPet && controller.canFeed)
        pending.removeFirst().perform()
        for _ in 0..<90 {
            frame += 1
            renderer.update(atTime: Double(frame) / 60)
        }
        #expect(pet.texture === sitting)
        #expect(pending.count == 1 && !controller.needsUpdate && !pet.hasActions())
    }
}

@MainActor
@Test func frameTicksIgnoreInvalidTimesAndKeepFallSpeedAcrossPause() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    controller.place(in: CGRect(x: 0, y: 0, width: 600, height: 600))
    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 300, y: 400))
    controller.release()
    controller.update(at: 10)
    controller.update(at: 10.1)
    #expect(abs(pet.position.y - 391) < 0.01)
    for time in [10.1, 9, Double.nan, .infinity] { controller.update(at: time) }
    controller.update(at: 10.2)
    #expect(abs(pet.position.y - 364) < 0.01)

    controller.suspend()
    controller.update(at: 100)
    controller.resume()
    controller.update(at: 200)
    #expect(abs(pet.position.y - 364) < 0.01)
    controller.update(at: 200.1)
    #expect(abs(pet.position.y - 319) < 0.01)
}
