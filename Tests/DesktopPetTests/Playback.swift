import Foundation

@testable import DesktopPet
@testable import PetCore

/// SplitMix64: одно начальное значение всегда даёт один и тот же прогон.
struct SeededRandom: RandomNumberGenerator {
    var seed: UInt64

    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension AnimationManifest {
    func clip(for animation: PetCommand.Animation) -> Clip? {
        switch animation {
        case .pose(let pose): clips[pose.rawValue]
        case .idleClip(let name): clips[name]
        case .eat: clips["eat"]
        case .transition(let from, let to):
            transitions[from.rawValue]?[to.rawValue].flatMap { clips[$0] }
        }
    }
}

/// Проживает время за `PetController`: выполняет `play` и `schedule`, шлёт кадры движения
/// и двигает условные часы. Окно и рендер не нужны, поэтому сутки проходят за секунду.
/// Без `owner` хозяин всё время рядом, но ничего не делает, а курсора на экране нет.
/// Тогда Сенека не просит внимания и не подходит понаблюдать.
///
/// shortcut: конец тыгыдыка и начало моргания не подгоняем под текущий кадр, это доли секунды.
/// Высоту мячика не считаем, она нужна только для бросков хозяина.
struct Playback {
    typealias Step = (
        time: Double, animation: PetCommand.Animation, occupation: BehaviorSnapshot.Occupation
    )

    static let width = 1440.0
    private static let frame = 1.0 / 60

    private let manifest: AnimationManifest
    private(set) var pet: PetSimulation
    private(set) var time: Double
    private(set) var history: [Step] = []
    /// Сколько реплик прозвучало.
    private(set) var sayings = 0
    var owner: Owner?

    private var rng: SeededRandom
    private var lastEvent: Double
    private var clip: (end: Double, animation: PetCommand.Animation)?
    private var tick: (due: Double, event: WorldEvent)?
    private var autosave: Double

    /// Время считаем в секундах от полудня, как в `EventTime` для тестов.
    init(manifest: AnimationManifest, seed: UInt64, at time: Double = 0, owner: Owner? = nil) {
        self.manifest = manifest
        self.owner = owner
        self.time = time
        lastEvent = time
        autosave = time + 60
        rng = SeededRandom(seed: seed)
        // План дня берём из отдельной последовательности: в оболочке он тоже создаётся раньше,
        // чем тест успевает подменить случайность.
        var planning = SeededRandom(seed: ~seed)
        pet = PetSimulation(
            sayings: SayingCatalog.lines, at: Self.local(time), using: &planning)
        // Те же отступы, что считает PetController.place для обычного размера.
        send(
            .place(
                facingLeft: 48...(Self.width - 80), facingRight: 80...(Self.width - 48),
                vertical: 0...800, center: Self.width / 2,
                hiding: .init(left: -48, right: Self.width + 48)))
    }

    private static func local(_ time: Double) -> LocalTime {
        PetController.EventTime(total: time, awake: time).local
    }

    mutating func run(for seconds: Double, until done: (PetSimulation) -> Bool = { _ in false }) {
        let end = time + seconds
        while !done(pet) {
            let next = nextEvent
            guard next.due <= end else {
                time = end
                return
            }
            time = next.due
            switch next.event {
            case .animationFinished: clip = nil
            case .autosave: autosave += 60
            case .frame, .idlePauseFinished: tick = nil
            // Мячик докатился.
            case .status: toy = ball.x.map(Toy.resting) ?? .stashed
            default: break
            }
            send(next.event)
        }
    }

    private var nextEvent: (due: Double, event: WorldEvent) {
        var next: (due: Double, event: WorldEvent) = (autosave, .autosave)
        if let clip, clip.end < next.due {
            next = (clip.end, .animationFinished(clip.animation))
        }
        if let tick, tick.due < next.due { next = tick }
        if case .rolling(let roll) = toy, roll.stop < next.due { next = (roll.stop, .status) }
        return next
    }

    mutating func send(_ event: WorldEvent) {
        let elapsed = time - lastEvent
        lastEvent = time
        let commands = pet.handle(
            event, elapsed: elapsed, userIdle: owner?.userIdle(at: time) ?? 0,
            keyDownCount: owner?.keyDownCount(at: time) ?? 0, cursorX: owner?.cursorX(at: time),
            ball: ball, at: Self.local(time), using: &rng)
        // Команда ниже может сменить режим.
        if case .frame = event { tick = (time + Self.frame, event) }
        for command in commands {
            switch command {
            case .position(let x, _, let facesLeft):
                petX = x
                self.facesLeft = facesLeft
            case .bowl, .voice: break
            case .say: sayings += 1
            case .ball(let action): apply(action)
            case .play(let animation):
                history.append((time, animation, pet.behavior(localHour: 12).occupation))
                clip = nil
                if let next = manifest.clip(for: animation), !next.loop {
                    let ms = next.frames.reduce(0) { $0 + $1.ms }
                    clip = (time + Double(ms) / 1000, animation)
                }
            case .schedule(.none): tick = nil
            // Без этой миллисекунды остаток паузы в 1e-12 с остановил бы условные часы.
            case .schedule(.after(let delay)): tick = (time + delay + 0.001, .idlePauseFinished)
            // Первый кадр в оболочке только начинает отсчёт.
            case .schedule(.frame): tick = (time + 2 * Self.frame, .frame(delta: Self.frame))
            }
        }
    }

    // MARK: - Мячик

    /// Вместо физики SpriteKit мячик катится по полу и плавно тормозит.
    private struct Roll {
        static let friction = 0.75
        let start, x, speed: Double

        /// Ниже 14 точек в секунду `Ball.settleIfNeeded` считает мячик остановившимся.
        var stop: Double { start + max(0, log(abs(speed) / 14) / Self.friction) }

        func position(at time: Double) -> Double {
            let radius = PetSize.regular.ballRadius
            let distance = speed / Self.friction * (1 - exp(-Self.friction * (time - start)))
            return min(max(x + distance, radius), Playback.width - radius)
        }
    }

    private enum Toy {
        case stashed, carried
        case resting(x: Double)
        case rolling(Roll)
    }

    private var toy = Toy.stashed
    private var petX = 0.0
    private var facesLeft = false

    private var mouthX: Double { petX + (facesLeft ? -1 : 1) * PetSize.regular.ballReach }

    /// Считаем по часам, чтобы между событиями мячик не отставал.
    var ball: BallState {
        switch toy {
        case .stashed: return .stashed
        case .carried: return .moving(x: mouthX)
        case .resting(let x): return .resting(x: x)
        case .rolling(let roll):
            let x = roll.position(at: time)
            return time < roll.stop ? .moving(x: x) : .resting(x: x)
        }
    }

    private mutating func apply(_ action: PetCommand.Ball?) {
        switch action {
        case nil: toy = .stashed
        case .carry: toy = .carried
        case .drop: toy = .resting(x: mouthX)
        case .place(let x): toy = .resting(x: x)
        case .hit(let dx, _):
            guard let x = ball.x else { return }
            toy = .rolling(Roll(start: time, x: x, speed: dx))
        }
    }
}
