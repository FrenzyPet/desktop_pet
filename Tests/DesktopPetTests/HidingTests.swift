import AppKit
import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test func behaviorPanelSeesTheTurnBackForSleepBeforeSenecaSitsDown() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 300)
    renderer.scene = scene
    var time = 2.25 * 3600  // 14:15, перед первой дремотой.
    let controller = PetController(
        pet: pet, schedule: { _, _ in }, now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    var updates: [BehaviorSnapshot] = []
    controller.onBehaviorChange = { updates.append($0) }
    controller.startWalk(.hide)
    for i in 0...420 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(pet.frame.maxX > scene.frame.maxX && pet.xScale > 0)
    try #require(updates.last?.occupation == .hiding)
    updates.removeAll()
    time += controller.simulation.timeUntilTransition
    for i in 421...430 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(pet.xScale < 0 && controller.needsUpdate)
    #expect(updates.map(\.occupation) == [.stroll])
    #expect(updates.last?.animation == .pose(.walk))
}

@MainActor
@Test(arguments: [false, true])
func hidingUsesTheEdgeOppositeTheDockAndKeepsTheTailClickable(left: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    if !left { pet.xScale *= -1 }
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 300)
    renderer.scene = scene
    var ticks: [(Double, DispatchWorkItem)] = []
    let controller = PetController(
        pet: pet, schedule: { ticks.append(($0, $1)) }, now: PetController.EventTime.noon)
    scene.controller = controller
    // Изначально Сенека смотрит на Dock.
    let area = CGRect(x: left ? 0 : 60, y: 0, width: 540, height: 300)
    controller.place(in: area, screenWidth: scene.size.width)
    controller.start(walkingTo: nil)
    try #require(controller.currentBehavior().canHide)
    controller.startWalk(.hide)
    #expect(controller.currentBehavior().occupation == .hiding)
    for i in 0...600 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .pose(.hide))
    #expect(!controller.needsUpdate && !pet.hasActions())
    #expect(pet.frame.intersection(scene.frame).width == 32)
    let (delay, timer) = try #require(ticks.last)
    #expect((120...240).contains(delay))
    let clip = try #require(pet.manifest.clips["hide"])
    #expect(clip.loop)
    var silhouettes = Set<[Bool]>()
    let edge = left ? 0 : 568
    for frame in clip.frames {
        pet.show(frame)
        let pixels = (edge..<(edge + 32)).flatMap { x in
            (0..<96).map { y in scene.hitsPet(at: CGPoint(x: x, y: y)) }
        }
        #expect(pixels.contains(true) && pixels.contains(false))
        silhouettes.insert(pixels)
        let head = pet.convert(CGPoint(x: 4, y: 29), to: scene)
        #expect(pet.hits(CGPoint(x: 4, y: 29)) && !scene.hitsPet(at: head))
    }
    #expect(silhouettes.count > 1)
    controller.place(in: area, screenWidth: scene.size.width)
    #expect(!timer.isCancelled)
    timer.perform()
    #expect(pet.frame.intersection(scene.frame).width == 32)
    for i in 601...960 { renderer.update(atTime: 1 + Double(i) / 60) }
    #expect(controller.currentBehavior().occupation == .idle)
    #expect(area.contains(pet.frame))
    #expect(ticks.filter { !$0.1.isCancelled && $0.1 !== timer }.count == 1)
}
