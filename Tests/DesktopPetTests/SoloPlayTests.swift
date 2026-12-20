import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: [30, 60, 120], BehaviorSnapshot.BallGame.allCases)
func soloPlayFollowsTheRealBall(fps: Int, game: BehaviorSnapshot.BallGame) throws {
    for left in [false, true] {
        try playBall(game, fps: fps, left: left)
    }
}

@MainActor
private func makeBallScene(width: CGFloat, left: Bool) throws -> (
    SKRenderer, OverlayScene, PetController
) {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: width, height: 360)
    scene.playArea = CGRect(x: 0, y: 30, width: scene.size.width, height: 330)
    renderer.scene = scene
    if left { scene.pet.xScale *= -1 }
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.playArea)
    controller.start(walkingTo: nil)
    return (renderer, scene, controller)
}

@MainActor
private func playBall(_ game: BehaviorSnapshot.BallGame, fps: Int, left: Bool) throws {
    let (renderer, scene, controller) = try makeBallScene(
        width: fps == 30 ? 420 : fps == 60 ? 720 : 900, left: left)
    controller.startActivity(.ball(game))
    var toy: Ball?
    var previous: PetCommand.Animation?
    var hits = 0
    var catches = 0
    var lastX: CGFloat?
    var runs = 0
    var walks = 0
    var invitations = 0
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
            case .idleClip("tapBall"), .idleClip("smackBall"), .idleClip("nudgeBall"),
                .idleClip("batBall"):
                let body = try #require(ball.node.physicsBody)
                #expect(body.velocity.dx * sign > 0)
                hits += 1
                lastX = point.x
            case .pose(.chase): runs += 1
            case .pose(.walk): walks += 1
            case .idleClip("inviteBall"):
                invitations += 1
                #expect(catches == 1 && !ball.isMoving)
            case .idleClip("pinBall"), .idleClip("catchBall"), .idleClip("stopBall"),
                .idleClip("quickPin"):
                catches += 1
                #expect(!ball.isMoving && point.y == scene.playArea.minY + 14)
                #expect(abs((point.x - scene.pet.position.x) * sign - 36) < 0.1)
                let travel = abs(point.x - (lastX ?? point.x))
                // На узкой сцене для короткого толчка достаточно диаметра мячика.
                #expect(travel > (game == .classic ? 40 : 2 * PetSize.regular.ballRadius))
                if game == .lazy { #expect(travel < 48) }
                #expect(scene.playArea.contains(scene.pet.frame))
                lastX = nil
            case .pose(.sit):
                #expect(invitations == 1 && hits == catches)
                switch game {
                case .lazy: #expect(hits == 1 && runs == 0 && walks == 1)
                case .classic: #expect(hits == 2 && runs == 2 && walks == 0)
                case .kitten: #expect(hits == 3 && runs == 3 && walks == 0)
                }
                #expect(!controller.needsUpdate && !ball.isMoving)
                #expect(controller.currentBehavior().canPlayBall, "Мячик остался на x=\(point.x)")
                return
            default: break
            }
        }
    }
    Issue.record("Игра не завершилась")
}

@MainActor
@Test(arguments: [false, true])
func soloPlayCanRestartOnANarrowScreenAfterNudge(left: Bool) throws {
    try repeatGame(.lazy, width: 300, fps: 60, left: left, ballX: 120)
    try repeatGame(.lazy, width: 272, fps: 60, left: left, ballX: 136)
}

@MainActor
@Test(arguments: [false, true])
func soloPlayCanRestartOnANarrowScreenAfterKitten(left: Bool) throws {
    try repeatGame(.kitten, width: 416, fps: 12, left: left)
}

@MainActor
private func repeatGame(
    _ game: BehaviorSnapshot.BallGame, width: CGFloat, fps: Int, left: Bool, ballX: CGFloat? = nil
) throws {
    let (renderer, scene, controller) = try makeBallScene(width: width, left: left)
    if let ballX {
        scene.toggleBall()
        scene.apply(.place(x: left ? ballX : width - ballX))
        controller.ballChanged()
    }

    var tick = 0
    for choice in [game, .lazy] {
        controller.startActivity(.ball(choice))
        try #require(controller.currentBehavior().occupation == .play)
        let start = scene.ball?.node.position.x
        let deadline = tick + fps * 40
        while controller.simulation.behavior(localHour: 12).animation != .pose(.sit) {
            tick += 1
            try #require(tick < deadline)
            renderer.update(atTime: 1 + Double(tick) / Double(fps))
        }
        let ball = try #require(scene.ball)
        #expect(!ball.isMoving && scene.frame.contains(scene.pet.frame))
        if let start { #expect(abs(ball.node.position.x - start) > 1) }
        try #require(
            controller.currentBehavior().canStart(.ball(.lazy)),
            "После \(choice) мячик остался на x=\(ball.node.position.x)")
    }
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
    controller.startActivity(.ball(.classic))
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
        controller.startActivity(.ball(.classic))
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
    controller.startActivity(.ball(.classic))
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

@MainActor
@Test(arguments: [false, true], PetSize.allCases)
func resizingDuringChaseStillCatchesTheSameBall(thrown: Bool, size: PetSize) throws {
    let (renderer, scene, controller) = try makeBallScene(width: 1200, left: false)
    controller.resize(to: size)
    scene.toggleBall()
    let ball = try #require(scene.ball)
    if thrown {
        ball.pickUp(at: ball.node.position, time: 0)
        controller.ballGrabbed()
        ball.drag(to: CGPoint(x: 920, y: 60), time: 0.3)
        controller.ballReleased(thrown: ball.release(at: CGPoint(x: 930, y: 60), time: 0.35))
    } else {
        scene.apply(.place(x: 540))
        controller.ballChanged()
        controller.startActivity(.ball(.classic))
    }

    var chaseFrames = 0
    let resizeAt = thrown ? 30 : 2
    let next: PetSize = size == .large ? .small : .large
    for tick in 0...900 {
        renderer.update(atTime: 1 + Double(tick) / 60)
        let animation = controller.simulation.behavior(localHour: 12).animation
        if animation == .pose(.chase) {
            chaseFrames += 1
            if chaseFrames == resizeAt {
                controller.resize(to: next)
                try #require(controller.currentBehavior().animation == .pose(.chase))
                #expect(controller.needsUpdate)
            }
        }
        if animation == .idleClip(thrown ? "catchThrow" : "pinBall") {
            #expect(chaseFrames >= resizeAt)
            #expect(scene.ball === ball && !ball.isMoving)
            #expect(scene.playArea.contains(scene.pet.frame))
            #expect(abs(ball.node.position.x - scene.pet.position.x - 18 * scene.pet.xScale) < 0.1)
            return
        }
    }
    Issue.record("Сенека не поймал мячик после смены размера")
}

@MainActor
@Test(arguments: [false, true])
func resizingDuringCarryKeepsTheBallInTheMouthThenUnderThePaw(left: Bool) throws {
    let (renderer, scene, controller) = try makeBallScene(width: 720, left: left)
    controller.startActivity(.ball(.lazy))
    let pet = scene.pet
    var resized = false
    for tick in 0...1200 {
        renderer.update(atTime: 1 + Double(tick) / 60)
        guard let ball = scene.ball else { continue }
        if !resized && ball.isCarried && scene.playArea.contains(pet.frame) {
            for size in [PetSize.small, .large] {
                controller.resize(to: size)
                try #require(scene.ball === ball && ball.isCarried && !ball.isMoving)
                #expect(ball.node.position == pet.convert(pet.mouth, to: scene))
                #expect(ball.node.size.width == CGFloat(14 * size.scale))
            }
            resized = true
        }
        if resized && !ball.isCarried {
            #expect(ball.node.frame.minY == scene.playArea.minY)
            #expect(ball.node.position.x == pet.position.x + 18 * pet.xScale)
            try #require(controller.currentBehavior().animation == .idleClip("watchBall"))
            controller.resize(to: .small)
            #expect(controller.currentBehavior().animation == .idleClip("watchBall"))
            #expect(ball.node.position.x == pet.position.x + 18 * pet.xScale)
            #expect(ball.node.frame.minY == scene.playArea.minY)
            return
        }
    }
    Issue.record("Сенека не донёс мячик после смены размера")
}
