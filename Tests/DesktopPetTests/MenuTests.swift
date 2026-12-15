import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test func menuTogglesSamePanelAndKeepsQuitAvailable() throws {
    let app = NSApplication.shared
    let overlay = try Overlay(previewClip: "loaf")
    let pet = overlay.scene.pet
    let menu = overlay.makeMenu()
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        pet.scene?.view?.window?.orderOut(nil)
    }
    let view = try #require(pet.scene?.view)
    let panel = try #require(view.window)
    let texture = pet.texture
    let position = pet.position
    let toggle = try #require(menu.items.first)
    let quit = try #require(menu.items.last)
    #expect(quit.title == "Выйти")
    #expect(quit.action == #selector(NSApplication.terminate(_:)))
    #expect(quit.target === app)
    #expect(quit.keyEquivalent == "q")
    for _ in 0..<3 {
        #expect(toggle.title == "Спрятать Сенеку")
        #expect(panel.isVisible)
        menu.performActionForItem(at: 0)
        menu.update()
        #expect(!panel.isVisible)
        #expect(panel.ignoresMouseEvents)
        #expect(toggle.title == "Показать Сенеку")
        #expect(toggle.isEnabled && quit.isEnabled)
        overlay.applicationDidChangeScreenParameters(
            Notification(name: NSApplication.didChangeScreenParametersNotification))
        #expect(!panel.isVisible)
        #expect(view.scene == nil && view.isPaused)
        menu.performActionForItem(at: 0)
        #expect(panel.isVisible)
        #expect(pet.scene?.view?.window === panel)
        #expect(pet.texture === texture)
        #expect(pet.position == position)
    }
}

@MainActor
@Test func hidingEndsDragAndShowingDoesNotSkipFall() throws {
    _ = NSApplication.shared
    // Точка захвата на высоте 60 попадает в сидящего кота, но не в спящего.
    let overlay = try Overlay(now: PetController.EventTime.noon)
    let pet = overlay.scene.pet
    let menu = overlay.makeMenu()
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        pet.scene?.view?.window?.orderOut(nil)
    }
    let scene = try #require(pet.scene as? OverlayScene)
    let panel = try #require(scene.view?.window)
    let start = pet.position
    let toggle = menu.indexOfItem(withTitle: "Спрятать Сенеку")
    try #require(toggle >= 0)
    func send(_ type: NSEvent.EventType, height: CGFloat) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: start.x, y: start.y + height + 60),
                modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
        scene.handleMouseEvent(event)
    }
    try send(.leftMouseDown, height: 0)
    try send(.leftMouseDragged, height: 160)
    let raised = pet.position
    #expect(abs(raised.y - start.y - 160) < 0.01)
    menu.performActionForItem(at: toggle)
    #expect(scene.controller?.needsUpdate == false)
    menu.performActionForItem(at: toggle)
    #expect(scene.controller?.needsUpdate == true)
    scene.update(1)
    scene.update(1.1)
    let falling = pet.position
    #expect(falling.y < raised.y && falling.y > start.y)
    menu.performActionForItem(at: toggle)
    scene.update(50)
    #expect(pet.position == falling)
    menu.performActionForItem(at: toggle)
    scene.update(100)
    #expect(pet.position == falling)
    scene.update(101)
    #expect(pet.position == start)
}
