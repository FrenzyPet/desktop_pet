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
    controller.startActivity(.hide)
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
    var time = 0.0
    let controller = PetController(
        pet: pet, schedule: { ticks.append(($0, $1)) }, now: { .init(total: time, awake: time) })
    scene.controller = controller
    // Изначально Сенека смотрит на Dock.
    let area = CGRect(x: left ? 0 : 60, y: 0, width: 540, height: 300)
    controller.place(in: area, screenWidth: scene.size.width)
    controller.start(walkingTo: nil)
    try #require(controller.currentBehavior().canHide)
    controller.startActivity(.hide)
    #expect(controller.currentBehavior().occupation == .hiding)
    for i in 0...600 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .pose(.hide))
    #expect(!controller.needsUpdate && !pet.hasActions())
    #expect(pet.frame.intersection(scene.frame).width == 32)
    let (delay, timer) = try #require(ticks.last)
    #expect((4...7).contains(delay))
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
    time += delay
    timer.perform()
    try #require(controller.currentBehavior().animation == .idleClip("peekEars"))
    for i in 601...780 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .idleClip("peek"))
    let (remaining, returnTimer) = try #require(ticks.last)
    #expect((120...240).contains(delay + remaining))
    controller.place(in: area, screenWidth: scene.size.width)
    #expect(!returnTimer.isCancelled)
    #expect(pet.frame.intersection(scene.frame).width == 64)
    time += remaining
    returnTimer.perform()
    #expect(pet.frame.intersection(scene.frame).width == 32)
    for i in 781...1140 {
        renderer.update(atTime: 1 + Double(i) / 60)
        if controller.needsUpdate && !area.contains(pet.frame) {
            #expect(!controller.simulation.canSay)
        }
    }
    #expect(controller.currentBehavior().occupation == .idle)
    #expect(area.contains(pet.frame))
    #expect(ticks.filter { !$0.1.isCancelled && $0.1 !== timer && $0.1 !== returnTimer }.count == 1)
}

@MainActor
@Test(arguments: [(false, false), (true, false), (true, true)])
func approachingThroughEmptySpaceDoesNotCaptureClicksUntilThePawArrives(
    left: Bool, draggedAway: Bool
) throws {
    _ = NSApplication.shared
    let panel = TestPanel(
        contentRect: CGRect(x: 0, y: 0, width: 360, height: 200),
        styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: panel.frame)
    panel.contentView = view
    let pet = try PetSprite(coat: "silver", eyes: "green")
    if left { pet.xScale *= -1 }
    let scene = OverlayScene(pet: pet)
    scene.size = view.bounds.size
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    renderer.scene = scene
    var timer: DispatchWorkItem?
    let controller = PetController(
        pet: pet, schedule: { _, work in timer = work },
        now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    controller.startActivity(.hide)
    for i in 0...420 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .pose(.hide))
    try #require(timer).perform()
    for i in 421...600 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(controller.currentBehavior().animation == .idleClip("peek"))
    renderer.scene = nil
    view.presentScene(scene)
    defer { view.presentScene(nil) }

    func point(_ inset: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: left ? inset : scene.size.width - inset, y: y)
    }
    func move(_ location: CGPoint) throws {
        panel.cursor = location
        let event = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved, location: location,
                modifierFlags: [], timestamp: 1, windowNumber: 0, context: nil,
                eventNumber: 1, clickCount: 0, pressure: 0))
        scene.handleMouseEvent(event)
    }
    func advanceFrame() throws {
        let tick = try #require(pet.pendingFrame)
        tick.perform()
        tick.cancel()
        scene.didFinishUpdate()
    }
    let cheek = point(10, 50)
    #expect(scene.hitsPet(at: cheek))
    #expect(!scene.hitsPet(at: point(-2, 50)))
    let gaze = try #require(pet.pendingFrame)
    try move(point(150, 50))
    let paw = point(50, left ? 82 : 16)
    try move(paw)
    #expect(panel.ignoresMouseEvents && gaze.isCancelled)
    try #require(controller.currentBehavior().animation == .idleClip("duck"))
    for _ in 0..<4 { try advanceFrame() }
    #expect(!scene.hitsPet(at: cheek))
    #expect(scene.hitsPet(at: point(3, 24)))
    try move(point(500, 60))
    try move(paw)
    // При перетаскивании в другом окне положение меняется без mouseMoved.
    if draggedAway { panel.cursor = point(220, 100) }
    let duck = try #require(pet.manifest.clips["duck"])
    for _ in 4..<duck.frames.count { try advanceFrame() }
    if draggedAway {
        #expect(controller.currentBehavior().animation == .idleClip("peekAgain"))
        #expect(panel.ignoresMouseEvents)
        return
    }
    let reach = left ? "reachHigh" : "reachLow"
    try #require(controller.currentBehavior().animation == .idleClip(reach))
    #expect(panel.ignoresMouseEvents)
    for _ in 0..<4 { try advanceFrame() }
    #expect(!panel.ignoresMouseEvents && scene.hitsPet(at: paw))
    #expect(!scene.hitsPet(at: point(50, 50)))
    let pending = try #require(pet.pendingFrame)
    let click = try #require(
        NSEvent.mouseEvent(
            with: .leftMouseDown, location: paw,
            modifierFlags: [], timestamp: 2, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 2, clickCount: 1, pressure: 1))
    scene.handleMouseEvent(click)
    #expect(controller.currentBehavior().occupation == .pickup)
    #expect(pending.isCancelled && scene.frame.contains(pet.frame))
}
