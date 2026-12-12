import Foundation
import PetCore

@MainActor
final class PetController {
    private let pet: PetSprite
    private var motion: PetMotion
    private var displayed: PetMotion.Animation?
    private var lastUpdate: TimeInterval?
    private var pendingIdle: DispatchWorkItem?
    private var rng = SystemRandomNumberGenerator()

    var needsUpdate: Bool { motion.needsUpdate }

    init(pet: PetSprite) {
        self.pet = pet
        motion = PetMotion(facesLeft: pet.xScale < 0)
    }

    func place(in visible: CGRect) {
        // При отражении спрайта отступы от точки опоры меняются местами.
        let width = pet.frame.width
        let tail = width * pet.anchorPoint.x
        let nose = width - tail
        func range(_ left: CGFloat, _ right: CGFloat) -> ClosedRange<Double> {
            guard visible.width >= width else { return Double(visible.midX)...Double(visible.midX) }
            return Double(visible.minX + left)...Double(visible.maxX - right)
        }
        let floor = Double(visible.minY)
        let ceiling = max(floor, Double(visible.maxY - pet.frame.height))
        motion.place(
            facingLeft: range(nose, tail), facingRight: range(tail, nose),
            vertical: floor...ceiling, center: visible.midX)
        syncPosition()
    }

    func start(walkingTo target: Double?) {
        motion.start(walkingTo: target)
        render()
    }

    func pickUp(at point: CGPoint) {
        motion.pickUp(atX: point.x, y: point.y)
        render()
    }

    func drag(to point: CGPoint) {
        motion.drag(toX: point.x, y: point.y)
        syncPosition()
    }

    func release() {
        motion.release()
        render()
    }

    func suspend() {
        pendingIdle?.cancel()
    }

    func resume() {
        // Первый кадр задаёт начало отсчёта, чтобы кот не перескочил к цели.
        lastUpdate = nil
        // Прерванную паузу отсчитываем заново. Начатый клип сам запросит следующую.
        if pendingIdle?.isCancelled == true { scheduleIdleMotion() }
    }

    func update(at time: TimeInterval) {
        guard motion.needsUpdate else { return }
        motion.advance(by: time - (lastUpdate ?? time))
        lastUpdate = time
        render()
    }

    private func syncPosition() {
        let point = CGPoint(x: motion.x, y: motion.y)
        guard pet.position != point else { return }
        pet.position = point
        pet.scene?.view?.isPaused = false
    }

    private func render() {
        syncPosition()
        if (pet.xScale < 0) != motion.facesLeft { pet.xScale *= -1 }
        let animation = motion.animation
        guard displayed != animation else { return }
        displayed = animation
        lastUpdate = nil
        pendingIdle?.cancel()
        pendingIdle = nil
        switch animation {
        case .pose(let pose):
            play(pose.rawValue)
            scheduleIdleMotion()
        case .transition(let from, let to):
            guard let clip = pet.manifest.transitions[from.rawValue]?[to.rawValue] else {
                NSLog("Нет перехода Сенеки из %@ в %@", from.rawValue, to.rawValue)
                return
            }
            play(clip) { [weak self] in
                self?.motion.transitionFinished(animation)
                self?.render()
            }
        }
    }

    private func play(_ clip: String, completion: (@MainActor @Sendable () -> Void)? = nil) {
        do {
            try pet.play(clip, completion: completion)
        } catch {
            NSLog("Не удалось проиграть анимацию Сенеки: %@", String(describing: error))
        }
    }

    private func scheduleIdleMotion() {
        guard let pause = motion.nextIdlePause(using: &rng) else { return }
        // SKAction.wait держал бы рендер включённым на всю паузу.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingIdle = nil
            if let clip = motion.idlePauseFinished(using: &rng) {
                play(clip) { [weak self] in self?.scheduleIdleMotion() }
            } else {
                render()
            }
        }
        pendingIdle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + pause, execute: work)
    }
}
