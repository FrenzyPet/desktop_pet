import AppKit
import PetCore
import SpriteKit
import SwiftUI
import Testing

@testable import DesktopPet

private let builtIn = Display(
    id: "built-in", name: "Встроенный", frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
    visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 879))
// Слева и выше основного: начало координат отрицательное по X, Dock здесь нет.
private let external = Display(
    id: "external", name: "Внешний", frame: CGRect(x: -1920, y: 400, width: 1920, height: 1080),
    visibleFrame: CGRect(x: -1920, y: 400, width: 1920, height: 1055))
private let builtInArea = CGRect(x: 0, y: 70, width: 1512, height: 879)
private let externalArea = CGRect(x: 0, y: 0, width: 1920, height: 1055)

/// Настоящий оверлей с подставным списком экранов.
@MainActor
private final class Desk {
    let overlay: Overlay
    let store: PetStore
    var displays = [builtIn, external]
    var scene: OverlayScene { overlay.scene }
    var controller: PetController { scene.controller! }
    var window: NSWindow? { scene.view?.window }

    init(store: PetStore? = nil, display: String? = nil, hour: Double = 0) throws {
        _ = NSApplication.shared
        let clock = PetController.EventTime(total: hour * 3600, awake: hour * 3600)
        if let store {
            self.store = store
        } else {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            self.store = PetStore(url: folder.appending(path: "state.json"))
            try self.store.save(
                PetState(sleep: SleepCycle(), savedAt: clock.local.date, display: display))
        }
        overlay = try Overlay(store: self.store, now: { clock })
        overlay.displays = { [weak self] in self?.displays ?? [] }
    }

    func launch() {
        overlay.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification))
    }

    func connect(_ displays: [Display]) {
        self.displays = displays
        overlay.applicationDidChangeScreenParameters(
            Notification(name: NSApplication.didChangeScreenParametersNotification))
    }

    func settings() throws -> SettingsView {
        let menu = overlay.makeMenu()
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Настройки"))
        let host = overlay.settingsPanel?.contentViewController
        return try #require(host as? NSHostingController<SettingsView>).rootView
    }

    func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
        let window = try #require(window)
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
            pressure: 1)
        scene.handleMouseEvent(try #require(event))
    }

    func quit() {
        overlay.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        window?.orderOut(nil)
        scene.view?.presentScene(nil)
    }

    func cleanUp() {
        quit()
        try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent())
    }
}

@MainActor
@Test func chosenDisplayAppliesOnConfirmationAndSurvivesRestart() throws {
    let desk = try Desk()
    defer { desk.cleanUp() }
    desk.launch()
    #expect(desk.window?.frame == builtIn.frame && desk.scene.playArea == builtInArea)

    let cancelled = try desk.settings()
    #expect(cancelled.currentDisplay == "built-in" && cancelled.displays.count == 2)
    cancelled.preview.display = "external"
    cancelled.cancel()
    // Остальные настройки не закрепляют основной экран за Сенекой.
    try desk.settings().apply()
    #expect(try desk.store.load()?.display == nil)
    #expect(desk.window?.frame == builtIn.frame)

    let settings = try desk.settings()
    settings.preview.display = "external"
    settings.apply()
    #expect(try desk.store.load()?.display == "external")
    #expect(desk.window?.frame == external.frame && desk.scene.playArea == externalArea)
    #expect(desk.scene.pet.frame.minY == 0)
    #expect(try desk.settings().currentDisplay == "external")
    desk.quit()

    let restarted = try Desk(store: desk.store)
    defer { restarted.cleanUp() }
    restarted.launch()
    #expect(restarted.window?.frame == external.frame)
    #expect(restarted.scene.pet.position == CGPoint(x: externalArea.midX, y: 0))
}

@MainActor
@Test func ballMovesWithSeneca() throws {
    let desk = try Desk(display: "external")
    defer { desk.cleanUp() }
    desk.launch()
    let scene = desk.scene
    // Ставим кота у правого края: на встроенном экране таких координат нет.
    desk.controller.pickUp(at: scene.pet.position)
    desk.controller.drag(to: CGPoint(x: 1900, y: 0))
    desk.controller.release()
    scene.toggleBall()
    let ball = try #require(scene.ball)
    ball.apply(.place(x: 1880))
    try #require(scene.pet.frame.maxX > builtInArea.maxX)

    let settings = try desk.settings()
    settings.preview.display = "built-in"
    settings.apply()
    #expect(desk.window?.frame == builtIn.frame)
    #expect(builtInArea.contains(scene.pet.frame) && scene.pet.frame.minY == builtInArea.minY)
    #expect(builtInArea.contains(ball.node.frame) && ball.node.frame.minY == builtInArea.minY)
}

@MainActor
@Test func bowlLandsOnTheFloorOfTheNewDisplay() throws {
    let desk = try Desk(display: "external")
    defer { desk.cleanUp() }
    desk.launch()
    let scene = desk.scene
    desk.controller.feed()
    let bowl = try #require(scene.pet.bowl).node
    try #require(bowl.parent === scene && bowl.frame.minY == 0)
    desk.connect([builtIn])
    #expect(bowl.parent === scene && bowl.frame.minY == builtInArea.minY)
    #expect(builtInArea.contains(bowl.frame))
}

@MainActor
@Test(arguments: [false, true])
func disconnectedDisplaySendsSenecaHomeUntilItReturns(asleep: Bool) throws {
    let desk = try Desk(display: "external", hour: asleep ? 14 : 0)
    defer { desk.cleanUp() }
    desk.launch()
    try #require(desk.window?.frame == external.frame)
    let pose = PetCommand.Animation.pose(asleep ? .sleep : .sit)
    try #require(desk.controller.currentBehavior().animation == pose)

    desk.connect([builtIn])
    #expect(desk.window?.frame == builtIn.frame && desk.scene.playArea == builtInArea)
    #expect(desk.scene.pet.frame.minY == builtInArea.minY)
    #expect(desk.controller.currentBehavior().animation == pose)
    // Применили другую настройку, пока монитора нет. Выбор экрана остаётся.
    try desk.settings().apply()
    #expect(try desk.store.load()?.display == "external")

    // На время переключения система может сообщить, что экранов нет совсем.
    desk.connect([])
    #expect(desk.window?.frame == builtIn.frame)
    desk.connect([builtIn, external])
    #expect(desk.window?.frame == external.frame && desk.scene.pet.frame.minY == 0)
    #expect(desk.controller.currentBehavior().animation == pose)
}

@MainActor
@Test(arguments: [false, true])
func disconnectingReleasesWhateverIsInHand(ballInHand: Bool) throws {
    let desk = try Desk(display: "external")
    defer { desk.cleanUp() }
    desk.launch()
    let scene = desk.scene
    if ballInHand { scene.toggleBall() }
    let start = try #require(ballInHand ? scene.ball?.node.position : scene.pet.position)
    let grip = ballInHand ? start : CGPoint(x: start.x + 6, y: start.y + 60)
    try desk.send(.leftMouseDown, at: grip)
    try desk.send(.leftMouseDragged, at: CGPoint(x: 1800, y: 900))
    try #require(ballInHand ? scene.ball?.isHeld == true : scene.pet.position.y > 800)
    let item = try #require(ballInHand ? scene.ball?.node : scene.pet)

    // При смене Space экран прежний, и захват продолжается.
    let held = item.position
    desk.connect([builtIn, external])
    try desk.send(.leftMouseDragged, at: CGPoint(x: 1700, y: 850))
    #expect(abs(item.position.x - held.x + 100) < 0.01)
    #expect(abs(item.position.y - held.y + 50) < 0.01)

    desk.connect([builtIn])
    #expect(builtInArea.contains(item.frame) && item.frame.minY > builtInArea.minY)
    #expect(scene.ball?.isHeld != true)
    #expect(ballInHand ? scene.ball?.isMoving == true : desk.controller.needsUpdate)
    // Кнопка всё ещё нажата, но прежний захват закончился.
    let position = item.position
    try desk.send(.leftMouseDragged, at: CGPoint(x: 300, y: 500))
    try desk.send(.leftMouseUp, at: CGPoint(x: 300, y: 500))
    #expect(item.position == position)
}

@MainActor
@Test(arguments: [false, true])
func carryingSenecaOverTheEdgeMovesHimToThatDisplay(dropAtOnce: Bool) throws {
    let desk = try Desk()
    defer { desk.cleanUp() }
    desk.launch()
    let pet = desk.scene.pet
    func expectPet(at x: CGFloat, _ y: CGFloat) {
        #expect(abs(pet.position.x - x) < 0.01 && abs(pet.position.y - y) < 0.01)
    }
    // Держим за точку (6, 60) от лап.
    try desk.send(.leftMouseDown, at: CGPoint(x: pet.position.x + 6, y: pet.position.y + 60))
    try desk.send(.leftMouseDragged, at: CGPoint(x: 400, y: 600))
    expectPet(at: 394, 540)
    // Левее ноутбука, но ниже внешнего экрана: там экрана нет.
    try desk.send(.leftMouseDragged, at: CGPoint(x: -100, y: 200))
    #expect(desk.window?.frame == builtIn.frame && pet.frame.minX == 0)

    // Точка (-100, 600) стола — это (1820, 200) на внешнем экране.
    try desk.send(dropAtOnce ? .leftMouseUp : .leftMouseDragged, at: CGPoint(x: -100, y: 600))
    #expect(desk.window?.frame == external.frame && desk.scene.playArea == externalArea)
    #expect(desk.controller.simulation.isHeld != dropAtOnce)
    #expect(try desk.store.load()?.display == "external")
    expectPet(at: 1814, 140)
    if !dropAtOnce {
        // Дальше координаты события считаются уже от нового окна.
        try desk.send(.leftMouseDragged, at: CGPoint(x: 1700, y: 300))
        expectPet(at: 1694, 240)
        try desk.send(.leftMouseUp, at: CGPoint(x: 1700, y: 300))
    }
    #expect(!desk.controller.simulation.isHeld && desk.controller.needsUpdate)
    #expect(desk.window?.frame == external.frame)
}

@MainActor
@Test func onlySenecaCrossesDisplaysAndNotAtTheTopEdge() throws {
    let desk = try Desk()
    defer { desk.cleanUp() }
    let above = Display(
        id: "above", name: "Сверху", frame: CGRect(x: 0, y: 982, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 982, width: 1920, height: 1055))
    desk.displays = [builtIn, above]
    desk.launch()
    let scene = desk.scene
    scene.toggleBall()
    let ball = try #require(scene.ball)
    try desk.send(.leftMouseDown, at: ball.node.position)
    try desk.send(.leftMouseDragged, at: CGPoint(x: 700, y: 1200))
    #expect(ball.isHeld && desk.window?.frame == builtIn.frame)
    #expect(builtInArea.contains(ball.node.frame))
    try desk.send(.leftMouseUp, at: CGPoint(x: 700, y: 600))

    let paws = scene.pet.position
    try desk.send(.leftMouseDown, at: CGPoint(x: paws.x + 6, y: paws.y + 60))
    try #require(desk.controller.simulation.isHeld)
    try desk.send(.leftMouseDragged, at: CGPoint(x: 300, y: 982))
    #expect(desk.window?.frame == builtIn.frame)
    try desk.send(.leftMouseDragged, at: CGPoint(x: 300, y: 983))
    #expect(desk.window?.frame == above.frame && desk.controller.simulation.isHeld)
    #expect(try desk.store.load()?.display == "above")
}

@MainActor
@Test(arguments: [false, true])
func twinTakingOverTheSameFrameReleasesWhateverIsInHand(ballInHand: Bool) throws {
    let desk = try Desk()
    defer { desk.cleanUp() }
    desk.launch()
    let scene = desk.scene
    if ballInHand { scene.toggleBall() }
    let item = try #require(ballInHand ? scene.ball?.node : scene.pet)
    let grip = CGPoint(x: item.position.x + (ballInHand ? 0 : 6), y: item.frame.minY + 60)
    try desk.send(.leftMouseDown, at: ballInHand ? item.position : grip)
    try desk.send(.leftMouseDragged, at: CGPoint(x: 700, y: 600))
    try #require(ballInHand ? scene.ball?.isHeld == true : desk.controller.simulation.isHeld)

    // Основной экран отключили, и такой же монитор занял его место.
    desk.connect([
        Display(
            id: "twin", name: "Близнец", frame: builtIn.frame, visibleFrame: builtIn.visibleFrame)
    ])
    #expect(scene.ball?.isHeld != true && !desk.controller.simulation.isHeld)
    #expect(ballInHand ? scene.ball?.isMoving == true : desk.controller.needsUpdate)
}

@MainActor
@Test func openSettingsFollowDisplaysAndKeepTheUnconfirmedChoice() throws {
    let desk = try Desk()
    defer { desk.cleanUp() }
    desk.displays = [builtIn]
    desk.launch()
    _ = try desk.settings()
    let panel = try #require(desk.overlay.settingsPanel)
    let host = try #require(panel.contentViewController as? NSHostingController<SettingsView>)
    let opened = panel.frame
    desk.connect([builtIn])
    #expect(panel.frame == opened)

    desk.connect([builtIn, external])
    #expect(host.rootView.displays.map(\.id) == ["built-in", "external"])
    let expanded = panel.frame
    #expect(expanded.height > opened.height && expanded.maxY == opened.maxY)
    #expect(host.view.bounds.height >= host.view.fittingSize.height)

    // Выбор ещё не подтвердили, а монитор пропал. Видно экран, на котором кот сейчас.
    host.rootView.preview.display = "external"
    #expect(host.rootView.shownDisplay == "external")
    desk.connect([builtIn])
    #expect(host.rootView.displays.map(\.id) == ["built-in"])
    #expect(host.rootView.shownDisplay == "built-in")
    #expect(panel.frame.height < expanded.height && panel.frame.maxY == opened.maxY)
    #expect(host.view.bounds.height >= host.view.fittingSize.height)

    desk.connect([builtIn, external])
    #expect(host.rootView.shownDisplay == "external")
    #expect(try desk.store.load()?.display == nil && desk.window?.frame == builtIn.frame)
    host.rootView.apply()
    #expect(try desk.store.load()?.display == "external")
    #expect(desk.window?.frame == external.frame)

    // Подтверждаем то, что видно в окне, а не выбор, который из него пропал.
    let settings = try desk.settings()
    settings.preview.display = "built-in"
    desk.connect([external])
    settings.apply()
    #expect(try desk.store.load()?.display == "external")
}

@MainActor
@Test func hiddenSenecaReturnsOnTheRemainingDisplay() throws {
    let desk = try Desk(display: "external")
    defer { desk.cleanUp() }
    let menu = desk.overlay.makeMenu()
    desk.launch()
    let window = try #require(desk.window)
    let toggle = menu.indexOfItem(withTitle: "Спрятать Сенеку")
    menu.performActionForItem(at: toggle)
    desk.connect([builtIn])
    #expect(!window.isVisible && window.ignoresMouseEvents)
    menu.performActionForItem(at: toggle)
    #expect(window.isVisible && window.frame == builtIn.frame)
    #expect(desk.scene.pet.frame.minY == builtInArea.minY)
}

@MainActor
@Test func connectedDisplaysMatchTheSystem() {
    _ = NSApplication.shared
    let displays = Display.connected()
    #expect(displays.map(\.frame) == NSScreen.screens.map(\.frame))
    #expect(Set(displays.map(\.id)).count == displays.count)
    // Номер экрана после переподключения может смениться, поэтому храним не его.
    #expect(displays.allSatisfy { UUID(uuidString: $0.id) != nil })
}
