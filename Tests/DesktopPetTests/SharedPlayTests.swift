import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [30, 60, 120], [false, true])
func sharedPlayFollowsTheThrowAfterAWallBounce(fps: Int, left: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 720, height: 400)
    scene.playArea = CGRect(x: 0, y: 30, width: 720, height: 370)
    renderer.scene = scene
    if left { scene.pet.xScale *= -1 }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.playArea)
    controller.start(walkingTo: nil)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    ball.pickUp(at: ball.node.position, time: -1)
    controller.ballGrabbed()
    #expect(scene.pet.look != nil)
    controller.ballReleased(thrown: ball.release(at: ball.node.position, time: -0.5))
    #expect(scene.pet.look == nil && !controller.simulation.watchesBall)
    #expect(controller.currentBehavior().occupation == .idle)
    ball.pickUp(at: ball.node.position, time: 0)
    controller.ballGrabbed()
    let sign: CGFloat = left ? -1 : 1
    let hand = CGPoint(x: 360 + sign * 215, y: 240)
    ball.drag(to: hand, time: 0.3)
    controller.updateBallLook()
    #expect(scene.pet.look == CursorAttention.Look(x: 1, y: 1, ear: 1))
    #expect(!controller.needsUpdate && !scene.pet.hasActions())
    let release = CGPoint(x: hand.x + sign * 62, y: 260)
    controller.ballReleased(thrown: ball.release(at: release, time: 0.34))
    #expect(scene.pet.look == nil)
    var bounced = false
    var ran = false
    var caught = false
    for tick in 0...(fps * 15) {
        let before = ball.node.position
        renderer.update(atTime: 1 + Double(tick) / Double(fps))
        if let velocity = ball.node.physicsBody?.velocity, velocity.dx * sign < 0 { bounced = true }
        let animation = controller.simulation.behavior(localHour: 12).animation
        if animation == .pose(.chase) { ran = true }
        if animation == .idleClip("catchThrow"), !caught {
            caught = true
            #expect(bounced && ran && !ball.isMoving)
            #expect(abs(before.x - ball.node.position.x) < 0.1)
            #expect(before.y <= scene.playArea.minY + 14 + 8)
            #expect(abs(abs(scene.pet.position.x - ball.node.position.x) - 36) < 0.1)
            #expect(scene.playArea.contains(scene.pet.frame))
        }
        if animation == .pose(.sit) {
            #expect(caught && !controller.needsUpdate && !ball.isMoving)
            return
        }
    }
    Issue.record("Сенека не закончил игру после броска")
}

@MainActor
@Test func behaviorPanelSeesBallWaitAndChaseWithoutTurning() throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 800, height: 400)
    scene.playArea = scene.frame
    renderer.scene = scene
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    ball.pickUp(at: ball.node.position, time: 0)
    controller.ballGrabbed()
    controller.ballReleased(thrown: ball.release(at: CGPoint(x: 500, y: 200), time: 0.05))
    // Удерживаем мячик в воздухе, затем смещаем дальше в ту же сторону.
    let body = try #require(ball.node.physicsBody)
    body.affectedByGravity = false
    body.velocity = .zero
    var steps: [PetCommand.Animation] = []
    controller.onBehaviorChange = { steps.append($0.animation) }
    for tick in 0...60 { renderer.update(atTime: 1 + Double(tick) / 60) }
    try #require(controller.simulation.watchesBall && controller.needsUpdate)
    #expect(steps == [.pose(.chase), .pose(.trackBall)])
    ball.node.position.x = 700
    for tick in 61...70 { renderer.update(atTime: 1 + Double(tick) / 60) }
    #expect(!controller.simulation.watchesBall && controller.needsUpdate)
    #expect(steps == [.pose(.chase), .pose(.trackBall), .pose(.chase)])
}

@MainActor
@Test(arguments: [PetCommand.Pose.loaf, .walk])
func ballPickupPlaysTheSitTransition(from pose: PetCommand.Pose) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 800, height: 400)
    scene.playArea = scene.frame
    renderer.scene = scene
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    controller.startActivity(.settle)
    var tick = 0
    func render() {
        tick += 1
        renderer.update(atTime: 1 + Double(tick) / 60)
    }
    var animation: PetCommand.Animation { controller.simulation.behavior(localHour: 12).animation }
    while tick < 900 && animation != .pose(pose) { render() }
    try #require(animation == .pose(pose))
    let origin = scene.pet.position
    ball.pickUp(at: ball.node.position, time: 0)
    controller.ballGrabbed()
    let transition = PetCommand.Animation.transition(from: pose, to: .sit)
    try #require(animation == transition)
    var frames = Set<ObjectIdentifier>()
    for _ in 0..<60 {
        guard animation == transition else { break }
        frames.insert(ObjectIdentifier(try #require(scene.pet.texture)))
        render()
    }
    #expect(frames.count >= 4)
    #expect(scene.pet.position == origin && scene.pet.look != nil)
    #expect(animation == .pose(.trackBall) && !controller.needsUpdate)
}

@MainActor
@Test(arguments: [30, 60, 120], [false, true])
func fetchBringsTheSameBallToTheMovingCursor(fps: Int, left: Bool) throws {
    try checkFetch(fps: fps, left: left, close: false)
}

@MainActor
@Test(arguments: [false, true])
func fetchLeavesACloseBallWithinTheMouseHitArea(left: Bool) throws {
    try checkFetch(fps: 60, left: left, close: true)
}

@MainActor
private func checkFetch(fps: Int, left: Bool, close: Bool) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 800, height: 400)
    scene.playArea = CGRect(x: 0, y: 30, width: 800, height: 370)
    let panel = TestPanel(
        contentRect: scene.frame, styleMask: .borderless, backing: .buffered, defer: false)
    let view = SKView(frame: scene.frame)
    panel.contentView = view
    view.presentScene(scene)
    renderer.scene = scene
    defer { view.presentScene(nil) }
    func mirror(_ x: CGFloat) -> CGFloat { left ? 800 - x : x }
    panel.cursor = CGPoint(x: mirror(260), y: 200)
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.playArea)
    controller.start(walkingTo: nil)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    ball.pickUp(at: ball.node.position, time: 0)
    controller.ballGrabbed()
    ball.drag(to: CGPoint(x: mirror(550), y: 44), time: 0.3)
    controller.ballReleased(thrown: ball.release(at: CGPoint(x: mirror(560), y: 44), time: 0.36))
    var lifted = false
    var returning = false
    var lowered = false
    for tick in 0...(fps * 15) {
        renderer.update(atTime: 1 + Double(tick) / Double(fps))
        let animation = controller.simulation.behavior(localHour: 12).animation
        let point = ball.node.position
        if ball.isCarried {
            try #require(!ball.isMoving && point == scene.pet.convert(scene.pet.mouth, to: scene))
            try #require(scene.playArea.contains(scene.pet.frame))
        }
        switch animation {
        case .idleClip("liftBall"):
            if point.y > 55 { lifted = true }
        case .pose(.fetch):
            try #require(lifted && ball.isCarried && controller.needsUpdate)
            if !returning {
                let goal = close ? scene.pet.position.x + (left ? 4 : -4) : mirror(150)
                panel.cursor = CGPoint(x: goal, y: 44)
            }
            returning = true
        case .idleClip("lowerBall"):
            if point.y == 44 { lowered = true }
        case .pose(.sit):
            #expect(lifted && returning && lowered)
            #expect(scene.ball === ball && !ball.isCarried && !ball.isMoving)
            #expect(abs(point.x - panel.cursor.x) < 0.01 && point.y == 44)
            #expect(ball.hits(panel.cursor))
            #expect(!controller.needsUpdate)
            return
        default: break
        }
    }
    Issue.record("Сенека не принёс мячик")
}
