import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [false, true])
func dragFromSilhouetteKeepsOffsetAndReleases(missedUp: Bool) throws {
    _ = NSApplication.shared
    let area = CGRect(x: 0, y: 0, width: 600, height: 400)
    let panel = NSPanel(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: area)
    panel.contentView = view
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = area.size
    view.presentScene(scene)
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: area)
    let sitting = pet.texture

    func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
        scene.handleMouseEvent(event)
    }

    // Прозрачный угол над хвостом.
    try send(.leftMouseDown, 230, 80)
    try send(.leftMouseDragged, 350, 200)
    try send(.leftMouseUp, 350, 200)
    #expect(pet.position == CGPoint(x: 300, y: 0))
    #expect(pet.texture === sitting)

    view.isPaused = true
    try send(.leftMouseDown, 306, 60)
    #expect(!view.isPaused)
    #expect(pet.texture !== sitting)
    view.isPaused = true
    try send(.leftMouseDragged, 406, 260)
    #expect(!view.isPaused)
    #expect(abs(pet.position.x - 400) < 0.01 && abs(pet.position.y - 200) < 0.01)
    if !missedUp { try send(.rightMouseUp, 406, 260) }
    #expect(!controller.needsUpdate)
    try send(missedUp ? .mouseMoved : .leftMouseUp, 426, 270)
    #expect(abs(pet.position.x - (missedUp ? 400 : 420)) < 0.01)
    #expect(abs(pet.position.y - (missedUp ? 200 : 210)) < 0.01)
    #expect(controller.needsUpdate)
    scene.didFinishUpdate()
    scene.didFinishUpdate()
    #expect(!view.isPaused)
    scene.update(10)
    scene.update(11)
    #expect(pet.position.y == 0)
    #expect(!controller.needsUpdate)
    #expect(pet.hasActions())
}

@MainActor
@Test func pickupInterruptsWalkAndFallThenLandsOnNewFloor() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    let area = CGRect(x: 20, y: 40, width: 600, height: 400)
    scene.size = area.size
    renderer.scene = scene
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: area)
    let sitting = pet.texture
    controller.start(walkingTo: 0)
    for tick in 0...60 { renderer.update(atTime: 1 + Double(tick) / 60) }
    #expect(pet.position.x < area.midX)
    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 1000, y: 1000))
    for tick in 1...30 { renderer.update(atTime: 2 + Double(tick) / 60) }
    #expect(!pet.hasActions())
    #expect(pet.frame.maxX == area.maxX)
    #expect(pet.frame.maxY == area.maxY)
    let top = pet.position.y
    controller.release()
    renderer.update(atTime: 2.6)
    renderer.update(atTime: 2.8)
    #expect(pet.position.y < top && pet.position.y > area.minY)

    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 200, y: 250))
    controller.place(in: area.insetBy(dx: 20, dy: 20))
    renderer.update(atTime: 3)
    #expect(pet.position == CGPoint(x: 200, y: 250))
    controller.release()
    renderer.update(atTime: 3.1)
    renderer.update(atTime: 3.2)
    #expect(abs(pet.position.y - 241) < 0.01)
    let newFloor = area.insetBy(dx: 40, dy: 40)
    controller.place(in: newFloor)
    for tick in 1...120 {
        renderer.update(atTime: 3.2 + Double(tick) / 60)
        #expect(pet.position.y >= newFloor.minY)
    }
    #expect(pet.position == CGPoint(x: 200, y: newFloor.minY))
    #expect(pet.texture === sitting)
    #expect(!pet.hasActions() && !controller.needsUpdate)
}

@MainActor
@Test func pickupCancelsTransitionsAndReleaseAtFloorSkipsFall() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 400)
    renderer.scene = scene
    let controller = PetController(pet: pet, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    let sitting = pet.texture
    controller.start(walkingTo: 500)
    renderer.update(atTime: 1)
    controller.pickUp(at: pet.position)
    controller.drag(to: CGPoint(x: 200, y: -50))
    controller.release()
    #expect(pet.position == CGPoint(x: 200, y: 0))
    #expect(!controller.needsUpdate && pet.hasActions())
    renderer.update(atTime: 1.1)
    controller.pickUp(at: pet.position)
    for tick in 1...60 { renderer.update(atTime: 1.1 + Double(tick) / 60) }
    #expect(pet.position == CGPoint(x: 200, y: 0))
    #expect(pet.texture !== sitting)
    #expect(!pet.hasActions() && !controller.needsUpdate)
}
