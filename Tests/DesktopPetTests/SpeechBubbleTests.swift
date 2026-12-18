import SpriteKit
import Testing

@testable import DesktopPet
@testable import PetCore

@Test func localCatalogCoversEveryOccupationAndMood() {
    let lines = SayingCatalog.lines
    #expect(Set(lines.map(\.text)).count == lines.count)
    for occupation in BehaviorSnapshot.Occupation.allCases {
        #expect(lines.count { $0.occupation == occupation } >= 2)
    }
    for mood in [Mood.serene, .content, .hungry, .bored, .sleepy, .aloof] {
        #expect(lines.count { $0.mood == mood } >= 2)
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
            #expect(!bubble.node.isHidden && bubble.node.xScale == 1)
            #expect(area.contains(bounds) && !pet.frame.intersects(bounds))
            #expect(!scene.hitsPet(at: bubble.node.position))
        }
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
