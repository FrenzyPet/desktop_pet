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
        if animation == .idleClip("catchBall"), !caught {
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
