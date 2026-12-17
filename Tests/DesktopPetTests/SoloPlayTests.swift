import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [30, 60, 120], [false, true])
func soloPlayFollowsTheRealBallAndCatchesItTwice(fps: Int, left: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: fps == 30 ? 420 : fps == 60 ? 720 : 900, height: 360)
    scene.playArea = CGRect(x: 0, y: 30, width: scene.size.width, height: 330)
    renderer.scene = scene
    if left { scene.pet.xScale *= -1 }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.playArea)
    controller.start(walkingTo: nil)
    controller.startActivity(.ball)
    var toy: Ball?
    var previous: PetCommand.Animation?
    var hits = 0
    var catches = 0
    var lastX: CGFloat?
    var runs = 0
    for tick in 0...(fps * 40) {
        renderer.update(atTime: 1 + Double(tick) / Double(fps))
        let animation = controller.simulation.behavior(localHour: 12).animation
        defer { previous = animation }
        guard let ball = scene.ball else { continue }
        if toy == nil { toy = ball }
        try #require(ball === toy)
        let point = ball.node.position
        let sign: CGFloat = left ? 1 : -1
        if ball.isCarried {
            try #require(!ball.isMoving)
            try #require(point == scene.pet.convert(scene.pet.mouth, to: scene))
            try #require((point.x - scene.pet.position.x) * sign > 0)
            continue
        }
        if animation != previous {
            switch animation {
            case .idleClip("tapBall"), .idleClip("smackBall"):
                let body = try #require(ball.node.physicsBody)
                #expect(body.velocity.dx * sign > 0)
                hits += 1
                lastX = point.x
            case .pose(.chase): runs += 1
            case .idleClip("pinBall"), .idleClip("catchBall"):
                catches += 1
                #expect(!ball.isMoving && point.y == scene.playArea.minY + 14)
                #expect(abs((point.x - scene.pet.position.x) * sign - 36) < 0.1)
                #expect(abs(point.x - (lastX ?? point.x)) > 40)
                #expect(scene.playArea.contains(scene.pet.frame))
                lastX = nil
            case .pose(.sit):
                #expect(hits == 2 && catches == 2)
                #expect(!controller.needsUpdate && !ball.isMoving)
                #expect(runs == 2)
                #expect(controller.currentBehavior().canPlayBall, "Мячик остался на x=\(point.x)")
                return
            default: break
            }
        }
    }
    Issue.record("Игра не завершилась")
}

@MainActor
@Test(arguments: [false, true], [45, 116])
func soloPlayCanRestartAfterHidingOnTheWayOutOfTheStash(left: Bool, distance: Int) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 1280, height: 360)
    scene.playArea = scene.frame
    renderer.scene = scene
    if left { scene.pet.xScale *= -1 }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.playArea)
    controller.start(walkingTo: nil)
    controller.startActivity(.ball)
    for tick in 0...1200 {
        renderer.update(atTime: 1 + Double(tick) / 60)
        guard let ball = scene.ball, ball.isCarried else { continue }
        let inset = left ? ball.node.position.x : scene.frame.maxX - ball.node.position.x
        guard inset >= CGFloat(distance) else { continue }
        controller.suspend()
        controller.resume()
        if distance == 45 {
            #expect(scene.ball == nil && ball.node.parent == nil && scene.physicsBody == nil)
        } else {
            try #require(scene.ball === ball && ball.isMoving)
            for frame in 1...180 {
                renderer.update(atTime: 1 + Double(tick + frame) / 60)
                if !ball.isMoving { break }
            }
            #expect(!ball.isMoving && ball.node.position.y == 14)
        }
        #expect(controller.currentBehavior().canPlayBall)
        controller.startActivity(.ball)
        #expect(controller.currentBehavior().occupation == .play)
        return
    }
    Issue.record("Сенека не вышел из тайника с мячиком")
}

@MainActor
@Test(arguments: [false, true])
func soloPlayLetsTheOwnerTakeTheBallFromSenecasMouth(left: Bool) throws {
    _ = NSApplication.shared
    let overlay = try Overlay(flip: left, now: PetController.EventTime.noon)
    let scene = overlay.scene
    let menu = overlay.makeMenu()
    let item = try #require(menu.item(withTitle: "Достать мячик"))
    let controller = try #require(scene.controller)
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    scene.size = CGSize(width: 720, height: 360)
    scene.playArea = scene.frame
    renderer.scene = scene
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    controller.startActivity(.ball)
    var time = 1.0
    for tick in 0...900 {
        time = 1 + Double(tick) / 60
        renderer.update(atTime: time)
        if let ball = scene.ball, ball.isCarried, scene.frame.contains(ball.node.frame) { break }
    }
    let ball = try #require(scene.ball)
    try #require(ball.isCarried)
    let position = scene.pet.position
    renderer.scene = nil
    let panel = TestPanel(
        contentRect: scene.frame, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: scene.frame)
    panel.contentView = view
    view.presentScene(scene)
    menu.update()
    #expect(item.title == "Убрать мячик")
    func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                pressure: 1))
        scene.handleMouseEvent(event)
    }
    try send(.leftMouseDown, at: ball.node.position)
    #expect(ball.isHeld && !ball.isCarried && !ball.isMoving)
    #expect(scene.pet.position == position)
    #expect(controller.currentBehavior().occupation == .stroll && controller.needsUpdate)
    let target = CGPoint(x: 350, y: 170)
    try send(.leftMouseDragged, at: target)
    scene.didEvaluateActions()
    #expect(ball.node.position == target)
    try send(.leftMouseUp, at: target)
    #expect(ball.isMoving && !controller.currentBehavior().canPlayBall)
    scene.toggleBall()
    #expect(scene.ball == nil && !controller.currentBehavior().canPlayBall)

    view.presentScene(nil)
    renderer.scene = scene
    for tick in 1...360 {
        renderer.update(atTime: time + Double(tick) / 60)
        if tick == 60 {
            let distance = (scene.pet.position.x - position.x) * (left ? 1 : -1)
            #expect(abs(distance - 48) < 1)
        }
    }
    #expect(scene.frame.contains(scene.pet.frame))
    #expect(controller.currentBehavior().canPlayBall)
}
