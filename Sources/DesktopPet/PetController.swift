import Foundation
import PetCore

@MainActor
final class PetController {
    private let pet: PetSprite
    private var motion: PetMotion
    private var displayed: PetMotion.Animation?
    private var lastUpdate: TimeInterval?
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private var pendingTick: DispatchWorkItem?
    private var isSuspended = false
    private var rng = SystemRandomNumberGenerator()

    private(set) var needsUpdate = false

    init(
        pet: PetSprite,
        schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    ) {
        self.pet = pet
        self.schedule = schedule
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
        isSuspended = true
        stopTicks()
    }

    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        scheduleTicks()
    }

    func update(at time: TimeInterval) {
        guard needsUpdate, time.isFinite else { return }
        // Первый кадр после паузы задаёт начало отсчёта.
        guard let lastUpdate else {
            self.lastUpdate = time
            return
        }
        guard time > lastUpdate else { return }
        motion.advance(by: time - lastUpdate)
        self.lastUpdate = time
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
        stopTicks()
        switch animation {
        case .pose(let pose):
            play(pose.rawValue)
        case .idleClip(let name):
            play(name, finishing: animation)
        case .transition(let from, let to):
            guard let clip = pet.manifest.transitions[from.rawValue]?[to.rawValue] else {
                NSLog("Нет перехода Сенеки из %@ в %@", from.rawValue, to.rawValue)
                return
            }
            play(clip, finishing: animation)
        }
        scheduleTicks()
    }

    private func play(_ clip: String, finishing animation: PetMotion.Animation? = nil) {
        do {
            if let animation {
                try pet.play(clip) { [weak self] in
                    self?.motion.animationFinished(animation)
                    self?.render()
                }
            } else {
                try pet.play(clip)
            }
        } catch {
            NSLog("Не удалось проиграть анимацию Сенеки: %@", String(describing: error))
        }
    }

    private func stopTicks() {
        needsUpdate = false
        lastUpdate = nil
        pendingTick?.cancel()
        pendingTick = nil
    }

    private func scheduleTicks() {
        guard !isSuspended else { return }
        switch motion.nextTick(using: &rng) {
        case .frame:
            needsUpdate = true
        case .after(let delay):
            // SKAction.wait держал бы рендер включённым на всю паузу.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                pendingTick = nil
                motion.idlePauseFinished(using: &rng)
                render()
            }
            pendingTick = work
            schedule(delay, work)
        case .none:
            break
        }
    }
}
