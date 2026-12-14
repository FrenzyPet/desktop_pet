/// Стартовые настройки Сенеки. Паузы между самими вставками задаёт IdleRoutine.
struct Temperament {
    var clipsBeforeWalk = 5...8
    var loafDuration = 12.0...30.0
    var walkWeight = 1.0
    var settleWeight = 1.2
    var variation = 0.6
}

struct Brain {
    enum Recent {
        case meal, settled
    }

    let temperament: Temperament
    private var remainingClips: Int?
    private var recent: Recent?

    init(temperament: Temperament = Temperament()) {
        self.temperament = temperament
    }

    /// Начинаем паузу заново, сохраняя память о еде или отдыхе.
    mutating func reset() {
        remainingClips = nil
    }

    mutating func reset(after event: Recent?) {
        reset()
        recent = event
    }

    /// Обе прогулки заканчиваются на новом месте. Уставший и недавно поевший
    /// Сенека чаще подбирает лапы, а скучающий охотнее остаётся сидеть.
    func scores(needs: Needs, mood: Mood, localHour: Int) -> (walk: Double, settle: Double) {
        let night = localHour >= 23 || localHour < 9
        let walk = temperament.walkWeight + (mood == .bored ? 0.5 : 0)
        var settle = temperament.settleWeight + (1 - needs.energy) * 0.6
        if night { settle += 0.35 }
        if recent == .meal { settle += 0.5 }
        if recent == .settled { settle -= 0.7 }
        return (walk, settle)
    }

    mutating func choose(
        from x: Double, facingLeft left: ClosedRange<Double>,
        facingRight right: ClosedRange<Double>,
        needs: Needs, mood: Mood, localHour: Int, using rng: inout some RandomNumberGenerator
    ) -> (target: Double, loafFor: Double?)? {
        let remaining = remainingClips ?? Int.random(in: temperament.clipsBeforeWalk, using: &rng)
        guard remaining == 0 else {
            remainingClips = remaining - 1
            return nil
        }
        // Если тесно, отсчитываем паузу заново, но помним событие до следующей прогулки.
        reset()
        guard let target = destination(from: x, left: left, right: right, using: &rng) else {
            return nil
        }
        let scores = scores(needs: needs, mood: mood, localHour: localHour)
        recent = nil
        let variation = Double.random(
            in: -temperament.variation...temperament.variation, using: &rng)
        let settle = scores.settle + variation > scores.walk
        return (target, settle ? Double.random(in: temperament.loafDuration, using: &rng) : nil)
    }

    private func destination(
        from x: Double, left: ClosedRange<Double>, right: ClosedRange<Double>,
        using rng: inout some RandomNumberGenerator
    ) -> Double? {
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
