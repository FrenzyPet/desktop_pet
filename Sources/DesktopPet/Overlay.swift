import AppKit
import SpriteKit

@MainActor
final class Overlay: NSObject, NSApplicationDelegate {
    private let window = NSWindow(
        contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private let view = SKView()
    private let scene = OverlayScene()
    private let size = CGSize(width: 64, height: 64)
    private lazy var placeholder = SKShapeNode(rectOf: size, cornerRadius: 12)

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.ignoresMouseEvents = true

        view.allowsTransparency = true
        window.contentView = view
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        placeholder.fillColor = .systemOrange
        placeholder.lineWidth = 0
        scene.addChild(placeholder)
        placeOverlay()

        // Для замеров в M1 запускаем с -OverlayFPS 15 или 60.
        view.preferredFramesPerSecond = scene.fps == 60 ? 60 : 15
        if scene.fps == 60 {
            let move = SKAction.moveBy(x: 128, y: 0, duration: 2)
            placeholder.run(.repeatForever(.sequence([move, move.reversed()])))
        }
        view.presentScene(scene)
        window.orderFrontRegardless()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        placeOverlay()
    }

    private func placeOverlay() {
        guard let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
        let visible = screen.visibleFrame
        placeholder.position = CGPoint(
            x: visible.midX - screen.frame.minX,
            y: visible.minY - screen.frame.minY + size.height / 2
        )
        assert(abs(window.convertToScreen(placeholder.frame).minY - visible.minY) < 1)
        view.isPaused = false
    }
}

private final class OverlayScene: SKScene {
    let fps = UserDefaults.standard.integer(forKey: "OverlayFPS")

    override func didFinishUpdate() {
        // При запуске и смене экрана сначала рисуем один кадр.
        if fps == 0 { view?.isPaused = true }
    }
}
