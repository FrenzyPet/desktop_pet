/// Короткая реакция в покое. Координаты в пикселях спрайта от переносицы,
/// время в секундах бодрствования Mac.
public struct CursorAttention {
    /// Курсор ускользнул со стороны повёрнутого уха или пролетел через мордочку.
    public enum Dart: Sendable { case away, across }

    public struct Look: Hashable, Sendable {
        public let x, y, ear: Int

        public init(x: Int, y: Int, ear: Int) {
            self.x = x
            self.y = y
            self.ear = ear
        }

        /// Игрушку не теряем из виду даже на другом конце экрана.
        public static func followingBall(x: Double, y: Double, previous: Look?) -> Look {
            let dx = direction(x, cross: y, previous: previous?.x ?? 0)
            let dy = direction(y, cross: x, previous: previous?.y ?? 0)
            return Look(x: dx, y: dy, ear: dx)
        }

        // Небольшая зона покоя и разные пороги входа и выхода убирают дрожание у границ.
        fileprivate static func direction(_ offset: Double, cross: Double, previous: Int) -> Int {
            let threshold = max(6, abs(cross) * 0.4)
            if offset > threshold { return 1 }
            if offset < -threshold { return -1 }
            return offset * Double(previous) > threshold * 0.7 ? previous : 0
        }
    }

    public private(set) var look: Look?
    private var relaxAt = 0.0
    private var lowerEarAt = 0.0
    private var listenAgainAt = 0.0
    private var nearby = false
    private var approach: (x: Double, time: Double)?

    public init() {}

    public var nextChange: Double? {
        guard let look else { return nil }
        return look.ear == 0 ? relaxAt : min(lowerEarAt, relaxAt)
    }

    public mutating func reset() {
        look = nil
        approach = nil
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
            approach = nil
            if simulation.restingPose == nil { nearby = false }
        }
        return true
    }

    public mutating func advance(to time: Double) {
        guard let look else { return }
        if time >= lowerEarAt { approach = nil }
        if time >= relaxAt {
            self.look = nil
        } else if time >= lowerEarAt && look.ear != 0 {
            self.look = Look(x: look.x, y: look.y, ear: 0)
        }
    }

    /// За один поворот уха замечаем только один резкий взмах.
    @discardableResult
    public mutating func move(
        x: Double, y: Double, at time: Double, canReact: Bool = true,
        canPounce: @autoclosure () -> Bool = true
    ) -> Dart? {
        guard time.isFinite else { return nil }
        advance(to: time)
        let distance = x * x + y * y
        // Даже во время моргания замечаем, что мышь действительно ушла.
        if distance > 100 * 100 { nearby = false }
        guard canReact, distance <= 150 * 150 else {
            approach = nil
            return nil
        }

        let dx = Look.direction(x, cross: y, previous: look?.x ?? 0)
        let dy = Look.direction(y, cross: x, previous: look?.y ?? 0)
        var ear = look?.ear ?? 0
        // Поворачиваем одно ухо при приближении. Пока курсор рядом, ухо не дёргается.
        if distance <= 80 * 80, !nearby, abs(x) >= 16 {
            nearby = true
            if time >= listenAgainAt {
                ear = x < 0 ? -1 : 1
                approach = (x, time)
                lowerEarAt = time + 0.8
                listenAgainAt = time + 8
            }
        }
        look = Look(x: dx, y: dy, ear: ear)
        relaxAt = time + 1.4
        guard let start = approach else { return nil }
        if abs(x) < abs(start.x) {
            approach = (x, time)
            return nil
        }
        // Проверяем место только при взмахе. Если тесно, следующая точка ещё может подойти.
        guard time > start.time, time - start.time <= 0.35, abs(y) <= 48,
            abs(x) >= 60, abs(x - start.x) >= 36, canPounce()
        else { return nil }
        approach = nil
        return ear == dx ? .away : .across
    }
}
