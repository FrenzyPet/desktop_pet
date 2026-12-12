import Foundation
import PetCore

@MainActor
final class PetController {
    private enum Motion {
        case stationary
        case walking(Walk)
        case held(offset: CGPoint)
        case falling(Fall)
    }

    private let pet: PetSprite
    private var idle = IdleRoutine()
    private var pendingIdle: DispatchWorkItem?
    private var rng = SystemRandomNumberGenerator()
    private var floor = CGRect.zero
    private var bounds = 0.0...0.0
    private var motion = Motion.stationary
    private var lastUpdate: TimeInterval?

    var needsUpdate: Bool {
        switch motion {
        case .walking, .falling: true
        case .stationary, .held: false
        }
    }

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
        let y =
            switch motion {
            case .held, .falling: pet.position.y
            case .stationary, .walking: visible.minY
            }
        move(to: CGPoint(x: x, y: y))
    }

    private func move(to point: CGPoint) {
        pet.position = CGPoint(
            x: min(max(Double(point.x), bounds.lowerBound), bounds.upperBound),
            y: max(floor.minY, min(point.y, floor.maxY - pet.frame.height)))
    }

    func pickUp(at point: CGPoint) {
        pendingIdle?.cancel()
        motion = .held(offset: CGPoint(x: point.x - pet.position.x, y: point.y - pet.position.y))
        play("held")
    }

    func drag(to point: CGPoint) {
        guard case .held(let offset) = motion else { return }
        move(to: CGPoint(x: point.x - offset.x, y: point.y - offset.y))
        pet.scene?.view?.isPaused = false
    }

    func release() {
        guard case .held = motion else { return }
        if pet.position.y <= floor.minY {
            land()
        } else {
            motion = .falling(Fall())
            lastUpdate = nil
            play("fall")
        }
    }

    private func land() {
        motion = .stationary
        transition(from: "fall", to: "sit") { [weak self] in self?.scheduleIdleMotion() }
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
            self?.motion = .walking(path)
            self?.lastUpdate = nil
        }
    }

    func update(at time: TimeInterval) {
        let dt = time - (lastUpdate ?? time)
        lastUpdate = time
        switch motion {
        case .walking(let walk):
            let step = walk.advance(from: pet.position.x, by: dt, within: bounds)
            pet.position.x = step.x
            if step.arrived {
                motion = .stationary
                transition(from: "walk", to: "sit") { [weak self] in self?.scheduleIdleMotion() }
            }
        case .falling(var fall):
            let step = fall.advance(from: pet.position.y, by: dt, floor: floor.minY)
            pet.position.y = step.y
            motion = .falling(fall)
            if step.landed { land() }
        case .stationary, .held:
            break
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
        let work = DispatchWorkItem { [weak self] in
            self?.play(step.clip) { [weak self] in self?.scheduleIdleMotion() }
        }
        pendingIdle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + step.pause, execute: work)
    }
}
