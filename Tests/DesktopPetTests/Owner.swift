@testable import PetCore

/// Условный хозяин: до обеда, после него и вечером сидит за компьютером. Печатает, читает
/// и ненадолго отходит. На обед, ужин и ночь уходит совсем.
///
/// shortcut: курсор стоит на месте, пока хозяин не сменит занятие, поэтому охоты на него нет.
/// Понадобится проверить её частоту — добавить движение курсора рядом с котом.
struct Owner {
    private enum Activity { case typing, reading, away }

    private struct Stretch {
        let start: Double
        let activity: Activity
        let cursorX: Double
        /// Сколько клавиш нажато до начала отрезка.
        let keys: UInt32
    }

    private static let typingSpeed = 4.0

    fileprivate var rng: SeededRandom
    private var stretches: [Stretch] = []

    /// Время, как в `Playback`, считаем в секундах от полудня первого дня.
    init(seed: UInt64, days: Int) {
        rng = SeededRandom(seed: seed)
        // С полуночи первого дня. Бесконечный простой ядро не считает уходом хозяина.
        append(.away, at: -12 * 3600)
        for day in 0..<days {
            func hour(_ range: ClosedRange<Double>) -> Double {
                (Double(day * 24 - 12) + Double.random(in: range, using: &rng)) * 3600
            }
            work(from: hour(9.5...10.5), to: hour(13...13.5))
            work(from: hour(14...14.5), to: hour(18.5...19.5))
            work(from: hour(20.5...21.5), to: hour(22.5...24))
        }
    }

    private mutating func work(from start: Double, to end: Double) {
        var time = start
        while time < end {
            append(.reading, at: time)
            time += Double.random(in: 1...10, using: &rng) * 60
            let leaving = Double.random(in: 0..<1, using: &rng) < 0.15
            append(leaving ? .away : .typing, at: time)
            time += Double.random(in: leaving ? 3...20 : 1...10, using: &rng) * 60
        }
        stretches.removeAll { $0.start >= end }
        append(.away, at: end)
    }

    private mutating func append(_ activity: Activity, at time: Double) {
        // Второй уход подряд обнулил бы простой, и Сенека решил бы, что хозяин вернулся.
        if activity == .away, stretches.last?.activity == .away { return }
        stretches.append(
            Stretch(
                start: time, activity: activity,
                cursorX: Double.random(in: 0...Playback.width, using: &rng),
                keys: keyDownCount(at: time)))
    }

    private func stretch(at time: Double) -> Stretch? { stretches.last { $0.start <= time } }

    func isPresent(at time: Double) -> Bool { userIdle(at: time) == 0 }

    /// Ядру важны только пороги в 2 и 10 минут, поэтому за компьютером простоя нет совсем.
    func userIdle(at time: Double) -> Double {
        guard let now = stretch(at: time), now.activity == .away else { return 0 }
        return time - now.start
    }

    func keyDownCount(at time: Double) -> UInt32 {
        guard let now = stretch(at: time) else { return 0 }
        guard now.activity == .typing else { return now.keys }
        return now.keys + UInt32((time - now.start) * Self.typingSpeed)
    }

    func cursorX(at time: Double) -> Double? { stretch(at: time)?.cursorX }
}

extension Playback {
    /// Раз в минуту хозяин может отвлечься от дел на Сенеку.
    mutating func live(until end: Double) {
        while time < end {
            let seen = history.count
            run(for: min(60, end - time))
            guard owner?.isPresent(at: time) == true else { continue }
            if chance(0.5) { send(.applicationChanged) }
            if pet.isWaitingForLunch {
                if chance(0.2) { send(.feed) }
                continue
            }
            let asked = history[seen...].contains { $0.animation == .idleClip("request") }
            if asked, chance(0.5) {
                if pet.sleep.mood == .hungry { send(.feed) } else { stroke() }
            } else if chance(0.01) {
                stroke()
            }
        }
    }

    /// Гладим сериями, но не доводим до «хватит».
    private mutating func stroke() {
        for _ in 0..<Int.random(in: 1...4, using: &owner!.rng) {
            send(.pet)
            run(for: 10) { $0.canPet }
        }
    }

    private mutating func chance(_ probability: Double) -> Bool {
        Double.random(in: 0..<1, using: &owner!.rng) < probability
    }
}
