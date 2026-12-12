/// Координаты точки опоры и движение питомца. Ось Y направлена вверх.
public struct PetMotion {
    public enum Pose: String {
        case sit, walk, held, fall
    }

    public enum Animation: Equatable {
        case pose(Pose)
        case transition(from: Pose, to: Pose)
    }

    private enum State {
        case sitting
        case standingUp(Walk)
        case walking(Walk)
        case held(offsetX: Double, offsetY: Double)
        case falling(Fall)
        case sittingDown(from: Pose)
    }

    public private(set) var x = 0.0
    public private(set) var y = 0.0
    public private(set) var facesLeft: Bool
    private var state = State.sitting
    private var idle = IdleRoutine()
    private var wanderer: Wanderer?
    private var left = 0.0...0.0
    private var right = 0.0...0.0
    private var vertical = 0.0...0.0
    private var placed = false

    public init(facesLeft: Bool = false) {
        self.facesLeft = facesLeft
    }

    public var animation: Animation {
        switch state {
        case .sitting: .pose(.sit)
        case .standingUp: .transition(from: .sit, to: .walk)
        case .walking: .pose(.walk)
        case .held: .pose(.held)
        case .falling: .pose(.fall)
        case .sittingDown(let from): .transition(from: from, to: .sit)
        }
    }

    public var needsUpdate: Bool {
        switch state {
        case .walking, .falling: true
        default: false
        }
    }

    private var horizontal: ClosedRange<Double> { facesLeft ? left : right }

    /// Оболочка рассчитывает допустимые координаты лап для обоих направлений.
    public mutating func place(
        facingLeft: ClosedRange<Double>, facingRight: ClosedRange<Double>,
        vertical: ClosedRange<Double>, center: Double
    ) {
        left = facingLeft
        right = facingRight
        self.vertical = vertical
        if !placed {
            x = center
            placed = true
        }
        switch state {
        case .held, .falling: break
        default: y = vertical.lowerBound
        }
        clampPosition()
    }

    private mutating func clampPosition() {
        x = min(max(x, horizontal.lowerBound), horizontal.upperBound)
        y = min(max(y, vertical.lowerBound), vertical.upperBound)
    }

    public mutating func start(walkingTo target: Double?) {
        if let target {
            wanderer = nil
            walk(to: target)
        } else {
            wanderer = Wanderer()
        }
    }

    mutating func walk(to target: Double) {
        guard case .sitting = state, target.isFinite, target != x else { return }
        let path = Walk(from: x, to: target)
        facesLeft = path.facesLeft
        clampPosition()
        guard !path.advance(from: x, by: 0, within: horizontal).arrived else { return }
        state = .standingUp(path)
    }

    public mutating func pickUp(atX cursorX: Double, y cursorY: Double) {
        wanderer?.reset()
        state = .held(offsetX: cursorX - x, offsetY: cursorY - y)
    }

    public mutating func drag(toX cursorX: Double, y cursorY: Double) {
        guard case .held(let dx, let dy) = state else { return }
        x = cursorX - dx
        y = cursorY - dy
        clampPosition()
    }

    public mutating func release() {
        guard case .held = state else { return }
        state = y <= vertical.lowerBound ? .sittingDown(from: .fall) : .falling(Fall())
    }

    public mutating func advance(by seconds: Double) {
        switch state {
        case .walking(let walk):
            let step = walk.advance(from: x, by: seconds, within: horizontal)
            x = step.x
            if step.arrived { state = .sittingDown(from: .walk) }
        case .falling(var fall):
            let step = fall.advance(from: y, by: seconds, floor: vertical.lowerBound)
            y = step.y
            state = step.landed ? .sittingDown(from: .fall) : .falling(fall)
        default:
            break
        }
    }

    public mutating func transitionFinished(_ completed: Animation) {
        guard completed == animation else { return }
        switch state {
        case .standingUp(let walk): state = .walking(walk)
        case .sittingDown: state = .sitting
        default: break
        }
    }

    public func nextIdlePause(using rng: inout some RandomNumberGenerator) -> Double? {
        guard case .sitting = state else { return nil }
        return idle.pause(using: &rng)
    }

    /// Возвращает клип вставки, если поза осталась прежней. Иначе показываем animation.
    public mutating func idlePauseFinished(using rng: inout some RandomNumberGenerator) -> String? {
        guard case .sitting = state else { return nil }
        if let target = wanderer?.target(from: x, facingLeft: left, facingRight: right, using: &rng)
        {
            walk(to: target)
            return nil
        }
        return idle.nextClip()
    }
}
