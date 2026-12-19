import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test func workspaceActivationTriggersAGlanceOnlyForAnotherRegularApp() throws {
    _ = NSApplication.shared
    let overlay = try Overlay(now: PetController.EventTime.noon)
    let controller = try #require(overlay.scene.controller)
    overlay.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        overlay.scene.view?.window?.orderOut(nil)
    }
    let workspace = NSWorkspace.shared
    func activate(_ app: NSRunningApplication) {
        workspace.notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification, object: workspace,
            userInfo: [NSWorkspace.applicationUserInfoKey: app])
    }
    activate(.current)
    #expect(controller.currentBehavior().animation == .pose(.sit))
    let other = try #require(
        workspace.runningApplications.first {
            $0.activationPolicy == .regular && $0 != .current
        })
    activate(other)
    #expect(controller.currentBehavior().animation == .idleClip("glance"))
    #expect(overlay.scene.pet.pendingFrame != nil && !controller.needsUpdate)
}

@MainActor
@Test func onlyLingeringOnTheCatTriggersOneBlinkAndPettingStillWorks() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    scene.size = CGSize(width: 600, height: 400)
    let view = SKView(frame: scene.frame)
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: pet, schedule: { _, tick in ticks.append(tick) },
        now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)
    let point = CGPoint(x: 296, y: 60)
    try #require(scene.hitsPet(at: point))
    controller.movePointer(over: point, at: 0)
    let brief = try #require(controller.pendingHover)
    controller.endStroke()
    brief.perform()
    #expect(brief.isCancelled)
    #expect(controller.currentBehavior().animation == .pose(.sit))
    controller.movePointer(over: point, at: 1)
    let hover = try #require(controller.pendingHover)
    hover.perform()
    hover.cancel()
    #expect(controller.currentBehavior().animation == .idleClip("slowBlink"))
    #expect(ticks.first?.isCancelled == true)
    #expect(!controller.needsUpdate && !pet.hasActions())
    let frame = try #require(pet.pendingFrame)
    controller.movePointer(over: CGPoint(x: 316, y: 60), at: 1.4)
    #expect(controller.pendingHover == nil)
    controller.movePointer(over: point, at: 1.5)
    controller.movePointer(over: CGPoint(x: 316, y: 60), at: 1.6)
    #expect(controller.currentBehavior().animation == .idleClip("purr"))
    #expect(frame.isCancelled && pet.pendingFrame == nil)
}

@MainActor
@Test func sageClipsReturnToTheRightPoseWithoutRenderingLongPauses() throws {
    _ = NSApplication.shared
    let pet = try PetSprite(coat: "silver", eyes: "green")
    let scene = OverlayScene(pet: pet)
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    let gestures = ["loafBlink", "glance", "loafGlance"]
    for name in BehaviorSnapshot.Sage.allCases.map(\.rawValue) + gestures {
        let clip = try #require(pet.manifest.clips[name])
        let pose = name == "contemplate" || name.hasPrefix("loaf") ? "loaf" : "sit"
        if name == "glance" || name == "loafGlance" {
            #expect(clip.frames.reduce(0) { $0 + $1.ms } <= 2000)
        }
        let base = try #require(pet.manifest.clips[pose]?.frames.first?.index)
        #expect(!clip.loop && clip.frames.first?.index == base && clip.frames.last?.index == base)
        var finished = false
        try pet.play(name) { finished = true }
        for _ in clip.frames {
            #expect(!finished && !pet.hasActions())
            let tick = try #require(pet.pendingFrame)
            tick.perform()
            tick.cancel()
        }
        #expect(finished && pet.pendingFrame == nil)
    }
}

@MainActor
@Test func answeringALongLookDoesNotTurnTheHeadAwayFirst() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    try pet.play("longLook")
    let rest = pet.texture
    let frames = try #require(pet.manifest.clips["longLook"]?.frames)
    let facing = try #require(frames.firstIndex { $0.ms >= 3000 })
    for _ in 0..<facing {
        let tick = try #require(pet.pendingFrame)
        tick.perform()
        tick.cancel()
    }
    let gaze = pet.texture
    #expect(gaze !== rest)
    let pending = try #require(pet.pendingFrame)
    try pet.play("slowBlink")
    #expect(pending.isCancelled && pet.texture === gaze)
}
