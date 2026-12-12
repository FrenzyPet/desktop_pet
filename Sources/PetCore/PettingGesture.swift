/// Движение по силуэту туда и обратно. Координаты в точках сцены, время в секундах.
public struct PettingGesture {
    private let startX, startY, startedAt: Double
    private var lastTime: Double
    private var dx = 0.0
    private var dy = 0.0

    public init(x: Double, y: Double, time: Double) {
        startX = x
        startY = y
        startedAt = time
        lastTime = time
    }

    public mutating func move(x: Double, y: Double, time: Double) -> Bool {
        let duration = time - startedAt
        guard (0...0.3).contains(time - lastTime), duration <= 1.2 else {
            self = Self(x: x, y: y, time: time)
            return false
        }
        lastTime = time
        let px = x - startX
        let py = y - startY
        // Проекция обратного движения на путь до самой дальней точки.
        // Поперечное движение и мелкая дрожь мыши не накапливают расстояние.
        let distance = (dx * dx + dy * dy).squareRoot()
        if distance >= 12, (dx - px) * dx + (dy - py) * dy >= 12 * distance {
            self = Self(x: x, y: y, time: time)
            return duration >= 0.12
        }
        if px * px + py * py > dx * dx + dy * dy {
            dx = px
            dy = py
        }
        return false
    }
}
