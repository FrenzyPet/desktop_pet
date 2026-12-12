import AppKit
import SpriteKit

@MainActor
final class Overlay: NSObject, NSApplicationDelegate {
    private let window = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let view = OverlayView()
    private let scene = OverlayScene()
    private var mouseMonitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [
            .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .canJoinAllApplications,
        ]
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true

        view.allowsTransparency = true
        window.contentView = view
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        let placeholder = scene.placeholder
        placeholder.fillColor = .systemOrange
        placeholder.lineWidth = 0
        scene.addChild(placeholder)
        placeOverlay()

        if scene.fps > 0 {
            view.preferredFramesPerSecond = scene.fps
        }
        if scene.fps == 60 {
            let move = SKAction.moveBy(x: 128, y: 0, duration: 2)
            placeholder.run(.repeatForever(.sequence([move, move.reversed()])))
        }
        view.presentScene(scene)
        window.orderFrontRegardless()

        // Пока окно пропускает мышь, движения получает другое приложение. Над квадратом — мы.
        let mouseEvents: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp,
        ]
        mouseMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak scene] event in
                scene?.handleMouseEvent(event)
            },
            NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak scene] event in
                scene?.handleMouseEvent(event)
                return event
            },
        ].compactMap { $0 }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationDidChangeScreenParameters(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        for monitor in mouseMonitors { NSEvent.removeMonitor(monitor) }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        placeOverlay()
    }

    private func placeOverlay() {
        guard let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
        let visible = screen.visibleFrame
        let placeholder = scene.placeholder
        placeholder.position = CGPoint(
            x: visible.midX - screen.frame.minX,
            y: visible.minY - screen.frame.minY + placeholder.frame.height / 2
        )
        assert(abs(window.convertToScreen(placeholder.frame).minY - visible.minY) < 1)
        assert(scene.hitsPlaceholder(at: placeholder.position))
        assert(!scene.hitsPlaceholder(at: placeholder.frame.insetBy(dx: 1, dy: 1).origin))
        view.isPaused = false
    }
}

private final class OverlayView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.alphaValue = 0.6
    }

    override func mouseUp(with event: NSEvent) {
        window?.alphaValue = 1
    }
}

final class OverlayScene: SKScene {
    let fps = UserDefaults.standard.integer(forKey: "OverlayFPS")
    let placeholder = SKShapeNode(rectOf: CGSize(width: 64, height: 64), cornerRadius: 12)
    private var heldButtons: Set<Int> = []

    func hitsPlaceholder(at point: CGPoint) -> Bool {
        let local = placeholder.convert(point, from: self)
        return placeholder.path?.contains(local) == true
    }

    func handleMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            heldButtons.insert(event.buttonNumber)
            return
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            heldButtons.remove(event.buttonNumber)
        case .mouseMoved:
            // После системного перетаскивания монитор может пропустить mouseUp.
            if !heldButtons.isEmpty {
                heldButtons.removeAll()
                view?.window?.alphaValue = 1
            }
        default:
            return
        }
        updateMouseTarget()
    }

    private func updateMouseTarget() {
        // Сохраняем получателя до отпускания последней кнопки, даже если квадрат уехал.
        guard heldButtons.isEmpty, let view, let window = view.window else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let ignore = !hitsPlaceholder(at: convertPoint(fromView: point))
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
    }

    override func didFinishUpdate() {
        // Квадрат может проехать под неподвижным курсором.
        updateMouseTarget()
        // При запуске и смене экрана сначала рисуем один кадр.
        if fps <= 0 { view?.isPaused = true }
    }
}
