/// Одна дуга от пола до пола. До толчка можно уточнить цель, в воздухе путь уже задан.
struct Pounce {
    let start: Double
    private let target, height: Double
    private var elapsed = 0.0

    init?(
        from x: Double, cursorX: Double, bounds: ClosedRange<Double>, roomAbove: Double,
        size: PetSize = .regular
    ) {
        guard cursorX.isFinite, roomAbove >= 24 else { return nil }
        start = x
        // Запас для вытянутой лапы измеряем в пикселях спрайта, дальность прыжка — в точках.
        let distance = min(240, abs(cursorX - x) - 28 * size.scale)
        guard distance >= 48 else { return nil }
        target =
            cursorX < x
            ? max(bounds.lowerBound, x - distance) : min(bounds.upperBound, x + distance)
        guard abs(target - x) >= 48 else { return nil }
        height = min(52, roomAbove)
    }

    mutating func advance(by seconds: Double) -> (x: Double, lift: Double, landed: Bool) {
        elapsed += seconds
        let t = min(1, elapsed / 0.48)
        return (start + (target - start) * t, 4 * height * t * (1 - t), t == 1)
    }
}
