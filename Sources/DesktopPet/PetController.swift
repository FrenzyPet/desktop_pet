import Foundation
import PetCore

@MainActor
final class PetController {
    private let pet: PetSprite
    private(set) var simulation: PetSimulation
    private let now: () -> TimeInterval
    private var lastEvent: TimeInterval?
    private var lastUpdate: TimeInterval?
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private var pendingTick: DispatchWorkItem?
    private var rng = SystemRandomNumberGenerator()

    private(set) var needsUpdate = false

    init(
        pet: PetSprite,
        schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        },
        now: @escaping () -> TimeInterval = {
            Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
        }
    ) {
        self.pet = pet
        self.schedule = schedule
        self.now = now
        simulation = PetSimulation(facesLeft: pet.xScale < 0)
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
        send(
            .place(
                facingLeft: range(nose, tail), facingRight: range(tail, nose),
                vertical: floor...ceiling, center: visible.midX))
    }

    func start(walkingTo target: Double?) {
        send(.start(walkingTo: target))
    }

    func pickUp(at point: CGPoint) {
        send(.pickUp(x: point.x, y: point.y))
    }

    func drag(to point: CGPoint) {
        send(.drag(x: point.x, y: point.y))
    }

    func release() {
        send(.release)
    }

    func suspend() {
        send(.suspend)
    }

    func resume() {
        send(.resume)
    }

    func update(at time: TimeInterval) {
        guard needsUpdate, time.isFinite else { return }
        // Первый кадр после паузы задаёт начало отсчёта.
        guard let lastUpdate else {
            self.lastUpdate = time
            return
        }
        guard time > lastUpdate else { return }
        self.lastUpdate = time
        send(.frame(delta: time - lastUpdate))
    }

    private func send(_ event: WorldEvent) {
        let time = now()
        let elapsed = time - (lastEvent ?? time)
        if time.isFinite && elapsed >= 0 { lastEvent = time }
        for command in simulation.handle(event, elapsed: elapsed, using: &rng) {
            switch command {
            case .position(let x, let y, let facesLeft):
                if (pet.xScale < 0) != facesLeft { pet.xScale *= -1 }
                pet.position = CGPoint(x: x, y: y)
                pet.scene?.view?.isPaused = false
            case .play(let animation):
                play(animation)
            case .schedule(let tick):
                scheduleTicks(tick)
            }
        }
    }

    private func play(_ animation: PetCommand.Animation) {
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
    }

    private func play(_ clip: String, finishing animation: PetCommand.Animation? = nil) {
        do {
            if let animation {
                try pet.play(clip) { [weak self] in
                    self?.send(.animationFinished(animation))
                }
            } else {
                try pet.play(clip)
            }
        } catch {
            NSLog("Не удалось проиграть анимацию Сенеки: %@", String(describing: error))
        }
    }

    private func scheduleTicks(_ tick: PetCommand.Tick) {
        needsUpdate = false
        lastUpdate = nil
        pendingTick?.cancel()
        pendingTick = nil
        switch tick {
        case .frame:
            needsUpdate = true
        case .after(let delay):
            // SKAction.wait держал бы рендер включённым на всю паузу.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                pendingTick = nil
                send(.idlePauseFinished)
            }
            pendingTick = work
            schedule(delay, work)
        case .none:
            break
        }
    }
}
