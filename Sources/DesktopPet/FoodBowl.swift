import SpriteKit

/// Три кадра одного размера: полная миска, остатки корма и пустая миска.
@MainActor
final class FoodBowl {
    let node: SKSpriteNode
    private let frames: [SKTexture]
    private var isEmpty = false

    init?() {
        guard
            let url = Bundle.module.url(
                forResource: "bowl", withExtension: "png", subdirectory: "Sprites"),
            let image = NSImage(contentsOf: url)
        else { return nil }
        let sheet = SKTexture(image: image)
        frames = (0..<3).map { index in
            let rect = CGRect(x: CGFloat(index) / 3, y: 0, width: 1.0 / 3, height: 1)
            let frame = SKTexture(rect: rect, in: sheet)
            frame.filteringMode = .nearest
            return frame
        }
        node = SKSpriteNode(texture: frames[0])
        node.anchorPoint = CGPoint(x: 0.5, y: 0)
        node.zPosition = 1
    }

    func show(empty: Bool) {
        guard empty != isEmpty else { return }
        isEmpty = empty
        node.texture = empty ? frames.last : frames.first
    }

    func empty(over duration: TimeInterval) {
        // Полная миска уже на сцене. Две смены текстуры дешевле непрерывной SKAction.animate.
        let step = duration / Double(frames.count)
        let changes = frames.dropFirst().flatMap { texture -> [SKAction] in
            [.wait(forDuration: step), .setTexture(texture)]
        }
        node.run(.sequence(changes))
    }

    func remove() {
        node.removeAllActions()
        node.removeFromParent()
        isEmpty = false
        node.texture = frames[0]
    }
}
