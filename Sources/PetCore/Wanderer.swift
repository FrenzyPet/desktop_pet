/// Временный выбор прогулок до появления Brain в M3.
struct Wanderer {
    private var remainingClips: Int?

    mutating func reset() {
        remainingClips = nil
    }

    /// Вызывается в конце каждой паузы в покое. Границы могли измениться за время ожидания.
    mutating func target(
        from x: Double, facingLeft left: ClosedRange<Double>,
        facingRight right: ClosedRange<Double>,
        using rng: inout some RandomNumberGenerator
    ) -> Double? {
        let remaining = remainingClips ?? Int.random(in: 15...30, using: &rng)
        guard remaining == 0 else {
            remainingClips = remaining - 1
            return nil
        }
        reset()

        // У края при повороте лапы могут сместиться, чтобы хвост остался на экране.
        // Отсчитываем от позиции после разворота хотя бы два цикла ходьбы.
        let leftStart = min(x, left.upperBound)
        let rightStart = max(x, right.lowerBound)
        let leftRoom = leftStart - left.lowerBound
        let rightRoom = right.upperBound - rightStart
        let minimum = 96.0
        guard max(leftRoom, rightRoom) >= minimum else { return nil }
        let goLeft = rightRoom < minimum || (leftRoom >= minimum && Bool.random(using: &rng))
        let room = goLeft ? leftRoom : rightRoom
        let distance = Double.random(in: minimum...min(room, 288), using: &rng)
        return goLeft ? leftStart - distance : rightStart + distance
    }
}
