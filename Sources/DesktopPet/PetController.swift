import Foundation
import PetCore

@MainActor
final class PetController {
    private let pet: PetSprite
    private var idle = IdleRoutine()
    private var rng = SystemRandomNumberGenerator()
    private var floor = CGRect.zero
    private var bounds = 0.0...0.0
    private var walk: Walk?
    private var lastUpdate: TimeInterval?

    var isWalking: Bool { walk != nil }

    init(pet: PetSprite) {
        self.pet = pet
    }

    func place(in visible: CGRect) {
        let x = floor.isEmpty ? visible.midX : pet.position.x
        floor = visible
        // У отражённого спрайта длинный хвост оказывается справа от точки опоры.
        let left = pet.position.x - pet.frame.minX
        let right = pet.frame.maxX - pet.position.x
        if visible.width >= pet.frame.width {
            bounds = Double(visible.minX + left)...Double(visible.maxX - right)
        } else {
            bounds = Double(visible.midX)...Double(visible.midX)
        }
        pet.position = CGPoint(
            x: min(max(Double(x), bounds.lowerBound), bounds.upperBound), y: visible.minY)
    }

    func start(walkingTo target: Double?) {
        guard let target, target.isFinite, target != Double(pet.position.x) else {
            return scheduleIdleMotion()
        }
        let path = Walk(from: pet.position.x, to: target)
        pet.xScale = path.facesLeft ? -abs(pet.xScale) : abs(pet.xScale)
        place(in: floor)
        guard !path.advance(from: pet.position.x, by: 0, within: bounds).arrived else {
            return scheduleIdleMotion()
        }
        transition(from: "sit", to: "walk") { [weak self] in
            self?.walk = path
            self?.lastUpdate = nil
        }
    }

    func update(at time: TimeInterval) {
        guard let walk else { return }
        let step = walk.advance(
            from: pet.position.x, by: time - (lastUpdate ?? time), within: bounds)
        lastUpdate = time
        pet.position.x = step.x
        if step.arrived {
            self.walk = nil
            transition(from: "walk", to: "sit") { [weak self] in self?.scheduleIdleMotion() }
        }
    }

    private func transition(
        from: String, to: String, completion: @escaping @MainActor @Sendable () -> Void
    ) {
        guard let clip = pet.manifest.transitions[from]?[to] else {
            NSLog("Нет перехода Сенеки из %@ в %@", from, to)
            return
        }
        play(clip) { [weak self] in
            self?.play(to)
            completion()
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
        let step = idle.next(using: &rng)
        // SKAction.wait держал бы рендер включённым на всю паузу.
        DispatchQueue.main.asyncAfter(deadline: .now() + step.pause) { [weak self] in
            self?.play(step.clip) { [weak self] in self?.scheduleIdleMotion() }
        }
    }
}
