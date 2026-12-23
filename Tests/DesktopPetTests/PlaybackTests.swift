import SpriteKit
import Testing

@testable import DesktopPet
@testable import PetCore

private typealias Step = (time: Double, animation: PetCommand.Animation)

/// Настоящая оболочка на условных часах: рендер, отложенные вызовы и длинные кадры клипов.
@MainActor
private final class LiveShell {
    let controller: PetController
    var ballX: Double? { scene.ball.map { Double($0.node.position.x) } }
    private(set) var history: [Step] = []
    private let renderer: SKRenderer
    private let scene: OverlayScene
    private let clock: Clock
    private var pending: (due: Double, work: DispatchWorkItem)?
    private var index = 0

    private final class Clock {
        var time: Double
        var works: [(due: Double, work: DispatchWorkItem)] = []
        init(_ time: Double) { self.time = time }
    }

    init(seed: UInt64, at time: Double) throws {
        _ = NSApplication.shared
        renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
        scene = OverlayScene(pet: try PetSprite())
        scene.size = CGSize(width: Playback.width, height: 896)
        scene.playArea = scene.frame
        renderer.scene = scene
        let clock = Clock(time)
        self.clock = clock
        controller = PetController(
            pet: scene.pet,
            schedule: { delay, work in clock.works.append((clock.time + delay, work)) },
            now: { .init(total: clock.time, awake: clock.time) })
        scene.controller = controller
        controller.rng = SeededRandom(seed: seed)
        controller.userIdle = { 0 }
        controller.keyDownCount = { 0 }
        controller.place(in: scene.playArea)
        controller.onBehaviorChange = { [weak self] behavior in
            guard let self, history.last?.animation != behavior.animation else { return }
            history.append((clock.time, behavior.animation))
            index = 0
            pending = nil
        }
    }

    func run(for seconds: Double, until done: (PetSimulation) -> Bool = { _ in false }) {
        let end = clock.time + seconds
        while clock.time < end, !done(controller.simulation) {
            clock.time += 1.0 / 60
            let due = clock.works.filter { $0.due <= clock.time }
            clock.works.removeAll { $0.due <= clock.time }
            for item in due { item.work.perform() }
            holdFrame()
            renderer.update(atTime: 1 + clock.time)
        }
    }

    /// Кадры от 500 мс спрайт отмеряет через Dispatch, минуя условные часы.
    private func holdFrame() {
        let pet = scene.pet
        if let pending, pending.due <= clock.time {
            self.pending = nil
            index += 1
            pending.work.perform()
            pending.work.cancel()
        }
        if pet.pendingFrame == nil { pet.resumeTimedClip() }
        guard let work = pet.pendingFrame, pending?.work !== work,
            let clip = pet.manifest.clip(
                for: controller.simulation.behavior(localHour: 12).animation)
        else { return }
        let ms = clip.frames[index % clip.frames.count].ms
        pending = (clock.time + Double(ms) / 1000, work)
    }
}

private let activities: [BehaviorSnapshot.Candidate] = [
    .walk, .settle, .zoomies, .hide, .ball(.lazy), .ball(.classic), .ball(.kitten),
    .sage(.contemplate),
]

@MainActor
@Test(arguments: activities)
func playbackKeepsTheTimingOfTheRealShell(activity: BehaviorSnapshot.Candidate) throws {
    let shell = try LiveShell(seed: 1, at: 0)
    shell.controller.start(walkingTo: nil)
    shell.controller.startActivity(activity)
    // Иначе два сидящих кота тоже совпали бы.
    try #require(
        shell.controller.simulation.behavior(localHour: 12).lastDecision == .manual(activity))
    shell.run(for: 300) { $0.behavior(localHour: 12).animation == .pose(.sit) }

    var playback = Playback(manifest: try PetSprite().manifest, seed: 1)
    playback.send(.start(walkingTo: nil))
    playback.send(.manualActivity(activity))
    playback.run(for: 300) { $0.behavior(localHour: 12).animation == .pose(.sit) }

    try expectSameSteps(shell.history, playback.history.map { ($0.time, $0.animation) })
    #expect(playback.history.last?.animation == .pose(.sit))
    guard case .ball = activity else { return }
    // От места мячика зависит, в какую сторону пойдёт следующая игра.
    let real = try #require(shell.ballX)
    let played = try #require(playback.ball.x)
    #expect(abs(real - played) < 20, "\(real) и \(played)")
}

@MainActor
@Test func playbackBallKeepsUpWithTheClockBetweenEvents() throws {
    var playback = Playback(manifest: try PetSprite().manifest, seed: 1)
    playback.send(.start(walkingTo: nil))
    playback.send(.manualActivity(.ball(.classic)))
    playback.run(for: 60) { $0.behavior(localHour: 12).animation == .idleClip("smackBall") }
    let hit = playback.ball
    guard case .moving = hit else {
        Issue.record("После удара мячик стоит: \(hit)")
        return
    }
    // Клип удара длится 0,46 с, до его конца событий нет.
    playback.run(for: 0.3)
    let rolling = playback.ball
    #expect(rolling != hit)
    playback.send(.status)
    #expect(playback.ball == rolling)
}

@MainActor
@Test func playbackServesLunchLikeTheRealShell() throws {
    // В 13:30 перерыв идёт при любом плане дня.
    let shell = try LiveShell(seed: 1, at: 5400)
    shell.controller.start(walkingTo: nil)
    shell.run(for: 60)
    var playback = Playback(manifest: try PetSprite().manifest, seed: 1, at: 5400)
    playback.send(.start(walkingTo: nil))
    playback.run(for: 60)
    try #require(playback.pet.isWaitingForLunch && playback.pet.sleep.needs.satiety < 1)

    shell.controller.feed()
    shell.run(for: 30) { !$0.isWaitingForLunch && $0.canFeed }
    playback.send(.feed)
    // Сытость растёт только после клипа еды.
    #expect(playback.pet.sleep.needs.satiety < 1)
    playback.run(for: 30) { !$0.isWaitingForLunch && $0.canFeed }

    try expectSameSteps(shell.history, playback.history.map { ($0.time, $0.animation) })
    #expect(playback.history.contains { $0.animation == .eat })
    #expect(playback.pet.sleep.needs.satiety == 1)
    #expect(shell.controller.simulation.sleep.needs.satiety == 1)
}

@MainActor
@Test func playbackLivesThroughADayAndRepeatsIt() throws {
    let manifest = try PetSprite().manifest
    func day(seed: UInt64) -> Playback {
        var playback = Playback(manifest: manifest, seed: seed)
        playback.send(.start(walkingTo: nil))
        // До 03:00 Сенека уже точно лёг, к следующему полудню точно встал.
        playback.run(for: 15 * 3600)
        #expect(playback.pet.sleep.isSleeping)
        playback.run(for: 9 * 3600)
        #expect(!playback.pet.sleep.isSleeping)
        return playback
    }
    let first = day(seed: 1)
    let again = day(seed: 1)
    #expect(first.time == 86400 && first.history.count > 1000)
    #expect(first.history.map(\.time) == again.history.map(\.time))
    #expect(first.history.map(\.animation) == again.history.map(\.animation))
    #expect(first.history.map(\.animation) != day(seed: 2).history.map(\.animation))
}

private func expectSameSteps(_ real: [Step], _ played: [Step]) throws {
    try #require(real.map(\.animation) == played.map(\.animation))
    for ((real, nextReal), (played, nextPlayed)) in zip(
        zip(real, real.dropFirst()), zip(played, played.dropFirst()))
    {
        let gap = (nextReal.time - real.time) - (nextPlayed.time - played.time)
        #expect(abs(gap) < 0.6, "\(real.animation)")
    }
    let end = try #require(real.last).time - (try #require(played.last)).time
    #expect(abs(end) < 1)
}
