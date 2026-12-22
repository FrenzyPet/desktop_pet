import SpriteKit
import Testing

@testable import DesktopPet
@testable import PetCore

@Test func localCatalogHasEnoughLinesForEverySituation() {
    let lines = SayingCatalog.lines
    #expect(Set(lines.map(\.text)).count == lines.count)
    let stock = Dictionary(grouping: lines) { line in
        [
            line.occupation.rawValue, line.event?.rawValue, line.mood.map { "\($0)" },
            line.period?.rawValue,
        ].compactMap { $0 }.joined(separator: ".")
    }.mapValues(\.count)
    // 27 занятий и событий, для покоя ещё шесть настроений и четыре периода дня.
    #expect(stock.count == 37)
    let frequent: Set = [
        "stroll", "sleep", "waking", "lunch", "petting", "sage.contemplate", "sage.greeting",
    ]
    #expect(frequent.isSubset(of: stock.keys))
    for (situation, count) in stock {
        #expect(count >= (frequent.contains(situation) ? 4 : 3), "\(situation)")
    }
}

@MainActor
@Test func speechFollowsTheCatAtBothEdgesWithoutInterceptingClicks() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 350, height: 220)
    let area = scene.frame.insetBy(dx: 30, dy: 10)
    for line in SayingCatalog.lines {
        let bubble = SpeechBubble(line.text)
        scene.addChild(bubble.node)
        for left in [true, false] {
            pet.xScale = left ? -2 : 2
            pet.position = CGPoint(x: left ? area.minX + 48 : area.maxX - 48, y: area.minY)
            bubble.follow(pet, in: area)
            let bounds = bubble.node.calculateAccumulatedFrame()
            #expect(!bubble.node.isHidden)
            #expect(area.contains(bounds) && !pet.frame.intersects(bounds))
            #expect(!scene.hitsPet(at: bubble.node.position))
        }
        bubble.follow(pet, in: area.insetBy(dx: (area.width - bubble.node.size.width) / 2, dy: 0))
        #expect(bubble.node.isHidden)
        bubble.node.removeFromParent()
    }
}

@MainActor
@Test func manualSpeechExpiresIndependentlyOfIdleTicksAndClearsOnSuspend() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 480, height: 240)
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: scene.pet, schedule: { _, tick in ticks.append(tick) },
        now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let initial = controller.currentBehavior()
    try #require(initial.canSay && ticks.count == 1)
    controller.showSaying()
    let first = try #require(controller.bubble)
    #expect(first.node.parent === scene && !first.node.hasActions())
    try #require(ticks.count == 2)
    controller.showSaying()
    #expect(first.node.parent == nil && ticks[1].isCancelled)
    ticks[1].perform()
    #expect(controller.bubble != nil && controller.currentBehavior() == initial)
    try #require(ticks.count == 3)
    ticks[2].perform()
    #expect(controller.bubble == nil && !ticks[0].isCancelled)
    controller.showSaying()
    controller.suspend()
    #expect(controller.bubble == nil && ticks.last?.isCancelled == true)
    #expect(!controller.currentBehavior().canSay)
    controller.resume()
    #expect(controller.bubble == nil)
}

@MainActor
@Test func spontaneousSpeechUsesTheCurrentSceneAndGoesAwayOnPickup() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 480, height: 240)
    var time = 0.0
    var reads = 0
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in },
        now: { .init(total: time, awake: time) })
    controller.userIdle = {
        reads += 1
        return 0
    }
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    time = 120
    controller.startActivity(.habit(.scratch))
    let bubble = try #require(controller.bubble)
    #expect(reads == 1 && bubble.node.parent === scene)
    controller.pickUp(at: scene.pet.position)
    #expect(controller.bubble == nil && bubble.node.parent == nil)
    controller.showSaying()
    #expect(!controller.simulation.canSay && controller.bubble == nil)
}

@MainActor
@Test func hungryStareClearsThePreviousBubbleAndDisablesManualSpeech() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 480, height: 240)
    let saved = PetState(
        sleep: SleepCycle(needs: Needs(satiety: 0.1)),
        savedAt: PetController.EventTime.noon().local.date)
    let store = PetStore(
        url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: scene.pet, session: .init(store: store, saved: saved),
        schedule: { _, tick in ticks.append(tick) }, now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let idle = try #require(ticks.last)
    controller.showSaying()
    try #require(controller.bubble != nil)
    idle.perform()
    let snapshot = controller.currentBehavior()
    try #require(snapshot.animation == .idleClip("hungry_stare"))
    #expect(!snapshot.canSay)
    #expect(controller.bubble == nil)
    controller.showSaying()
    #expect(controller.bubble == nil)
}

// Выбираем первое значение из диапазона, чтобы сработал даже редкий шанс пряток.
private struct FirstChoice: RandomNumberGenerator {
    func next() -> UInt64 { 1 }
}

private struct SpeakingScene {
    private var rng = FirstChoice()
    private(set) var pet: PetSimulation

    init(needs: Needs) {
        let noon = PetController.EventTime.noon().local
        let saved = PetState(sleep: SleepCycle(needs: needs), savedAt: noon.date)
        pet = PetSimulation(saved: saved, sayings: SayingCatalog.lines, at: noon, using: &rng)
        send(
            .place(
                facingLeft: 48...520, facingRight: 80...552, vertical: 0...400, center: 300,
                hiding: .init(left: -48, right: 648)))
        send(.start(walkingTo: nil))
    }

    @discardableResult
    mutating func send(
        _ event: WorldEvent, after seconds: Double = 0, idle: Double = 0, cursor: Double? = nil
    ) -> [String] {
        let time = LocalTime(date: pet.localTime.date.addingTimeInterval(seconds), zone: .gmt)
        return pet.handle(
            event, elapsed: seconds, userIdle: idle, cursorX: cursor, at: time, using: &rng
        ).compactMap {
            if case .say(let text) = $0 { return text }
            return nil
        }
    }
}

@Test func greetingUsesItsOwnLinesAndTheUsualSpeechPause() throws {
    var scene = SpeakingScene(needs: Needs())
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(.idleClip("blink")))
    // Уже рядом с курсором, можно поздороваться на месте.
    let lines = scene.send(.idlePauseFinished, after: 5, cursor: 396)
    let greeting = try #require(lines.first)
    #expect(SayingCatalog.lines.contains { $0.event == .greeting && $0.text == greeting })
    #expect(scene.pet.behavior(localHour: 12).animation == .idleClip("stretch"))
    #expect(scene.send(.animationFinished(.idleClip("stretch")), after: 3).isEmpty)
    #expect(scene.pet.behavior(localHour: 12).animation == .idleClip("slowBlink"))
    scene.send(.animationFinished(.idleClip("slowBlink")), after: 3)
    scene.send(.idlePauseFinished, after: 600, idle: 600)
    scene.send(.animationFinished(scene.pet.behavior(localHour: 12).animation))
    #expect(scene.send(.idlePauseFinished, after: 5, cursor: 396).isEmpty)
    #expect(scene.pet.behavior(localHour: 12).animation == .idleClip("stretch"))
}

@Test func hungerAllowsSpeechOnlyOutsideTheSilentStare() throws {
    var scene = SpeakingScene(needs: Needs(satiety: 0.1))
    let automatic = scene.send(.idlePauseFinished, after: 120)
    let stare = PetCommand.Animation.idleClip("hungry_stare")
    try #require(scene.pet.behavior(localHour: 12).animation == stare)
    #expect(automatic.isEmpty)
    #expect(scene.send(.manualSaying).isEmpty)
    scene.send(.animationFinished(stare))
    #expect(scene.send(.idlePauseFinished).count == 1)
}

@Test(arguments: [BehaviorSnapshot.HidingReason.game, .solitude])
func hidingLinesMatchTheReasonForLeaving(reason: BehaviorSnapshot.HidingReason) throws {
    var scene = SpeakingScene(needs: Needs(mood: reason == .solitude ? 0.1 : 1))
    for _ in 0...Temperament().clipsBeforeWalk.upperBound {
        scene.send(.idlePauseFinished)
        let step = scene.pet.behavior(localHour: 12)
        if step.occupation == .hiding { break }
        scene.send(.animationFinished(step.animation))
    }
    try #require(scene.pet.behavior(localHour: 12).lastDecision == .hiding(reason))
    let automatic = scene.send(.animationFinished(.transition(from: .sit, to: .walk)), after: 120)
    let manual = scene.send(.manualSaying)
    let event: Saying.Event = reason == .game ? .game : .solitude
    let allowed = SayingCatalog.lines.filter { $0.occupation == .hiding && $0.event == event }
    let lines = Set(automatic + manual)
    #expect(lines.count == 2)
    #expect(lines.isSubset(of: allowed.map(\.text)))
}

@MainActor
@Test func typingDismissesSpeechAndPausesManualSayingsOnTheExistingTick() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 480, height: 240)
    var time = 0.0
    var count: UInt32 = 700
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: scene.pet, schedule: { _, tick in ticks.append(tick) },
        now: { .init(total: time, awake: time) })
    controller.keyDownCount = { count }
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    try #require(ticks.count == 1)
    controller.showSaying()
    try #require(controller.bubble != nil)
    time = 4
    count += 12
    ticks[0].perform()
    #expect(controller.currentBehavior().lastDecision == .typing)
    #expect(controller.bubble == nil && ticks[1].isCancelled)
    #expect(!controller.simulation.canSay)
    controller.showSaying()
    #expect(controller.bubble == nil)
}
