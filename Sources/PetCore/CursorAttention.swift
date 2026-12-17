/// Короткая реакция в покое. Координаты в пикселях спрайта от переносицы,
/// время в секундах бодрствования Mac. Не меняет занятие и его таймер.
public struct CursorAttention {
    public struct Look: Hashable, Sendable {
        public let x, y, ear: Int

        public init(x: Int, y: Int, ear: Int) {
            self.x = x
            self.y = y
            self.ear = ear
        }
    }

    public private(set) var look: Look?
    private var relaxAt = 0.0
    private var lowerEarAt = 0.0
    private var listenAgainAt = 0.0
    private var nearby = false

    public init() {}

    public var nextChange: Double? {
        guard let look else { return nil }
        return look.ear == 0 ? relaxAt : min(lowerEarAt, relaxAt)
    }

    public mutating func reset() {
        look = nil
        nearby = false
    }

    /// Возвращает true, когда пора снять взгляд и отменить его таймер.
    public mutating func sync(after event: WorldEvent, in simulation: PetSimulation) -> Bool {
        switch event {
        case .place, .systemWake:
            reset()
        default:
            guard simulation.attentivePose == nil else { return false }
            // Во время короткой вставки Сенека помнит, что мышь осталась рядом.
            look = nil
            if simulation.restingPose == nil { nearby = false }
        }
        return true
    }

    public mutating func advance(to time: Double) {
        guard let look else { return }
        if time >= relaxAt {
            self.look = nil
        } else if time >= lowerEarAt && look.ear != 0 {
            self.look = Look(x: look.x, y: look.y, ear: 0)
        }
    }

    public mutating func move(x: Double, y: Double, at time: Double, canReact: Bool = true) {
        guard time.isFinite else { return }
        advance(to: time)
        let distance = x * x + y * y
        // Даже во время моргания замечаем, что мышь действительно ушла.
        if distance > 100 * 100 { nearby = false }
        guard canReact, distance <= 150 * 150 else { return }

        // Небольшая зона покоя и разные пороги входа и выхода убирают дрожание у границ.
        func direction(_ offset: Double, cross: Double, previous: Int) -> Int {
            let threshold = max(6, abs(cross) * 0.4)
            if offset > threshold { return 1 }
            if offset < -threshold { return -1 }
            return offset * Double(previous) > threshold * 0.7 ? previous : 0
        }
        let dx = direction(x, cross: y, previous: look?.x ?? 0)
        let dy = direction(y, cross: x, previous: look?.y ?? 0)
        var ear = look?.ear ?? 0
        // Поворачиваем одно ухо при приближении. Пока курсор рядом, ухо не дёргается.
        if distance <= 80 * 80, !nearby, abs(x) >= 16 {
            nearby = true
            if time >= listenAgainAt {
                ear = x < 0 ? -1 : 1
                lowerEarAt = time + 0.8
                listenAgainAt = time + 8
            }
        }
        look = Look(x: dx, y: dy, ear: ear)
        relaxAt = time + 1.4
    }
}
