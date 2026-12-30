import AppKit
import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

enum LunchTapScenario: CaseIterable {
    case complete, silent, feed, mute, quiet, hide, sleep, pickUp
}

@MainActor
@Test(arguments: [false, true], LunchTapScenario.allCases)
func lunchTapMovesAndRingsOnlyWhileWaiting(left: Bool, scenario: LunchTapScenario) throws {
    _ = NSApplication.shared
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 128, height: 140))
    let pet = try PetSprite()
    if left { pet.xScale *= -1 }
    let scene = OverlayScene(pet: pet)
    scene.size = view.frame.size
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    var time = 5400.0
    let saved = PetState(
        sleep: SleepCycle(needs: Needs(satiety: 0.1)),
        savedAt: PetController.EventTime(total: time, awake: time).local.date,
        soundEnabled: scenario == .silent, bowlSoundEnabled: scenario != .silent)
    let store = PetStore(
        url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.url) }
    var timer: DispatchWorkItem?
    let controller = PetController(
        pet: pet, session: .init(store: store, saved: saved),
        schedule: { delay, work in if delay < 60 { timer = work } },
        now: { .init(total: time, awake: time) })
    let clink = TestSound()
    controller.clink = clink
    var reads = 0
    controller.userIdle = {
        reads += 1
        return 1
    }
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let bowl = try #require(scene.children.last as? SKSpriteNode)
    let rest = bowl.frame
    #expect(reads == 0)
    time += 300
    try #require(timer).perform()
    #expect(reads == 1)
    #expect(controller.currentBehavior().animation == .idleClip("bowlTap"))
    let frames = try #require(pet.manifest.clips["bowlTap"]?.frames)
    var hits: [Int] = []
    var elapsed = 0
    for frame in frames {
        let tick = try #require(pet.pendingFrame)
        let starts = clink.starts
        elapsed += frame.ms
        tick.perform()
        tick.cancel()
        if clink.starts != starts { hits.append(elapsed) }
        guard elapsed == 2280 else { continue }
        #expect(left ? bowl.frame.midX < rest.midX : bowl.frame.midX > rest.midX)
        #expect(scene.frame.contains(bowl.frame))
        #expect(clink.playing == (scenario != .silent))
        let pending = try #require(pet.pendingFrame)
        let offset = bowl.position.x - pet.position.x
        controller.resize(to: .small)
        #expect(bowl.position.x == pet.position.x + offset / 2)
        #expect(bowl.frame.minY == pet.frame.minY && bowl.frame.width == rest.width / 2)
        #expect(pet.pendingFrame === pending)
        controller.resize(to: .regular)
        switch scenario {
        case .complete, .silent: continue
        case .mute:
            controller.saveNow(bowlSoundEnabled: false)
            controller.saveNow(bowlSoundEnabled: true)
            #expect(!clink.playing)
            continue
        case .quiet:
            controller.setQuiet(.hour)
            #expect(!clink.playing)
            continue
        case .feed:
            controller.feed()
            #expect(bowl.frame == rest && bowl.hasActions())
            controller.resize(to: .small)
            #expect(bowl.hasActions() && bowl.frame.width == rest.width / 2)
            #expect(bowl.position.x == pet.position.x + (rest.midX - pet.position.x) / 2)
            #expect(controller.currentBehavior().animation == .eat && reads == 1)
        case .hide:
            controller.suspend()
            #expect(!clink.playing)
            controller.resume()
        case .sleep:
            controller.systemWillSleep()
            #expect(!clink.playing)
            controller.systemDidWake()
        case .pickUp:
            controller.pickUp(at: pet.position)
        }
        #expect(pending.isCancelled && pet.pendingFrame == nil)
        pending.perform()
        break
    }
    let expected = scenario == .complete ? [2280, 4630, 4870] : (scenario == .silent ? [] : [2280])
    #expect(hits == expected)
    #expect(!clink.playing && clink.starts == expected.count)
}

@MainActor
@Test func bundledClinkFitsBetweenQuickTaps() throws {
    let player = try PetSound("clink").makePlayer()
    #expect(player.duration > 0 && player.duration < 0.24)
}

enum MeowScenario: CaseIterable {
    case complete, mute, quiet, feed, hide, sleep, pickUp
}

@MainActor
@Test(arguments: MeowScenario.allCases, [false, true])
func meowCanBeInterruptedBeforeAndDuringSound(scenario: MeowScenario, started: Bool) throws {
    struct ChooseMeow: RandomNumberGenerator {
        func next() -> UInt64 { 1 }
    }

    _ = NSApplication.shared
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 128, height: 140))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = view.frame.size
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    var time = 5400.0
    let saved = PetState(
        sleep: SleepCycle(needs: Needs(satiety: 0.1)),
        savedAt: PetController.EventTime(total: time, awake: time).local.date,
        bowlSoundEnabled: true, meowEnabled: true)
    let store = PetStore(
        url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.url) }
    var timer: DispatchWorkItem?
    let controller = PetController(
        pet: pet, session: .init(store: store, saved: saved),
        schedule: { delay, work in if delay < 60 { timer = work } },
        now: { .init(total: time, awake: time) })
    let meow = TestSound()
    let clink = TestSound()
    let trill = TestSound()
    controller.foodTrill = trill
    controller.saveNow(trillsEnabled: true)
    controller.meow = meow
    controller.clink = clink
    controller.userIdle = { 1 }
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    controller.rng = ChooseMeow()
    time += 300
    try #require(timer).perform()
    try #require(controller.currentBehavior().animation == .idleClip("bowlMeow"))
    let frames = try #require(pet.manifest.clips["bowlMeow"]?.frames)
    let cue = try #require(frames.firstIndex { $0.soundCue == true })
    for (i, frame) in frames.enumerated() {
        let tick = try #require(pet.pendingFrame)
        if i == cue {
            pet.show(frame)
            controller.resize(to: .small)
        }
        if i == (started ? cue : cue - 1) {
            #expect(meow.playing == started)
            switch scenario {
            case .complete: break
            case .mute:
                controller.saveNow(meowEnabled: false)
                controller.saveNow(meowEnabled: true)
            case .quiet: controller.setQuiet(.hour)
            case .feed:
                controller.feed()
                #expect(!meow.playing && trill.playing)
            case .hide:
                controller.suspend()
                #expect(!meow.playing)
                controller.resume()
            case .sleep:
                controller.systemWillSleep()
                #expect(!meow.playing)
                controller.systemDidWake()
            case .pickUp: controller.pickUp(at: pet.position)
            }
            if scenario != .complete { #expect(!meow.playing) }
            if ![.complete, .mute, .quiet].contains(scenario) {
                #expect(tick.isCancelled && pet.pendingFrame == nil)
                tick.perform()
                break
            }
        }
        tick.perform()
        tick.cancel()
    }
    #expect(meow.starts == (started || scenario == .complete ? 1 : 0))
    #expect(!meow.playing && clink.starts == 0)
    #expect(trill.starts == (scenario == .feed ? 1 : 0))
}

@MainActor
@Test func everyBundledMeowFitsAfterGaze() throws {
    let meow = try #require(PetController(pet: PetSprite()).meow as? PetSound)
    var durations: [String: Double] = [:]
    for _ in 0..<100 {
        meow.prepare()
        let player = try #require(meow.player)
        durations[try #require(player.url).lastPathComponent] = player.duration
    }
    #expect(Set(durations.keys) == ["meow1.wav", "meow2.wav", "meow3.wav"])
    let frames = try #require(PetSprite().manifest.clips["bowlMeow"]?.frames)
    #expect(frames.allSatisfy { $0.bowlOffset == nil })
    #expect(frames.count { $0.soundCue == true } == 1)
    let cue = try #require(frames.firstIndex { $0.soundCue == true })
    #expect(frames[..<cue].reduce(0) { $0 + $1.ms } == 1550)
    // До сигнала рот закрыт. Звук должен закончиться, пока этот кадр не вернулся.
    let closed = frames[cue - 1].index
    let open = Double(frames[cue...].prefix { $0.index != closed }.reduce(0) { $0 + $1.ms }) / 1000
    #expect(durations.values.allSatisfy { $0 > 0 && $0 < open })
}

@MainActor
@Test func failedLoadDoesNotKeepPreviousSound() {
    let sound = PetSound("purr", "missing")
    for _ in 0..<100 where sound.player == nil { sound.prepare() }
    #expect(sound.player != nil)
    for _ in 0..<100 where sound.player != nil { sound.prepare() }
    #expect(sound.player == nil)
}

@MainActor
@Test(arguments: [false, true])
func feedingFromMenuWalksToOneBowlEatsAndReturnsToRest(left: Bool) throws {
    _ = NSApplication.shared
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PetStore(url: url)
    let lunchtime = PetController.EventTime(total: 5400, awake: 5400)
    try store.save(
        PetState(
            sleep: SleepCycle(needs: Needs(satiety: 0.1)),
            savedAt: lunchtime.local.date))
    let overlay = try Overlay(store: store, flip: left, now: { lunchtime })
    let scene = overlay.scene
    let pet = scene.pet
    let controller = try #require(scene.controller)
    let trill = TestSound()
    controller.foodTrill = trill
    controller.saveNow(trillsEnabled: true)
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    scene.size = CGSize(width: 480, height: 140)
    renderer.scene = scene
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let menu = overlay.makeMenu()
    let item = try #require(menu.item(withTitle: "Покормить Сенеку"))
    menu.update()
    try #require(item.isEnabled)
    let hungry = pet.texture
    #expect(pet.tail == .hooked)
    let ear = CGPoint(x: -6, y: 37)
    #expect(pet.hits(ear))
    let initialX = pet.position.x
    let waiting = try #require(scene.children.last as? SKSpriteNode)
    let empty = try #require(waiting.texture)
    let position = waiting.position
    #expect(waiting !== pet && controller.currentBehavior().occupation == .lunch)
    #expect(trill.starts == 0)
    menu.performActionForItem(at: menu.index(of: item))
    menu.update()
    #expect(!item.isEnabled)
    controller.feed()
    #expect(trill.playing && trill.starts == 1)
    try #require(scene.children.count == 2)
    let bowl = try #require(scene.children.last as? SKSpriteNode)
    let full = try #require(bowl.texture)
    #expect(bowl === waiting && full !== empty && bowl.position == position)
    #expect(bowl.frame.minY == scene.frame.minY)
    #expect(scene.frame.contains(bowl.frame))
    let target = bowl.position
    #expect(left ? target.x < initialX : target.x > initialX)
    var lastBowl = full
    var bites = 0
    for tick in 0...480 {
        renderer.update(atTime: 1 + Double(tick) / 60)
        if bowl.parent != nil, let texture = bowl.texture, texture !== lastBowl {
            #expect(controller.simulation.sleep.mood == .hungry)
            #expect(!controller.needsUpdate)
            #expect(abs(pet.position.x - target.x) < bowl.frame.width / 2)
            // Когда корма становится меньше, голова уже опущена к миске.
            #expect(!pet.hits(ear))
            lastBowl = texture
            bites += 1
        }
    }
    #expect(bites == 2)
    #expect(!trill.playing && trill.starts == 1)
    #expect(bowl.parent == nil)
    #expect(pet.tail == .raised && pet.texture !== hungry)
    #expect(!pet.hasActions() && !controller.needsUpdate)
    let afterMeal = pet.texture
    try pet.play("sit")
    #expect(pet.texture === afterMeal)
    #expect(controller.simulation.sleep.needs.satiety == 1)
    menu.update()
    #expect(item.isEnabled)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    let saved = try #require(try store.load())
    #expect(saved.sleep.needs.satiety > 0.99)
}

@MainActor
@Test func pickingUpDuringBiteRemovesBowlAndCancelsCompletion() throws {
    _ = NSApplication.shared
    let overlay = try Overlay(now: PetController.EventTime.noon)
    let scene = overlay.scene
    let controller = try #require(scene.controller)
    let trill = TestSound()
    controller.foodTrill = trill
    controller.saveNow(trillsEnabled: true)
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    scene.size = CGSize(width: 128, height: 140)
    renderer.scene = scene
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    controller.feed()
    let bowl = try #require(scene.children.last as? SKSpriteNode)
    #expect(bowl !== scene.pet && scene.frame.contains(bowl.frame))
    #expect(bowl.hasActions())
    #expect(trill.playing)
    controller.pickUp(at: scene.pet.position)
    #expect(!trill.playing)
    #expect(bowl.parent == nil && !bowl.hasActions())
    for tick in 0...240 { renderer.update(atTime: 1 + Double(tick) / 60) }
    #expect(!controller.canFeed)
    #expect(scene.children.count == 1)
}

@MainActor
@Test func feedingUnavailableWhileHiddenAndInPreview() throws {
    _ = NSApplication.shared
    let title = "Покормить Сенеку"
    #expect(try Overlay(previewClip: "sit").makeMenu().item(withTitle: title) == nil)
    #expect(try Overlay(fps: 60).makeMenu().item(withTitle: title) == nil)
    let overlay = try Overlay(now: PetController.EventTime.noon)
    let menu = overlay.makeMenu()
    let item = try #require(menu.item(withTitle: title))
    let controller = try #require(overlay.scene.controller)
    controller.place(in: CGRect(x: 0, y: 0, width: 400, height: 200))
    controller.start(walkingTo: nil)
    controller.suspend()
    menu.update()
    #expect(!item.isEnabled)
    controller.resume()
    menu.update()
    #expect(item.isEnabled)
}

@MainActor
@Test func lunchAppearsAndExpiresInPlaceWithoutRoomToWalk() throws {
    _ = NSApplication.shared
    let scene = OverlayScene(pet: try PetSprite())
    scene.size = CGSize(width: 128, height: 140)
    var time = 0.0
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    #expect(scene.children.count == 1)
    time = 90 * 60
    let status = controller.currentStatus()
    #expect(status.description == "Ждёт обеда" && status.canFeed && status.canPet)
    #expect(!controller.needsUpdate && scene.children.count == 2)
    let empty = try #require(scene.children.last as? SKSpriteNode)
    #expect(empty !== scene.pet && scene.frame.contains(empty.frame))
    let texture = empty.texture
    time = 135 * 60
    let after = controller.currentStatus()
    #expect(after.description != "Ждёт обеда" && after.satiety == 94)
    #expect(empty.parent == nil && scene.children.count == 1)
    controller.feed()
    #expect(empty.parent === scene && empty.texture !== texture && empty.hasActions())
}
