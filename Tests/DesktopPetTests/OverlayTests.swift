import AppKit
import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

final class TestPanel: NSPanel {
    var cursor = NSPoint(x: 50, y: 50)
    override var mouseLocationOutsideOfEventStream: NSPoint { cursor }
}

private final class FrameTestView: SKView {
    var pauses = 0
    override var isPaused: Bool {
        didSet { if isPaused { pauses += 1 } }
    }
}

@MainActor
@Test func missingFramesRestartRenderingWithoutSkippingTheFall() throws {
    _ = NSApplication.shared
    let view = FrameTestView(frame: CGRect(x: 0, y: 0, width: 480, height: 240))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    let controller = PetController(
        pet: pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    controller.place(in: view.bounds)
    controller.start(walkingTo: nil)
    scene.didFinishUpdate()
    scene.didFinishUpdate()
    #expect(view.isPaused && scene.frameCheck == nil)

    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 200, y: 20))
    controller.release()
    let pauses = view.pauses
    try #require(!view.isPaused && controller.needsUpdate)
    #expect(!controller.canPet && !controller.canFeed)

    // SKView считает себя активным, но после отпускания мыши не дал ни одного кадра.
    let stalled = try #require(scene.frameCheck)
    stalled.perform()
    stalled.cancel()
    #expect(view.pauses == pauses + 1 && !view.isPaused)
    #expect(pet.position.y == 20 && controller.needsUpdate)
    scene.update(1)
    scene.didFinishUpdate()
    let running = try #require(scene.frameCheck)
    running.perform()
    running.cancel()
    #expect(view.pauses == pauses + 1)

    scene.update(1.2)
    #expect(pet.position.y == 0 && pet.hasActions())
    let landing = try #require(scene.frameCheck)
    view.presentScene(nil)
    #expect(landing.isCancelled && scene.frameCheck == nil)

    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    renderer.scene = scene
    for frame in 0...60 { renderer.update(atTime: 2 + Double(frame) / 60) }
    #expect(controller.canPet && controller.canFeed)
}

@MainActor
@Test(arguments: [false, true])
func globalMouseMovesCanPetWithoutCapturingClicks(switchToLocal: Bool) throws {
    _ = NSApplication.shared
    let panel = TestPanel(
        contentRect: CGRect(x: 100, y: 100, width: 600, height: 400),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let view = SKView(frame: CGRect(origin: .zero, size: panel.frame.size))
    panel.contentView = view
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = view.bounds.size
    view.presentScene(scene)
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    view.isPaused = true

    func send(_ type: NSEvent.EventType, _ x: CGFloat, _ time: Double, local: Bool = false) throws {
        panel.cursor = CGPoint(x: x, y: 60)
        let event = try #require(
            NSEvent.mouseEvent(
                with: type,
                location: local ? panel.cursor : panel.convertPoint(toScreen: panel.cursor),
                modifierFlags: [], timestamp: time, windowNumber: local ? panel.windowNumber : 0,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 0))
        scene.handleMouseEvent(event)
    }

    try send(.leftMouseDown, 296, 0)
    #expect(controller.simulation.canPet)
    try send(.leftMouseUp, 296, 0.05)
    try send(.mouseMoved, 296, 0.1)
    try send(.mouseMoved, 316, 0.2, local: switchToLocal)
    try send(.mouseMoved, 296, 0.3, local: switchToLocal)
    #expect(!controller.simulation.canPet && scene.pet.hasActions() && !view.isPaused)
}

@MainActor
@Test func idleSceneWaitsForSecondUpdateAndWakesAfterEveryPresentation() throws {
    _ = NSApplication.shared
    let view = SKView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    for _ in 0..<3 {
        view.presentScene(scene)
        view.isPaused = false
        scene.didFinishUpdate()
        #expect(!view.isPaused)
        scene.didFinishUpdate()
        #expect(view.isPaused)
        try pet.play("blink")
        scene.didFinishUpdate()
        #expect(!view.isPaused)
        try pet.play("sit")
        scene.didFinishUpdate()
        #expect(view.isPaused)
        view.presentScene(nil)
    }
}

@MainActor
@Test(arguments: [true, false])
func mouseTargetStaysUntilRelease(startInside: Bool) throws {
    _ = NSApplication.shared
    let panel = TestPanel(
        contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
        styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: panel.frame)
    panel.contentView = view
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = view.bounds.size
    view.presentScene(scene)
    view.isPaused = true

    func send(_ type: NSEvent.EventType) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: panel.mouseLocationOutsideOfEventStream, modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
        scene.handleMouseEvent(event)
    }

    let cursor = panel.mouseLocationOutsideOfEventStream
    let inside = CGPoint(x: cursor.x, y: cursor.y - 32)
    scene.pet.position = startInside ? inside : .zero
    try send(.mouseMoved)
    #expect(panel.ignoresMouseEvents == !startInside)
    try send(.leftMouseDown)
    scene.pet.position = startInside ? .zero : inside
    scene.didFinishUpdate()
    #expect(panel.ignoresMouseEvents == !startInside)
    try send(.leftMouseUp)
    #expect(panel.ignoresMouseEvents == startInside)

    try send(.leftMouseDown)
    scene.pet.position = startInside ? inside : .zero
    try send(.mouseMoved)
    #expect(panel.ignoresMouseEvents == !startInside)
}

@MainActor
@Test(arguments: [0.0, 380.0, 1000.0], PetSize.allCases)
func walkFitsVisibleFrameAndReturnsToSit(target: Double, size: PetSize) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    pet.petSize = size
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 300)
    renderer.scene = scene
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    scene.controller = controller
    var floor = CGRect(x: 50, y: 30, width: 500, height: 240)
    controller.place(in: floor)
    let sitting = pet.texture
    controller.start(walkingTo: target)
    #expect((pet.xScale < 0) == (target < floor.midX))
    #expect(pet.hasActions())
    #expect(!controller.needsUpdate)

    var resized = false
    var frames = Set<ObjectIdentifier>()
    for tick in 0...600 {
        renderer.update(atTime: 1 + Double(tick) / 60)
        if controller.needsUpdate, let texture = pet.texture {
            frames.insert(ObjectIdentifier(texture))
        }
        if controller.needsUpdate && !resized && pet.position.x != floor.midX {
            floor = floor.insetBy(dx: 30, dy: 20)
            let x = pet.position.x
            controller.place(in: floor)
            #expect(pet.position.x == x)
            resized = true
        }
        #expect(pet.position.y == floor.minY)
        #expect(pet.frame.minX >= floor.minX && pet.frame.maxX <= floor.maxX)
        if !controller.needsUpdate && !pet.hasActions() { break }
    }
    #expect(resized)
    #expect(frames.count > 1)
    #expect(!controller.needsUpdate)
    #expect(!pet.hasActions())
    #expect(pet.texture === sitting)
    if target < floor.minX {
        #expect(pet.frame.minX == floor.minX)
    } else if target > floor.maxX {
        #expect(pet.frame.maxX == floor.maxX)
    } else {
        #expect(Double(pet.position.x) == target)
    }
}

@MainActor
@Test func noWalkWhenAlreadyAtTargetOrFloorTooNarrow() throws {
    let pet = try PetSprite()
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    controller.place(in: CGRect(x: 0, y: 0, width: 400, height: 100))
    controller.start(walkingTo: 200)
    #expect(!pet.hasActions())
    controller.place(in: CGRect(x: 0, y: 0, width: 80, height: 100))
    controller.start(walkingTo: 500)
    #expect(!pet.hasActions())
    #expect(pet.position.x == 40)
}

@MainActor
@Test func targetUnderPawsPreservesDirectionAndPosition() throws {
    let pet = try PetSprite()
    pet.xScale = -abs(pet.xScale)
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    // На полу шириной в кадр разворот вокруг смещённой точки опоры сдвинул бы кота.
    controller.place(in: CGRect(origin: .zero, size: pet.frame.size))
    let position = pet.position

    controller.start(walkingTo: Double(position.x))

    #expect(pet.xScale < 0)
    #expect(pet.position == position)
    #expect(!pet.hasActions())
}
