/// Характер Сенеки. Паузы между самими вставками задаёт IdleRoutine.
struct Temperament {
    var clipsBeforeWalk = 5...8
    var loafDuration = 12.0...30.0
    var walkWeight = 1.0
    var settleWeight = 1.3
    var boredomBonus = 0.5
    var fatigueWeight = 0.6
    var nightBonus = 0.35
    var mealBonus = 0.5
    var recentLoafPenalty = 0.7
    var variation = 0.6

    var activeHours = 9..<23
    var extraWalkEnergy = 0.8
    var extraWalkChance = 0.08
    var habitChance = 0.3
    var habitBreak = 2.0 * 60
    var zoomiesChance = 0.04
    var zoomiesBreak = 30.0 * 60
    var lunchPatience = 5.0 * 60
    var lunchHintInterval = (20.0 * 60)...(30.0 * 60)
    var lunchHintWindow = 15.0  // На сценку с миской и ответ хозяина.
    var ownerAwayAfter = 2.0 * 60
    var hidingDuration = (2.0 * 60)...(4.0 * 60)
    var hidingBreak = 20.0 * 60
    var repeatPettingWindow = 3.0 * 60
    var gameChance = 0.015
    var solitudeChance = 0.04
    var firstPeek = 4.0...7.0
    var peekInterval = 22.0...38.0
    var peekWindow = 15.0  // До 14 секунд, если подвести курсор в самом конце взгляда.
    var peekRadius = 48.0  // В пикселях спрайта от края на высоте морды.

    func allowsExtraWalk(energy: Double, mood: Mood, localHour: Int) -> Bool {
        guard activeHours.contains(localHour), energy >= extraWalkEnergy else { return false }
        switch mood {
        case .serene, .content, .bored: return true
        case .hungry, .sleepy, .aloof: return false
        }
    }
}

struct Brain {
    enum Recent {
        case meal, settled
    }

    let temperament: Temperament
    private(set) var lastDecision: BehaviorSnapshot.Decision?
    private var remainingClips: Int?
    private var recent: Recent?
    private var mayContinueWalk = false
    private var lastHabit: BehaviorSnapshot.Habit?
    private var habitCooldown: Double
    private var zoomiesCooldown = 0.0
    private var hidingCooldown = 0.0
    private var pettingWarning = 0.0

    init(temperament: Temperament = Temperament()) {
        self.temperament = temperament
        habitCooldown = temperament.habitBreak
    }

    /// Начинаем паузу заново, сохраняя память о еде или отдыхе.
    mutating func reset() {
        remainingClips = nil
        mayContinueWalk = false
    }

    mutating func reset(after event: Recent?) {
        reset()
        recent = event
    }

    mutating func advance(by seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        hidingCooldown = max(0, hidingCooldown - seconds)
        habitCooldown = max(0, habitCooldown - seconds)
        zoomiesCooldown = max(0, zoomiesCooldown - seconds)
        pettingWarning = max(0, pettingWarning - seconds)
    }

    mutating func warnAboutPetting() -> Bool {
        let repeated = pettingWarning > 0
        pettingWarning = temperament.repeatPettingWindow
        return repeated
    }

    /// После пробуждения не повторяем только что показанные жесты.
    mutating func wokeUp() {
        lastHabit = .wash
        habitCooldown = temperament.habitBreak
    }

    /// После полной паузы можно пропустить прогулку ради одного занятия.
    func daytimeChoice(
        needs: Needs, mood: Mood, localHour: Int, space: WalkSpace?, untilPhaseChange: Double,
        using rng: inout some RandomNumberGenerator
    ) -> BehaviorSnapshot.Candidate? {
        guard remainingClips == 0, habitCooldown == 0, untilPhaseChange >= 5,
            temperament.activeHours.contains(localHour), mood != .aloof, mood != .hungry
        else { return nil }
        if zoomiesCooldown == 0, recent != .meal, let space, space.canRunAcross,
            untilPhaseChange >= space.runDistance / Walk.runSpeed + 3,
            temperament.allowsExtraWalk(energy: needs.energy, mood: mood, localHour: localHour),
            Double.random(in: 0..<1, using: &rng) < temperament.zoomiesChance
        {
            return .zoomies
        }
        guard Double.random(in: 0..<1, using: &rng) < temperament.habitChance else { return nil }
        let choices = BehaviorSnapshot.Habit.allCases.filter { $0 != lastHabit }
        return choices.randomElement(using: &rng).map { .habit($0) }
    }

    mutating func beginDaytimeActivity(_ choice: BehaviorSnapshot.Candidate, manual: Bool) {
        // Сохраняем влияние еды или буханки на следующую прогулку.
        reset()
        lastDecision = manual ? .manual(choice) : .spontaneous(choice)
        habitCooldown = temperament.habitBreak
        if case .habit(let gesture) = choice { lastHabit = gesture }
        if choice == .zoomies { zoomiesCooldown = temperament.zoomiesBreak }
    }

    /// Один шанс вместо очередной прогулки, только после полной паузы.
    func hidingReason(
        needs: Needs, mood: Mood, localHour: Int, using rng: inout some RandomNumberGenerator
    ) -> BehaviorSnapshot.HidingReason? {
        guard remainingClips == 0, recent != .meal, hidingCooldown == 0,
            temperament.activeHours.contains(localHour),
            needs.satiety > Mood.hungryThreshold, needs.energy > Mood.sleepyThreshold
        else { return nil }
        switch mood {
        case .aloof:
            return Double.random(in: 0..<1, using: &rng) < temperament.solitudeChance
                ? .solitude : nil
        case .serene, .content, .bored:
            return Double.random(in: 0..<1, using: &rng) < temperament.gameChance ? .game : nil
        case .hungry, .sleepy: return nil
        }
    }

    mutating func hide(
        reason: BehaviorSnapshot.HidingReason?, using rng: inout some RandomNumberGenerator
    ) -> Hiding {
        reset(after: nil)
        lastDecision = reason.map(BehaviorSnapshot.Decision.hiding) ?? .manual(.hide)
        pettingWarning = 0
        hidingCooldown = temperament.hidingBreak
        let seconds = Double.random(in: temperament.hidingDuration, using: &rng)
        return Hiding(seconds: seconds, reason: reason, temperament: temperament, using: &rng)
    }

    /// Обе прогулки заканчиваются на новом месте. Уставший и недавно поевший
    /// Сенека чаще подбирает лапы, а скучающий охотнее остаётся сидеть.
    func scores(needs: Needs, mood: Mood, localHour: Int) -> BehaviorSnapshot.Scores {
        let walk = temperament.walkWeight + (mood == .bored ? temperament.boredomBonus : 0)
        var settle = temperament.settleWeight + (1 - needs.energy) * temperament.fatigueWeight
        if !temperament.activeHours.contains(localHour) { settle += temperament.nightBonus }
        if recent == .meal { settle += temperament.mealBonus }
        if recent == .settled { settle -= temperament.recentLoafPenalty }
        return .init(walk: walk, settle: settle)
    }

    mutating func choose(
        from x: Double, facingLeft left: ClosedRange<Double>,
        facingRight right: ClosedRange<Double>,
        needs: Needs, mood: Mood, localHour: Int, using rng: inout some RandomNumberGenerator
    ) -> (target: Double, loafFor: Double?)? {
        // Только в первую паузу после посадки. К этому моменту могли измениться час и настроение.
        let extraWalk =
            mayContinueWalk
            && temperament.allowsExtraWalk(energy: needs.energy, mood: mood, localHour: localHour)
            && Double.random(in: 0..<1, using: &rng) < temperament.extraWalkChance
        mayContinueWalk = false
        if !extraWalk {
            let remaining =
                remainingClips ?? Int.random(in: temperament.clipsBeforeWalk, using: &rng)
            guard remaining == 0 else {
                remainingClips = remaining - 1
                return nil
            }
        }
        // Если тесно, отсчитываем паузу заново, но помним событие до следующей прогулки.
        remainingClips = nil
        guard let space = WalkSpace(from: x, left: left, right: right) else {
            return nil
        }
        let target = space.destination(using: &rng)
        let scores = scores(needs: needs, mood: mood, localHour: localHour)
        recent = nil
        let variation = Double.random(
            in: -temperament.variation...temperament.variation, using: &rng)
        let settle = scores.settle + variation > scores.walk
        lastDecision = .automatic(settle ? .settle : .walk, scores: scores, variation: variation)
        // Любое прерывание до посадки отменит возможность продолжить прогулку через reset().
        mayContinueWalk = !extraWalk && !settle
        return (target, settle ? Double.random(in: temperament.loafDuration, using: &rng) : nil)
    }

    mutating func manualWalk(
        _ candidate: BehaviorSnapshot.Candidate, in space: WalkSpace,
        using rng: inout some RandomNumberGenerator
    ) -> (target: Double, loafFor: Double?) {
        reset(after: nil)
        lastDecision = .manual(candidate)
        let target = space.destination(using: &rng)
        let loaf =
            candidate == .settle ? Double.random(in: temperament.loafDuration, using: &rng) : nil
        return (target, loaf)
    }
}

/// Одни и те же границы для доступности кнопок и выбора цели.
struct WalkSpace {
    private let leftStart, rightStart, leftRoom, rightRoom: Double
    private let minimum = 96.0

    var runDistance: Double { max(leftRoom, rightRoom) }
    var runTarget: Double? {
        guard runDistance >= 288 else { return nil }
        return leftRoom > rightRoom ? leftStart - leftRoom : rightStart + rightRoom
    }

    // Сам бежит только из крайней четверти экрана. В отладке можно начать и из центра.
    var canRunAcross: Bool { runTarget != nil && runDistance >= 3 * min(leftRoom, rightRoom) }

    init?(from x: Double, left: ClosedRange<Double>, right: ClosedRange<Double>) {
        // У края при повороте лапы могут сместиться, чтобы хвост остался на экране.
        // Отсчитываем от позиции после разворота хотя бы два цикла ходьбы.
        leftStart = min(x, left.upperBound)
        rightStart = max(x, right.lowerBound)
        leftRoom = leftStart - left.lowerBound
        rightRoom = right.upperBound - rightStart
        guard max(leftRoom, rightRoom) >= minimum else { return nil }
    }

    func destination(using rng: inout some RandomNumberGenerator) -> Double {
        let goLeft = rightRoom < minimum || (leftRoom >= minimum && Bool.random(using: &rng))
        let room = goLeft ? leftRoom : rightRoom
        let distance = Double.random(in: minimum...min(room, 288), using: &rng)
        return goLeft ? leftStart - distance : rightStart + distance
    }
}
