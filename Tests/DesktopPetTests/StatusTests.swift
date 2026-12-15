import AppKit
import PetCore
import SpriteKit
import SwiftUI
import Testing

@testable import DesktopPet

@MainActor
@Test func statusFromMenuTracksCareAndStopsObservingWhenClosed() throws {
    _ = NSApplication.shared
    let title = "Статус Сенеки"
    #expect(try Overlay(previewClip: "sit").makeMenu().item(withTitle: title) == nil)
    #expect(try Overlay(fps: 60).makeMenu().item(withTitle: title) == nil)

    let overlay = try Overlay()
    let scene = overlay.scene
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    scene.size = CGSize(width: 480, height: 140)
    renderer.scene = scene
    var time = 0.0
    let controller = PetController(
        pet: scene.pet, schedule: { _, _ in }, now: { .init(total: time, awake: time) })
    scene.controller = controller
    controller.place(in: scene.frame)
    controller.start(walkingTo: nil)

    // В тестах нет работающего меню-бара. Привязываем поповер к видимой панели.
    let panel = NSPanel(
        contentRect: CGRect(x: 400, y: 460, width: 30, height: 24), styleMask: .borderless,
        backing: .buffered, defer: false)
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    let menu = overlay.makeMenu(relativeTo: panel.contentView)
    let index = menu.indexOfItem(withTitle: title)
    try #require(index >= 0)
    let popover = overlay.statusPopover
    defer { popover.close() }

    time = 5 * 3600 + 600
    menu.performActionForItem(at: index)
    try #require(popover.isShown)
    #expect(overlay.statusClickMonitor != nil)
    let host = try #require(popover.contentViewController as? NSHostingController<StatusView>)
    var status: PetStatus { host.rootView.status }
    #expect(status.satiety == 35 && status.energy == 63 && status.mood == 74)
    #expect(status.description == "Доволен")
    #expect(status.canPet && status.canFeed && !status.isHidden)

    controller.strokePet()
    #expect(!status.canPet && status.canFeed && status.mood == 84)
    controller.feed()
    #expect(!status.canFeed && !status.canPet)
    #expect(status.satiety == 35)
    for tick in 0...480 { renderer.update(atTime: 1 + Double(tick) / 60) }
    #expect(status.satiety == 100 && status.canFeed && status.canPet)
    #expect(status.state == controller.simulation.sleep.mood)
    host.rootView.close()
    #expect(!popover.isShown && popover.contentViewController == nil)
    #expect(overlay.statusClickMonitor == nil)
    #expect(controller.onStatusChange == nil)

    controller.suspend()
    time += 1800
    menu.performActionForItem(at: index)
    let reopened = try #require(popover.contentViewController as? NSHostingController<StatusView>)
    let hidden = reopened.rootView.status
    #expect(hidden.isHidden && !hidden.canFeed && !hidden.canPet)
    #expect(overlay.statusClickMonitor != nil)
    #expect(hidden.satiety == 94 && hidden.mood == 82)
    #expect(!controller.needsUpdate)

    menu.delegate?.menuWillOpen?(menu)
    #expect(!popover.isShown && popover.contentViewController == nil)
    #expect(overlay.statusClickMonitor == nil)
    #expect(controller.onStatusChange == nil)
    #expect(controller.simulation.isSuspended)

    // Сразу после клика по лапке пользователь может снова выбрать статус.
    menu.performActionForItem(at: index)
    #expect(popover.isShown && controller.onStatusChange != nil)
    popover.close()
    #expect(overlay.statusClickMonitor == nil)
    #expect(controller.onStatusChange == nil)
}
