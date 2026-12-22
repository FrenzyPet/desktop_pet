import AppKit
import PetCore
import SwiftUI
import Testing

@testable import DesktopPet

@MainActor
@Test func behaviorPanelObservesOnlyWhileOpenAndStartsRealWalks() throws {
    _ = NSApplication.shared
    let title = "Отладка Сенеки"
    #expect(try Overlay(previewClip: "sit").makeMenu().item(withTitle: title) == nil)
    #expect(try Overlay(fps: 60).makeMenu().item(withTitle: title) == nil)
    let overlay = try Overlay()
    defer { overlay.behaviorPanel?.close() }
    let scene = overlay.scene
    var ticks: [DispatchWorkItem] = []
    let controller = PetController(
        pet: scene.pet, schedule: { _, item in ticks.append(item) },
        now: PetController.EventTime.noon)
    scene.controller = controller
    controller.place(in: CGRect(x: 0, y: 0, width: 900, height: 300))
    controller.start(walkingTo: nil)
    let menu = overlay.makeMenu()
    let index = menu.indexOfItem(withTitle: title)
    try #require(index >= 0)
    menu.performActionForItem(at: index)
    let panel = try #require(overlay.behaviorPanel)
    let host = try #require(panel.contentViewController as? NSHostingController<BehaviorView>)
    var snapshot: BehaviorSnapshot { host.rootView.snapshot }
    #expect(panel.isVisible)
    panel.layoutIfNeeded()
    #expect(host.view.bounds.width >= host.view.fittingSize.width)
    #expect(host.view.bounds.height >= host.view.fittingSize.height)
    #expect(snapshot.blocker == nil && snapshot.occupation == .idle)
    #expect(snapshot.scores != nil && snapshot.lastDecision == nil)
    menu.performActionForItem(at: index)
    #expect(overlay.behaviorPanel === panel)
    try #require(ticks.count == 1)
    #expect(!ticks[0].isCancelled)
    #expect(snapshot.canSay)
    host.rootView.say()
    #expect(controller.bubble?.node.parent === scene)
    #expect(!ticks[0].isCancelled)
    host.rootView.run(.settle)
    #expect(ticks[0].isCancelled)
    #expect(snapshot.lastDecision == .manual(.settle))
    #expect(snapshot.occupation == .stroll && snapshot.blocker == .busy)
    controller.feed()
    #expect(snapshot.occupation == .meal)
    controller.suspend()
    #expect(snapshot.blocker == .hidden)
    panel.close()
    #expect(overlay.behaviorPanel == nil && controller.onBehaviorChange == nil)
    controller.resume()
    #expect(snapshot.blocker == .hidden)
    menu.performActionForItem(at: index)
    let reopened = try #require(
        overlay.behaviorPanel?.contentViewController as? NSHostingController<BehaviorView>)
    #expect(reopened.rootView.snapshot.occupation == .meal)
    #expect(reopened.rootView.snapshot.blocker == .busy)
    overlay.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(overlay.behaviorPanel == nil && controller.onBehaviorChange == nil)
}

@MainActor
@Test func bringingPanelForwardRefreshesHiddenPetWithoutAutosave() throws {
    _ = NSApplication.shared
    let overlay = try Overlay()
    defer { overlay.behaviorPanel?.close() }
    var time = 0.0
    let controller = PetController(
        pet: overlay.scene.pet, schedule: { _, _ in },
        now: { .init(total: time, awake: time) })
    overlay.scene.controller = controller
    controller.place(in: CGRect(x: 0, y: 0, width: 900, height: 300))
    controller.start(walkingTo: nil)
    let menu = overlay.makeMenu()
    let index = menu.indexOfItem(withTitle: "Отладка Сенеки")
    try #require(index >= 0)
    menu.performActionForItem(at: index)
    let host = try #require(
        overlay.behaviorPanel?.contentViewController as? NSHostingController<BehaviorView>)
    controller.suspend()
    #expect(host.rootView.snapshot.animation == .pose(.sit))
    time = controller.simulation.timeUntilTransition + 60
    menu.performActionForItem(at: index)
    #expect(host.rootView.snapshot.animation == .pose(.sleep))
    #expect(host.rootView.snapshot.blocker == .hidden)
    #expect(controller.simulation.isSuspended)
}

@MainActor
@Test func sayingFrequencyUpdatesTheOpenPanelWithoutAStore() throws {
    let controller = PetController(
        pet: try PetSprite(), schedule: { _, _ in }, now: PetController.EventTime.noon)
    controller.place(in: CGRect(x: 0, y: 0, width: 900, height: 300))
    controller.start(walkingTo: nil)
    var canSay = controller.currentBehavior().canSay
    try #require(canSay)
    controller.onBehaviorChange = { canSay = $0.canSay }
    controller.saveNow(sayingFrequency: .off)
    #expect(!canSay)
    controller.saveNow(sayingFrequency: .regular)
    #expect(canSay)
}
