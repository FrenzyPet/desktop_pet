import AppKit
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [30, 60, 120])
func ballBouncesRollsAndStops(fps: Int) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 600, height: 400)
    renderer.scene = scene
    let area = CGRect(x: 40, y: 30, width: 530, height: 320)
    scene.playArea = area
    scene.pet.position = CGPoint(x: 150, y: area.minY)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    let node = ball.node
    let radius = node.size.width / 2
    #expect(radius == 14)
    #expect(node.texture?.filteringMode == .nearest)
    #expect(!ball.hits(CGPoint(x: node.position.x + 12, y: node.position.y + 12)))
    let start = node.position
    ball.pickUp(at: start, time: 0)
    ball.release(at: CGPoint(x: start.x + 60, y: start.y + 40), time: 0.05)
    let body = try #require(node.physicsBody)
    #expect(abs(body.velocity.dx - 1200) < 1 && abs(body.velocity.dy - 800) < 1)
    var hitWall = false
    var bounced = false
    var spun = false
    var lowest = CGFloat.infinity
    let limits = area.insetBy(dx: radius - 1, dy: radius - 1)
    for i in 0...(fps * 10) {
        renderer.update(atTime: 1 + Double(i) / Double(fps))
        try #require(limits.contains(node.position))
        if body.velocity.dx < 0 { hitWall = true }
        if abs(node.zRotation) > 0.1 { spun = true }
        lowest = min(lowest, node.position.y)
        if lowest < area.minY + radius + 10, node.position.y > lowest + 10 { bounced = true }
        if !ball.isMoving { break }
    }
    #expect(hitWall && bounced && spun)
    #expect(!ball.isMoving)
    #expect(node.position.y == area.minY + radius)
    let newArea = CGRect(x: 80, y: 10, width: 200, height: 150)
    scene.playArea = newArea
    #expect(node.position.y == newArea.minY + radius)
    #expect(node.position.x <= newArea.maxX - radius)
}

@MainActor
@Test func ballThrowUsesRecentMotionAndLimitsSpeed() throws {
    let area = CGRect(x: 20, y: 40, width: 600, height: 400)
    let ball = try #require(Ball(in: area, near: .zero))
    let point = CGPoint(x: 250, y: 170)
    ball.pickUp(at: ball.node.position, time: 0)
    ball.drag(to: point, time: 0.5)
    ball.release(at: point, time: 1)
    #expect(ball.node.physicsBody?.velocity == .zero)
    ball.pickUp(at: point, time: 2)
    ball.drag(to: CGPoint(x: 500, y: 170), time: 2.4)
    ball.release(at: point, time: 2.41)
    let velocity = try #require(ball.node.physicsBody?.velocity)
    #expect(abs(velocity.dx + 1600) < 1 && velocity.dy == 0)
    ball.pickUp(at: point, time: 3)
    ball.drag(to: .zero, time: 3.01)
    #expect(ball.node.position == CGPoint(x: 34, y: 54))
    ball.release(at: nil, time: 0)
    #expect(ball.node.physicsBody?.velocity == .zero)
}

@MainActor
@Test func ballThrowFollowsLastSwingAfterReversal() throws {
    let ball = try #require(Ball(in: CGRect(x: 0, y: 0, width: 600, height: 400), near: .zero))
    let start = CGPoint(x: 400, y: 150)
    ball.node.position = start
    ball.pickUp(at: start, time: 0)
    ball.drag(to: CGPoint(x: 290, y: 150), time: 0.03)
    ball.drag(to: CGPoint(x: 335, y: 150), time: 0.06)
    ball.release(at: CGPoint(x: 365, y: 150), time: 0.08)
    let velocity = try #require(ball.node.physicsBody?.velocity)
    #expect(abs(velocity.dx - 1500) < 1 && velocity.dy == 0)

    // Дрожь на одну точку при отпускании не должна разворачивать бросок.
    ball.pickUp(at: ball.node.position, time: 1)
    ball.drag(to: CGPoint(x: 365, y: 90), time: 1.04)
    ball.drag(to: CGPoint(x: 365, y: 130), time: 1.07)
    ball.release(at: CGPoint(x: 365, y: 129), time: 1.08)
    let upward = try #require(ball.node.physicsBody?.velocity)
    #expect(upward.dx == 0 && abs(upward.dy - 975) < 1)
}

@MainActor
@Test func ballPickupReleasesPetAfterMissedMouseUp() throws {
    _ = NSApplication.shared
    let area = CGRect(x: 0, y: 0, width: 600, height: 400)
    let panel = TestPanel(
        contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: area)
    panel.contentView = view
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = area.size
    scene.playArea = area
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: area)
    controller.start(walkingTo: nil)
    scene.toggleBall()
    let ball = try #require(scene.ball)

    func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                pressure: 1))
        scene.handleMouseEvent(event)
    }

    try send(.leftMouseDown, at: CGPoint(x: scene.pet.position.x, y: 60))
    try send(.leftMouseDragged, at: ball.node.position)
    try #require(scene.pet.position.y > 0 && !controller.needsUpdate)
    // Система пропустила отпускание. Следующее нажатие пришло без движения мыши.
    try send(.leftMouseDown, at: ball.node.position)
    #expect(ball.isHeld && controller.needsUpdate)
    try send(.leftMouseUp, at: ball.node.position)
    controller.update(at: 1)
    controller.update(at: 2)
    #expect(!ball.isHeld && scene.pet.position.y == 0)
}

@MainActor
@Test(arguments: [false, true])
func ballCapturesDragOverPetAndWakesScene(missedUp: Bool) throws {
    _ = NSApplication.shared
    let area = CGRect(x: 0, y: 0, width: 600, height: 400)
    let panel = TestPanel(
        contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: area)
    panel.contentView = view
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = area.size
    scene.playArea = area
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: area)
    controller.start(walkingTo: nil)
    let pet = scene.pet.position
    scene.toggleBall()
    let ball = try #require(scene.ball)
    scene.didFinishUpdate()
    scene.didFinishUpdate()
    #expect(!view.isPaused)

    func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ time: Double) throws {
        panel.cursor = CGPoint(x: x, y: y)
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: panel.cursor, modifierFlags: [], timestamp: time,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                pressure: 1))
        scene.handleMouseEvent(event)
    }
    let start = ball.node.position
    try send(.mouseMoved, start.x + 12, start.y + 12, 0)
    #expect(panel.ignoresMouseEvents)
    try send(.mouseMoved, start.x, start.y, 0.1)
    #expect(!panel.ignoresMouseEvents)
    ball.node.position = CGPoint(x: pet.x, y: 60)
    #expect(!scene.hitsPet(at: ball.node.position))
    try send(.leftMouseDown, pet.x + 6, 60, 1)
    scene.didFinishUpdate()
    #expect(view.isPaused && ball.isHeld)
    #expect(controller.simulation.watchesBall && !controller.needsUpdate)
    try send(.leftMouseDragged, 560, 60, 1.02)
    #expect(scene.pet.look?.x == 1 && scene.pet.look?.ear == 1)
    try send(.leftMouseDragged, 206, 160, 1.05)
    #expect(!view.isPaused && !panel.ignoresMouseEvents)
    #expect(abs(ball.node.position.x - 200) < 0.01 && abs(ball.node.position.y - 160) < 0.01)
    #expect(scene.pet.position == pet && controller.canPet)
    #expect(scene.pet.look?.x == -1 && scene.pet.look?.y == 1 && scene.pet.look?.ear == -1)
    try send(missedUp ? .mouseMoved : .leftMouseUp, 186, 160, 1.07)
    #expect(!ball.isHeld && ball.isMoving)
    let velocity = try #require(ball.node.physicsBody?.velocity)
    #expect(missedUp ? velocity == .zero : velocity.dx < 0)
    #expect(!controller.simulation.watchesBall)
    // При пропущенном отпускании тот же mouseMoved возвращает внимание к курсору.
    if !missedUp { #expect(scene.pet.look == nil) }
    #expect(
        controller.currentBehavior().animation == (missedUp ? .pose(.sit) : .idleClip("springBall"))
    )
    scene.toggleBall()
    scene.didFinishUpdate()
    #expect(scene.ball == nil && scene.physicsBody == nil && view.isPaused)
    #expect(panel.ignoresMouseEvents)
}

@MainActor
@Test func ballMenuKeepsOneToyAcrossHiding() throws {
    _ = NSApplication.shared
    let overlay = try Overlay(now: PetController.EventTime.noon)
    let scene = overlay.scene
    let menu = overlay.makeMenu()
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        scene.view?.window?.orderOut(nil)
    }
    let item = try #require(menu.item(withTitle: "Достать мячик"))
    let hide = menu.indexOfItem(withTitle: "Спрятать Сенеку")
    try #require(hide >= 0)
    menu.performActionForItem(at: menu.index(of: item))
    let ball = try #require(scene.ball)
    #expect(item.title == "Убрать мячик" && ball.node.scene === scene)
    let position = ball.node.position
    menu.performActionForItem(at: hide)
    menu.update()
    #expect(!item.isEnabled && scene.view == nil)
    menu.performActionForItem(at: hide)
    menu.update()
    #expect(item.isEnabled && scene.ball === ball && ball.node.position == position)
    menu.performActionForItem(at: menu.index(of: item))
    #expect(item.title == "Достать мячик" && scene.ball == nil && ball.node.scene == nil)
}

@MainActor
@Test func ballResumesFlightWithoutCatchingUpAfterHiding() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 720, height: 480)
    scene.playArea = scene.frame
    scene.toggleBall()
    let ball = try #require(scene.ball)
    let start = ball.node.position
    ball.pickUp(at: start, time: 0)
    ball.release(at: CGPoint(x: start.x + 40, y: start.y + 20), time: 0.05)

    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    renderer.scene = scene
    for frame in 0...6 { renderer.update(atTime: 1 + Double(frame) / 60) }
    let before = ball.node.position
    try #require(before.x > start.x + 40 && before.y > start.y)

    // SKRenderer задаёт время кадров. Переподключение через SKView, как в меню,
    // сбрасывает отсчёт физики. Одна лишь смена renderer.scene его не сбрасывает.
    renderer.scene = nil
    let view = SKView(frame: scene.frame)
    view.presentScene(scene)
    view.presentScene(nil)
    renderer.scene = scene
    // Прошла минута. Время должно быть меньше часов системы, от которых SKView ведёт отсчёт,
    // иначе тест падает сразу после перезагрузки Mac.
    renderer.update(atTime: 61.1)
    let resumed = ball.node.position
    #expect(abs(resumed.x - before.x) < 20 && abs(resumed.y - before.y) < 10)
    renderer.update(atTime: 61.1 + 1.0 / 60)
    #expect(ball.node.position.x > resumed.x && ball.isMoving)
}

@MainActor
@Test func ballRollsOnFloorAndStaysInsideAfterResize() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 720, height: 480)
    renderer.scene = scene
    scene.playArea = scene.frame
    scene.toggleBall()
    let ball = try #require(scene.ball)
    let node = ball.node
    for i in 0...180 { renderer.update(atTime: 1 + Double(i) / 60) }
    try #require(!ball.isMoving)
    let start = node.position
    ball.pickUp(at: start, time: 4)
    ball.release(at: CGPoint(x: start.x + 30, y: start.y), time: 4.06)
    for i in 1...30 { renderer.update(atTime: 4 + Double(i) / 60) }
    #expect(node.position.x > start.x + 130)
    #expect(abs(node.position.y - start.y) < 3)
    #expect(abs(node.zRotation) > 0.01)
    let area = CGRect(x: 60, y: 80, width: 180, height: 300)
    scene.playArea = area
    for i in 31...480 {
        renderer.update(atTime: 4 + Double(i) / 60)
        try #require(area.insetBy(dx: 13, dy: 13).contains(node.position))
        if !ball.isMoving { break }
    }
    #expect(!ball.isMoving && node.position.y == 94)
}
