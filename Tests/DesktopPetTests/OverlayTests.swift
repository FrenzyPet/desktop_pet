import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

private final class TestPanel: NSPanel {
    override var mouseLocationOutsideOfEventStream: NSPoint { NSPoint(x: 50, y: 50) }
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
    let scene = OverlayScene(size: view.bounds.size)
    scene.addChild(scene.placeholder)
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
    scene.placeholder.position = startInside ? cursor : .zero
    try send(.mouseMoved)
    #expect(panel.ignoresMouseEvents == !startInside)
    try send(.leftMouseDown)
    scene.placeholder.position = startInside ? .zero : cursor
    scene.didFinishUpdate()
    #expect(panel.ignoresMouseEvents == !startInside)
    try send(.leftMouseUp)
    #expect(panel.ignoresMouseEvents == startInside)
}
