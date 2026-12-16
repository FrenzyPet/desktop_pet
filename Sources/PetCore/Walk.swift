/// Путь вдоль пола. Расстояния и скорость — в одной системе координат с целью.
public struct Walk {
    private static let speed = 48.0
    public let facesLeft: Bool
    private let target: Double

    public init(from start: Double, to target: Double) {
        facesLeft = target < start
        self.target = target
    }

    /// Границы для точки опоры могут измениться в пути, например при переносе Dock.
    public func advance(from x: Double, by seconds: Double, within bounds: ClosedRange<Double>)
        -> (x: Double, arrived: Bool)
    {
        advance(
            from: x, by: seconds, toward: min(max(target, bounds.lowerBound), bounds.upperBound))
    }

    /// Цель за краем движется вместе с экраном при смене разрешения.
    func advance(from x: Double, by seconds: Double, toward destination: Double)
        -> (x: Double, arrived: Bool)
    {
        let step = Self.speed * max(0, seconds)
        let next = facesLeft ? max(destination, x - step) : min(destination, x + step)
        return (next, next == destination)
    }
}
