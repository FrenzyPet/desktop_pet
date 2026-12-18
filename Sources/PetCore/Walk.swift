/// Путь вдоль пола. Расстояния и скорость — в одной системе координат с целью.
public struct Walk {
    static let speed = 48.0
    static let fetchSpeed = 120.0  // Тот же шаг, что у walk, но кадр fetch длится 50 мс вместо 125.
    static let runSpeed = 384.0
    let running: Bool
    public let facesLeft: Bool
    private let target: Double

    public init(from start: Double, to target: Double, running: Bool = false) {
        self.running = running
        facesLeft = target < start
        self.target = target
    }

    /// Границы для точки опоры могут измениться в пути, например при переносе Dock.
    public func advance(from x: Double, by seconds: Double, within bounds: ClosedRange<Double>)
        -> (x: Double, arrived: Bool)
    {
        // Тыгыдык заканчивается у края, даже если на ходу изменилась ширина экрана.
        let destination =
            running
            ? (facesLeft ? bounds.lowerBound : bounds.upperBound)
            : min(max(target, bounds.lowerBound), bounds.upperBound)
        return advance(from: x, by: seconds, toward: destination)
    }

    /// Цель за краем движется вместе с экраном при смене разрешения.
    func advance(
        from x: Double, by seconds: Double, toward destination: Double, speed: Double? = nil
    )
        -> (x: Double, arrived: Bool)
    {
        let pace = speed ?? (running ? Self.runSpeed : Self.speed)
        let step = pace * max(0, seconds)
        let next = facesLeft ? max(destination, x - step) : min(destination, x + step)
        return (next, next == destination)
    }
}
