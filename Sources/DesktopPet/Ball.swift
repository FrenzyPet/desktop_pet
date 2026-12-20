import PetCore
import SpriteKit

/// Полосатый мячик. Физика работает от броска или удара до остановки или захвата.
@MainActor
final class Ball {
    static let restitution: CGFloat = 0.62
    static let friction: CGFloat = 0.6

    let node: SKSpriteNode
    private var radius: CGFloat
    private var area: CGRect
    private var grabOffset: CGVector?
    private var samples: [(point: CGPoint, time: TimeInterval)] = []

    private(set) var isCarried = false
    var state: BallState {
        if isHeld { return .held }
        if isMoving || isCarried {
            return .moving(x: node.position.x, height: node.position.y - area.minY - radius)
        }
        return .resting(x: node.position.x)
    }

    var isHeld: Bool { grabOffset != nil }
    var isMoving: Bool { node.physicsBody != nil }

    init?(in area: CGRect, near pet: CGPoint, size: PetSize = .regular) {
        radius = size.ballRadius
        guard
            let url = Bundle.module.url(
                forResource: "ball", withExtension: "png", subdirectory: "Sprites"),
            let image = NSImage(contentsOf: url)
        else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .nearest
        node = SKSpriteNode(texture: texture)
        node.size = CGSize(width: radius * 2, height: radius * 2)
        node.zPosition = 2
        self.area = area
        let x = pet.x <= area.midX ? pet.x + 108 : pet.x - 108
        node.position = confined(CGPoint(x: x, y: area.minY + 120))
        launch(.zero)
    }

    private func confined(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: area.width < 2 * radius
                ? area.midX : min(area.maxX - radius, max(area.minX + radius, point.x)),
            y: area.height < 2 * radius
                ? area.midY : min(area.maxY - radius, max(area.minY + radius, point.y)))
    }

    func resize(for size: PetSize) {
        radius = size.ballRadius
        node.size = CGSize(width: radius * 2, height: radius * 2)
        resize(to: area)
        if let body = node.physicsBody {
            launch(body.velocity)
        }
    }

    func resize(to area: CGRect) {
        self.area = area
        var position = node.position
        if !isHeld && !isMoving && !isCarried { position.y = area.minY + radius }
        node.position = confined(position)
        samples.removeAll()
    }

    func hits(_ point: CGPoint) -> Bool {
        hypot(point.x - node.position.x, point.y - node.position.y) <= radius
    }

    func apply(_ action: PetCommand.Ball) {
        guard !isHeld else { return }
        isCarried = action == .carry
        switch action {
        case .carry:
            node.physicsBody = nil
        case .drop:
            node.position = confined(node.position)
            launch(.zero)
        case .place(let x):
            node.physicsBody = nil
            node.position = confined(CGPoint(x: x, y: area.minY + radius))
        case .hit(let dx, let dy):
            launch(CGVector(dx: dx, dy: dy))
        }
    }

    func pickUp(at point: CGPoint, time: TimeInterval) {
        isCarried = false
        node.physicsBody = nil
        grabOffset = CGVector(dx: node.position.x - point.x, dy: node.position.y - point.y)
        samples = [(node.position, time)]
    }

    func drag(to point: CGPoint, time: TimeInterval) {
        guard let grabOffset else { return }
        node.position = confined(CGPoint(x: point.x + grabOffset.dx, y: point.y + grabOffset.dy))
        // Только конец жеста определяет бросок. После паузы мяч просто падает.
        samples.removeAll { time - $0.time > 0.09 }
        samples.append((node.position, time))
    }

    private var throwVelocity: CGVector {
        guard let end = samples.last else { return .zero }
        // Идём от отпускания назад до разворота. Замах до него в бросок не входит.
        // Дрожь в пределах двух точек не меняет направление.
        let tolerance: CGFloat = 2
        var start = end
        var distance: CGFloat = 0
        for sample in samples.dropLast().reversed() {
            let dx = end.point.x - start.point.x
            let dy = end.point.y - start.point.y
            let backtrack =
                (sample.point.x - start.point.x) * dx + (sample.point.y - start.point.y) * dy
            if distance > tolerance && backtrack > tolerance * distance { break }
            let length = hypot(end.point.x - sample.point.x, end.point.y - sample.point.y)
            if length >= distance {
                start = sample
                distance = length
            }
        }
        guard distance > tolerance, end.time > start.time else { return .zero }
        let dx = end.point.x - start.point.x
        let dy = end.point.y - start.point.y
        let speed = min(1600, distance / (end.time - start.time))
        return CGVector(dx: speed * dx / distance, dy: speed * dy / distance)
    }

    @discardableResult
    func release(at point: CGPoint?, time: TimeInterval) -> Bool {
        guard isHeld else { return false }
        if let point { drag(to: point, time: time) }
        let velocity = point == nil ? .zero : throwVelocity
        launch(velocity)
        grabOffset = nil
        samples.removeAll()
        return velocity != .zero
    }

    private func launch(_ velocity: CGVector) {
        let body = SKPhysicsBody(circleOfRadius: radius)
        body.usesPreciseCollisionDetection = true
        body.restitution = Self.restitution
        body.friction = Self.friction
        body.linearDamping = 0.5
        body.angularDamping = 1.35
        node.physicsBody = body
        body.velocity = velocity
        body.angularVelocity = -velocity.dx / radius
    }

    func settleIfNeeded() {
        // Упругий контакт с полом даёт микроподскоки даже при нулевой скорости по X.
        guard let body = node.physicsBody, node.position.y <= area.minY + radius + 2.5,
            abs(body.velocity.dy) < 55, abs(body.velocity.dx) < 14
        else { return }
        node.physicsBody = nil
        node.position = confined(CGPoint(x: node.position.x, y: area.minY + radius))
    }
}
