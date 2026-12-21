import SpriteKit

/// Три кадра одного размера: полная миска, остатки корма и пустая миска.
@MainActor
final class FoodBowl {
    let node: SKSpriteNode
    private let frames: [SKTexture]
    private var isEmpty = false
    private var restingX: CGFloat = 0
    private var pixel: CGFloat = 1
    private var shiftPixels = 0
    var tapSound: (any SoundPlaying)?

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
        shiftPixels = 0
        node.texture = empty ? frames.last : frames.first
    }

    func place(at paws: CGPoint, scale: CGFloat) {
        node.setScale(abs(scale))
        pixel = scale
        let offset = node.frame.width / 4
        restingX = paws.x + (scale < 0 ? -offset : offset)
        node.position = CGPoint(x: restingX + CGFloat(shiftPixels) * pixel, y: paws.y)
    }

    /// Смещение от удара задано в пикселях кадра. Точка кормления остаётся на месте.
    func shift(by pixels: Int) {
        guard isEmpty else { return }
        // При ударе миска отъезжает, при отдаче смещение уменьшается.
        if pixels > shiftPixels { tapSound?.play() }
        shiftPixels = pixels
        let x = restingX + CGFloat(pixels) * pixel
        if node.position.x != x { node.position.x = x }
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
