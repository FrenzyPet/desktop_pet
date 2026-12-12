import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

private final class TestPanel: NSPanel {
    override var mouseLocationOutsideOfEventStream: NSPoint { NSPoint(x: 50, y: 50) }
}

@MainActor
@Test func idleScenePausesAfterStartupAndWakesForMotion() throws {
    _ = NSApplication.shared
    let view = SKView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    view.presentScene(scene)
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
    panel.alphaValue = 0.6
    try send(.mouseMoved)
    #expect(panel.alphaValue == 1)
}
