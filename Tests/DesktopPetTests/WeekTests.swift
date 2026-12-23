import Testing

@testable import DesktopPet
@testable import PetCore

/// Чем Сенека занимался с 06:00 до 06:00.
private struct Day {
    let walks, visits, requests, games, hides, sayings: Int
    /// Сценки рядом с хозяином: понаблюдал, встретил, устроился рядом с печатающим.
    let observations, greetings, company: Int
    /// Самый долгий отрезок бодрствования в секундах, когда Сенека сидел и только моргал.
    /// Отдых рядом с печатающим хозяином и ожидание обеда сюда не входят.
    let dullest: Double

    init(_ steps: ArraySlice<Playback.Step>, sayings: Int) {
        func count(_ matches: (Playback.Step) -> Bool) -> Int { steps.count(where: matches) }
        func starts(of occupation: BehaviorSnapshot.Occupation) -> Int {
            zip(steps, steps.dropFirst()).count {
                $0.occupation != occupation && $1.occupation == occupation
            }
        }
        walks = count { $0.occupation == .stroll && $0.animation == .pose(.walk) }
        visits = count { $0.occupation == .sage && $0.animation == .pose(.walk) }
        requests = count { $0.animation == .idleClip("request") || $0.animation.isLunchHint }
        observations = count { $0.animation == .idleClip("observe") }
        greetings = count { $0.occupation == .sage && $0.animation == .idleClip("stretch") }
        // Созерцание тоже начинается с укладывания, но без обычной буханки после него.
        company = zip(steps, steps.dropFirst()).count {
            $0.occupation == .sage && $0.animation == .transition(from: .sit, to: .loaf)
                && $1.animation == .pose(.loaf)
        }
        games = starts(of: .play)
        hides = starts(of: .hiding)
        self.sayings = sayings

        var longest = 0.0
        var idleSince: Double?
        for step in steps {
            if step.occupation == .idle {
                idleSince = idleSince ?? step.time
            } else if let start = idleSince {
                longest = max(longest, step.time - start)
                idleSince = nil
            }
        }
        dullest = longest
    }
}

/// Верхние границы не дают Сенеке навязываться, нижние — превратиться в мигающую картинку.
/// Голодный или отстранённый кот по замыслу не играет и не подходит, поэтому снизу
/// игры, прятки, подходы и просьбы считаем за неделю.
@Test(arguments: 1...4 as ClosedRange<UInt64>)
func weekWithOwnerIsNeitherPushyNorDull(seed: UInt64) async throws {
    let manifest = try await MainActor.run { try PetSprite().manifest }
    var playback = Playback(
        manifest: manifest, seed: seed, at: -6 * 3600, owner: Owner(seed: seed, days: 7))
    playback.send(.start(walkingTo: nil))
    var week: [Day] = []
    for number in 0..<7 {
        let steps = playback.history.count
        let sayings = playback.sayings
        playback.live(until: Double(number * 24 + 18) * 3600)
        let day = Day(playback.history[steps...], sayings: playback.sayings - sayings)
        week.append(day)
        #expect((150...500).contains(day.walks), "\(day)")
        #expect((12...35).contains(day.sayings), "\(day)")
        #expect(day.visits <= 50, "\(day)")
        #expect(day.requests <= 25, "\(day)")
        #expect(day.games <= 12, "\(day)")
        #expect(day.hides <= 12, "\(day)")
        #expect(day.dullest < 120, "\(day)")
    }
    func total(_ count: KeyPath<Day, Int>) -> Int { week.reduce(0) { $0 + $1[keyPath: count] } }
    // Сценки засчитываются и без движения, поэтому сами подходы проверяем отдельно.
    #expect(total(\.visits) >= 70)
    #expect(total(\.observations) >= 5)
    #expect(total(\.greetings) >= 3)
    #expect(total(\.company) >= 30)
    #expect(total(\.requests) >= 3)
    #expect(total(\.games) >= 5)
    #expect(total(\.hides) >= 7)
    // Число просьб и подходов зависит от дня, поэтому за навязчивостью следим ещё и по паузам.
    func shortestPause(_ matches: (Playback.Step) -> Bool) -> Double {
        let times = playback.history.filter(matches).map(\.time)
        return zip(times, times.dropFirst()).map { $1 - $0 }.min() ?? .infinity
    }
    #expect(shortestPause { $0.animation == .idleClip("request") } >= 20 * 60)
    #expect(shortestPause { $0.occupation == .sage && $0.animation == .pose(.walk) } >= 8 * 60)
}
