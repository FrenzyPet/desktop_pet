/// Свободное падение из состояния покоя. Ось Y направлена вверх.
public struct Fall {
    private static let gravity = 1800.0
    private var speed = 0.0

    public init() {}

    public mutating func advance(from y: Double, by seconds: Double, floor: Double)
        -> (y: Double, landed: Bool)
    {
        let dt = max(0, seconds)
        let distance = speed * dt + Self.gravity * dt * dt / 2
        speed += Self.gravity * dt
        let next = max(floor, y - distance)
        return (next, next == floor)
    }
}
