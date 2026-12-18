import PetCore
import SpriteKit

enum SayingCatalog {
    static let lines: [Saying] = {
        do {
            guard let url = Bundle.module.url(forResource: "Sayings", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode([Saying].self, from: Data(contentsOf: url))
        } catch {
            NSLog("Не удалось прочитать изречения Сенеки: %@", String(describing: error))
            return []
        }
    }()
}

/// Облачко живёт в координатах сцены, чтобы надпись не отражалась вслед за котом.
@MainActor
final class SpeechBubble {
    let node: SKSpriteNode
    private let tip: SKSpriteNode

    init(_ text: String) {
        let ink = NSColor(srgbRed: 0.15, green: 0.12, blue: 0.18, alpha: 1)
        let paper = NSColor(srgbRed: 1, green: 0.97, blue: 0.86, alpha: 1)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: ink,
        ]
        func width(_ line: String) -> CGFloat { line.size(withAttributes: attributes).width }
        // Короткое изречение разбиваем на две близкие по длине строки по границе слов.
        var lines = [text]
        if width(text) > 184 {
            let splits = text.indices.filter { text[$0] == " " }.map {
                [String(text[..<$0]), String(text[text.index(after: $0)...])]
            }
            if let best = splits.min(by: {
                max(width($0[0]), width($0[1])) < max(width($1[0]), width($1[1]))
            }) {
                lines = best
            }
        }
        let w = max(60, ceil((lines.map(width).max() ?? 0) / 2) * 2 + 28)
        let h = CGFloat(lines.count * 18 + 18)
        let body = NSImage(size: CGSize(width: w, height: h), flipped: false) { _ in
            func box(_ inset: CGFloat, _ color: NSColor) {
                color.setFill()
                for (dx, dy) in [(0.0, 6.0), (2.0, 2.0), (6.0, 0.0)] {
                    CGRect(x: 0, y: 0, width: w, height: h)
                        .insetBy(dx: dx + inset, dy: dy + inset).fill()
                }
            }
            box(0, ink)
            box(2, paper)
            for (index, line) in lines.enumerated() {
                line.draw(
                    at: CGPoint(x: round((w - width(line)) / 2), y: h - 26 - CGFloat(index * 18)),
                    withAttributes: attributes)
            }
            return true
        }
        let pointer = NSImage(size: CGSize(width: 20, height: 12), flipped: false) { _ in
            for i in 0...4 {
                let x = CGFloat(i * 2)
                ink.setFill()
                CGRect(x: x, y: 8 - x, width: 20 - 2 * x, height: 2).fill()
                paper.setFill()
                CGRect(x: x, y: 10 - x, width: 20 - 2 * x, height: 2).fill()
            }
            return true
        }
        node = SKSpriteNode(texture: SKTexture(image: body), size: body.size)
        tip = SKSpriteNode(texture: SKTexture(image: pointer), size: pointer.size)
        node.zPosition = 3
        tip.zPosition = 1
        node.addChild(tip)
    }

    func follow(_ pet: PetSprite, in area: CGRect) {
        let room = area.insetBy(dx: 4, dy: 4)
        let scale = min(
            1, room.width / node.size.width, (room.maxY - pet.frame.maxY - 12) / node.size.height)
        node.isHidden =
            scale < 0.65 || !area.contains(CGPoint(x: pet.position.x, y: pet.frame.midY))
        guard !node.isHidden else { return }
        node.setScale(scale)
        let half = node.size.width * scale / 2
        let head = pet.position.x + 5 * pet.xScale
        let center = min(room.maxX - half, max(room.minX + half, head.rounded()))
        node.position = CGPoint(x: center, y: pet.frame.maxY + 12 + node.size.height * scale / 2)
        let limit = node.size.width / 2 - 18
        tip.position = CGPoint(
            x: min(limit, max(-limit, ((head - center) / scale).rounded())),
            y: -node.size.height / 2 - 4)
    }
}
