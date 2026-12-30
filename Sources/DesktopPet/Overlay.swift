import AppKit
import PetCore
import SpriteKit
import SwiftUI

@MainActor
final class Overlay: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate,
    NSPopoverDelegate, NSWindowDelegate
{
    private let window = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    private let view = OverlayView()
    private let menu = NSMenu()
    private weak var statusButton: NSView?
    private weak var quietItem: NSMenuItem?
    let statusPopover = NSPopover()
    private(set) var settingsPanel: NSPanel?
    private(set) var behaviorPanel: NSPanel?
    private(set) var statusClickMonitor: Any?
    let scene: OverlayScene
    private let loginItem: (any LoginItem)?
    private var firstLaunch: (() throws -> PetController)?
    var quit: () -> Void = { NSApp.terminate(nil) }
    var displays: @MainActor () -> [Display] = Display.connected
    private var occupiedDisplay: String?
    private var loadFailure: (url: URL, reason: PetStore.LoadError)?
    private var mouseMonitors: [Any] = []

    init(
        store: PetStore? = nil, loginItem: (any LoginItem)? = nil,
        previewClip: String? = nil, fps: Int = 0,
        coat: String? = nil, eyes: String? = nil, flip: Bool = false, previewMood: Mood? = nil,
        now: @escaping () -> PetController.EventTime = PetController.EventTime.current
    ) throws {
        self.loginItem = loginItem
        let simulate = previewClip == nil && fps <= 0
        var session: PetStore.Session?
        if simulate, let store {
            do {
                session = try store.open()
            } catch {
                // Без сессии контроллер не запишет поверх исходного файла даже при выходе.
                loadFailure = (store.url, error)
            }
        }
        let pet = try PetSprite(
            coat: coat, eyes: eyes, savedCoat: session?.saved?.coat, savedEyes: session?.saved?.eyes
        )
        pet.petSize = session?.saved?.petSize ?? .regular
        if flip { pet.xScale *= -1 }
        if previewClip != nil, let previewMood { pet.tail = previewMood.tail }
        if previewClip == "bowlTap" || previewClip == "bowlMeow", let bowl = pet.bowl {
            bowl.show(empty: true)
            bowl.place(at: .zero, scale: 1)
            pet.addChild(bowl.node)
        }
        try pet.play(previewClip ?? "sit")
        scene = OverlayScene(pet: pet, fps: fps)
        super.init()
        scene.onCarry = { [weak self] point in self?.carryPet(to: point) }
        if let session, session.saved == nil {
            // До подтверждения нет ни отсчёта потребностей, ни автосохранения.
            firstLaunch = { try PetController(pet: pet, creatingIn: session.store, now: now) }
        } else if simulate {
            scene.controller = PetController(pet: pet, session: session, now: now)
        }
    }

    func makeMenu(relativeTo button: NSView? = nil) -> NSMenu {
        statusButton = button
        menu.delegate = self
        updateMenu()
        return menu
    }

    private func updateMenu() {
        menu.removeAllItems()
        if firstLaunch != nil {
            menu.addItem(
                withTitle: "Познакомиться с Сенекой", action: #selector(showSettings),
                keyEquivalent: ""
            ).target = self
        } else {
            addPetMenuItems()
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ).target = NSApplication.shared
    }

    private func addPetMenuItems() {
        if scene.controller != nil {
            menu.addItem(
                withTitle: "Статус Сенеки", action: #selector(showStatus), keyEquivalent: ""
            ).target = self
            menu.addItem(
                withTitle: "Покормить Сенеку", action: #selector(feed), keyEquivalent: ""
            ).target = self
            menu.addItem(
                withTitle: ballTitle, action: #selector(toggleBall(_:)), keyEquivalent: ""
            ).target = self
            addQuietMenu()
            menu.addItem(
                withTitle: "Настройки", action: #selector(showSettings), keyEquivalent: ","
            ).target = self
            #if !DISTRIBUTION  // в сборке для друга (`make dmg`) отладки нет
                menu.addItem(
                    withTitle: "Отладка Сенеки", action: #selector(showBehavior), keyEquivalent: ""
                ).target = self
            #endif
            menu.addItem(.separator())
        }
        menu.addItem(
            withTitle: "Спрятать Сенеку", action: #selector(toggleVisibility(_:)), keyEquivalent: ""
        ).target = self
        if let loadFailure {
            menu.addItem(.separator())
            let message: String
            switch loadFailure.reason {
            case .corrupt:
                message = "Файл сохранения повреждён"
            case .unreadable:
                message = "Не удалось прочитать файл"
            case .olderVersion(let version):
                message = "Устаревший формат сохранения (v\(version))"
            case .newerVersion(let version):
                message = "Сохранение из более новой версии (v\(version))"
            }
            menu.addItem(.sectionHeader(title: "Сохранение отключено"))
            menu.addItem(withTitle: message, action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(
                withTitle: "Показать сохранение в Finder", action: #selector(revealSave),
                keyEquivalent: ""
            ).target = self
        }
    }

    private func addQuietMenu() {
        let choices = NSMenu()
        let periods: [(String, QuietPeriod?)] = [
            ("На час", .hour), ("До завтра", .tomorrow), ("Пока не выключу", .indefinite),
            ("Выключить", nil),
        ]
        for (title, period) in periods {
            if period == nil { choices.addItem(.separator()) }
            let item = choices.addItem(
                withTitle: title, action: #selector(setQuiet(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = period
        }
        let item = menu.addItem(withTitle: "Не беспокоить", action: nil, keyEquivalent: "")
        item.submenu = choices
        quietItem = item
    }

    @objc private func setQuiet(_ sender: NSMenuItem) {
        scene.controller?.setQuiet(sender.representedObject as? QuietPeriod)
    }

    func menuWillOpen(_ menu: NSMenu) {
        statusPopover.close()
        let until = scene.controller?.currentQuietUntil()
        quietItem?.state = until == nil ? .off : .on
        quietItem?.title = "Не беспокоить"
        if let until, until != .distantFuture {
            quietItem?.title += " до " + until.formatted(date: .omitted, time: .shortened)
        }
    }

    private var ballTitle: String { scene.ball == nil ? "Достать мячик" : "Убрать мячик" }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(feed) { return scene.controller?.canFeed == true }
        if menuItem.action == #selector(toggleBall(_:)) {
            menuItem.title = ballTitle
            return view.scene != nil
        }
        if menuItem.action == #selector(setQuiet(_:)), menuItem.representedObject == nil {
            return scene.controller?.simulation.isQuiet == true
        }
        return true
    }

    @objc private func toggleBall(_ sender: NSMenuItem) {
        scene.toggleBall()
        sender.title = ballTitle
    }

    @objc private func feed() {
        scene.controller?.feed()
    }

    @objc private func showSettings() {
        if let settingsPanel {
            settingsPanel.makeKeyAndOrderFront(nil)
            return
        }
        let preview = AppearancePreview(
            pet: scene.pet, dayShift: scene.controller?.simulation.sleep.dayShift ?? .regular,
            soundEnabled: scene.controller?.soundEnabled ?? false,
            bowlSoundEnabled: scene.controller?.bowlSoundEnabled ?? false,
            meowEnabled: scene.controller?.simulation.meowEnabled ?? false,
            trillsEnabled: scene.controller?.simulation.trillsEnabled ?? false,
            sayingFrequency: scene.controller?.simulation.sayingFrequency ?? .regular)
        let login = loginItem.map { LoginPreference(item: $0) }
        let welcome = firstLaunch != nil
        let settings = SettingsView(
            preview: preview, displays: displays(), currentDisplay: currentDisplay?.id,
            login: login, welcome: welcome,
            apply: { [weak self] in self?.applySettings(preview, login: login) },
            cancel: { [weak self] in self?.settingsPanel?.close() })
        let panel = makePanel(
            title: welcome ? "Знакомьтесь, Сенека" : "Настройки Сенеки",
            host: NSHostingController(rootView: settings))
        settingsPanel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func applySettings(_ preview: AppearancePreview, login: LoginPreference?) {
        scene.pet.applyAppearance(of: preview.pet)
        if let firstLaunch {
            scene.pet.petSize = preview.size
            do {
                scene.controller = try firstLaunch()
            } catch POSIXError.EEXIST {
                preview.failure = .existingSave
                return
            } catch {
                NSLog("Не удалось создать сохранение Сенеки: %@", String(describing: error))
                preview.failure = .save
                return
            }
            self.firstLaunch = nil
            updateMenu()
            startOverlay(firstMeeting: true)
        } else {
            // Сохраняем то, что видно в окне. Выбранный экран могли успеть отключить.
            let display = settingsHost?.rootView.chosenDisplay
            scene.controller?.resize(to: preview.size)
            scene.controller?.saveNow(
                dayShift: preview.dayShift, soundEnabled: preview.soundEnabled,
                bowlSoundEnabled: preview.bowlSoundEnabled, meowEnabled: preview.meowEnabled,
                trillsEnabled: preview.trillsEnabled,
                sayingFrequency: preview.sayingFrequency, display: display)
            if display != nil { placeOverlay() }
            if let host = statusPopover.contentViewController as? NSHostingController<StatusView> {
                host.rootView.portrait = scene.pet.portrait
            }
        }
        if let login {
            let requested = login.enabled
            guard login.apply() else {
                preview.failure = requested ? .enableLogin : .disableLogin
                return
            }
        }
        settingsPanel?.close()
    }

    #if !DISTRIBUTION
        @objc private func showBehavior() {
            guard let controller = scene.controller else { return }
            // Пока кот скрыт, без автосохранения могло не прийти ни одного события.
            let snapshot = controller.currentBehavior()
            if let behaviorPanel {
                behaviorPanel.orderFrontRegardless()
                return
            }
            let host = NSHostingController(
                rootView: BehaviorView(
                    snapshot: snapshot, say: controller.showSaying, run: controller.startActivity,
                    journal: controller.journalEnabled))
            if controller.canJournal {
                host.rootView.setJournal = { [weak host] enabled in
                    controller.setJournal(enabled)
                    host?.rootView.journal = controller.journalEnabled
                }
            }
            let panel = makePanel(title: "Отладка Сенеки", host: host)
            behaviorPanel = panel
            controller.onBehaviorChange = { [weak host] snapshot in
                guard let host, host.rootView.snapshot != snapshot else { return }
                host.rootView.snapshot = snapshot
            }
            panel.orderFrontRegardless()
        }
    #endif

    private func makePanel(title: String, host: NSViewController) -> NSPanel {
        host.view.setFrameSize(host.view.fittingSize)
        let panel = NSPanel(
            contentRect: host.view.bounds,
            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = title
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentViewController = host
        panel.delegate = self
        panel.center()
        return panel
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === settingsPanel else { return }
        settingsHost?.rootView.login?.refresh()
    }

    private var settingsHost: NSHostingController<SettingsView>? {
        settingsPanel?.contentViewController as? NSHostingController<SettingsView>
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        if panel === settingsPanel {
            settingsPanel = nil
            if firstLaunch != nil { quit() }
        }
        if panel === behaviorPanel {
            scene.controller?.onBehaviorChange = nil
            behaviorPanel = nil
        }
    }

    @objc private func showStatus() {
        guard let statusButton, let controller = scene.controller, !statusPopover.isShown else {
            return
        }
        let close: () -> Void = { [weak statusPopover] in statusPopover?.close() }
        let view = StatusView(
            status: controller.currentStatus(), portrait: scene.pet.portrait,
            controller: controller,
            close: close)
        let host = NSHostingController(rootView: view)
        statusPopover.contentViewController = host
        statusPopover.behavior = .transient
        statusPopover.animates = false
        statusPopover.delegate = self
        statusPopover.contentSize = host.view.fittingSize
        statusPopover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
        guard statusPopover.isShown else {
            statusPopover.contentViewController = nil
            return
        }
        // Пока приложение в фоне, .transient не всегда замечает клик в другом приложении.
        // Мониторы сцены отключены, когда Сенека скрыт, а статус доступен и тогда.
        statusClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in close() }
        controller.onStatusChange = { [weak host] status in
            guard let host, host.rootView.status != status else { return }
            host.rootView.status = status
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let statusClickMonitor {
            NSEvent.removeMonitor(statusClickMonitor)
            self.statusClickMonitor = nil
        }
        scene.controller?.onStatusChange = nil
        statusPopover.contentViewController = nil
    }

    @objc private func revealSave() {
        guard let loadFailure else { return }
        NSWorkspace.shared.activateFileViewerSelecting([loadFailure.url])
    }

    @objc private func toggleVisibility(_ sender: NSMenuItem) {
        if view.scene != nil {
            stopMonitoringMouse()
            scene.cancelMouseInteraction()
            scene.controller?.suspend()
            window.ignoresMouseEvents = true
            window.orderOut(nil)
            // orderOut скрывает панель, но SpriteKit продолжает рисовать кадры.
            view.presentScene(nil)
            view.isPaused = true
            sender.title = "Показать Сенеку"
        } else {
            showOverlay()
            sender.title = "Спрятать Сенеку"
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if firstLaunch != nil {
            showSettings()
            return
        }
        startOverlay()
    }

    private func startOverlay(firstMeeting: Bool = false) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [
            .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .canJoinAllApplications,
        ]
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true

        view.allowsTransparency = true
        window.contentView = view
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        placeOverlay()

        if scene.fps > 0 {
            view.preferredFramesPerSecond = scene.fps
        }
        if scene.fps == 60 {
            let move = SKAction.moveBy(x: 128, y: 0, duration: 2)
            scene.pet.run(.repeatForever(.sequence([move, move.reversed()])))
        }
        let target = UserDefaults.standard.string(forKey: "OverlayWalkTo").flatMap(Double.init)
        scene.controller?.start(walkingTo: target, firstMeeting: firstMeeting)
        showOverlay()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationDidChangeScreenParameters(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemWillSleep(_:)),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemDidWake(_:)),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(systemDidWake(_:)), name: name, object: nil)
        }
    }

    @objc private func applicationActivated(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication, app.activationPolicy == .regular, app != .current
        else { return }
        scene.controller?.applicationChanged()
    }

    @objc private func systemWillSleep(_ notification: Notification) {
        scene.controller?.systemWillSleep()
    }

    @objc private func systemDidWake(_ notification: Notification) {
        if notification.name == .NSSystemTimeZoneDidChange {
            NSTimeZone.resetSystemTimeZone()
        }
        scene.controller?.systemDidWake(
            clockChanged: notification.name != NSWorkspace.didWakeNotification)
    }

    private func showOverlay() {
        scene.controller?.resume()
        view.presentScene(scene)
        window.orderFrontRegardless()
        scene.updateMouseTarget()
        scene.requestFrame()

        // Пока панель неактивна, движения даже над котом могут приходить глобально.
        let mouseEvents: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp,
        ]
        mouseMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak scene] event in
                scene?.handleMouseEvent(event)
            },
            NSEvent.addLocalMonitorForEvents(matching: mouseEvents.union(.leftMouseDragged)) {
                [weak scene] event in
                scene?.handleMouseEvent(event)
                return event
            },
        ].compactMap { $0 }
    }

    private func stopMonitoringMouse() {
        for monitor in mouseMonitors { NSEvent.removeMonitor(monitor) }
        mouseMonitors.removeAll()
    }

    func applicationWillTerminate(_ notification: Notification) {
        firstLaunch = nil
        statusPopover.close()
        settingsPanel?.close()
        behaviorPanel?.close()
        stopMonitoringMouse()
        scene.controller?.terminate()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        placeOverlay()
    }

    /// Пока выбранный экран отключён, Сенека живёт на основном.
    private var currentDisplay: Display? {
        let displays = displays()
        return displays.first { $0.id == scene.controller?.display } ?? displays.first
    }

    /// Кота пронесли через край. Окно едет за курсором, захват продолжается.
    private func carryPet(to point: CGPoint) {
        // У верхней кромки экрана Y курсора равен maxY, CGRect.contains отнёс бы его к соседнему.
        guard !NSMouseInRect(point, window.frame, false),
            let next = displays().first(where: { NSMouseInRect(point, $0.frame, false) })
        else { return }
        scene.controller?.saveNow(display: next.id)
        placeOverlay(carrying: true)
    }

    private func placeOverlay(carrying: Bool = false) {
        guard let screen = currentDisplay else { return }
        // Окно уехало не вслед за рукой, поэтому кот и мячик из неё выпадают.
        // У одинаковых мониторов рамка может совпасть, поэтому сверяем и сам экран.
        if !carrying, occupiedDisplay != screen.id || window.frame != screen.frame {
            scene.cancelMouseInteraction()
        }
        occupiedDisplay = screen.id
        window.setFrame(screen.frame, display: true)
        let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        if let controller = scene.controller {
            controller.place(in: visible, screenWidth: screen.frame.width)
            scene.playArea = visible
        } else {
            scene.pet.position = CGPoint(x: visible.midX, y: visible.minY)
        }
        scene.updateMouseTarget()
        scene.requestFrame()
        if let settingsHost {
            let hadChoice = settingsHost.rootView.offersDisplays
            settingsHost.rootView.displays = displays()
            settingsHost.rootView.currentDisplay = screen.id
            // Строка «Экран» появилась или исчезла, а высоту окна SwiftUI сам не меняет.
            if settingsHost.rootView.offersDisplays != hadChoice {
                settingsPanel?.setContentSize(settingsHost.view.fittingSize)
            }
        }
    }
}

private final class OverlayView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class OverlayScene: SKScene {
    let fps: Int
    let pet: PetSprite
    var controller: PetController?
    /// Получает точку рабочего стола, пока кот в руке. Может перенести окно на другой экран.
    var onCarry: ((CGPoint) -> Void)?
    private var firstUpdate = true
    private var receivedFrame = false
    private(set) var frameCheck: DispatchWorkItem?
    private var heldButtons: Set<Int> = []
    private(set) var ball: Ball?
    var playArea: CGRect = .zero {
        didSet {
            guard playArea != oldValue, let ball else { return }
            ball.resize(to: playArea)
            updateWalls()
        }
    }

    private func updateWalls() {
        physicsBody = ball == nil ? nil : SKPhysicsBody(edgeLoopFrom: playArea)
        physicsBody?.restitution = Ball.restitution
        physicsBody?.friction = Ball.friction
    }

    func apply(_ action: PetCommand.Ball?) {
        if let action {
            if action == .carry, ball == nil { addBall() }
            ball?.apply(action)
            followMouth()
        } else {
            removeBall()
        }
        requestFrame()
    }

    func followMouth() {
        guard let ball, ball.isCarried else { return }
        ball.node.position = pet.convert(pet.mouth, to: self)
    }

    override func didEvaluateActions() {
        followMouth()
    }

    private func addBall() {
        guard let toy = Ball(in: playArea, near: pet.position, size: pet.petSize) else { return }
        ball = toy
        addChild(toy.node)
        updateWalls()
    }

    private func removeBall() {
        ball?.node.removeFromParent()
        ball = nil
        updateWalls()
    }

    func toggleBall() {
        if ball != nil {
            removeBall()
        } else {
            addBall()
        }
        controller?.ballChanged()
        updateMouseTarget()
        requestFrame()
    }

    override func didSimulatePhysics() {
        guard let ball, ball.isMoving else { return }
        ball.settleIfNeeded()
        if !ball.isMoving { controller?.ballChanged() }
    }

    init(pet: PetSprite, fps: Int = 0) {
        self.pet = pet
        self.fps = fps
        super.init(size: CGSize(width: 1, height: 1))
        addChild(pet)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMove(to view: SKView) {
        firstUpdate = true
        pet.resumeTimedClip()
    }

    override func willMove(from view: SKView) {
        pet.pauseTimedClip()
        stopFrameCheck()
    }

    func requestFrame() {
        guard let view else { return }
        view.isPaused = false
        guard fps <= 0, frameCheck == nil else { return }
        scheduleFrameCheck()
    }

    // Иногда SKView снимает флаг паузы, но кадры так и не приходят.
    // Проверяем прогресс только до следующей штатной паузы или скрытия.
    private func scheduleFrameCheck(after delay: TimeInterval = 0.25) {
        receivedFrame = false
        let check = DispatchWorkItem { [weak self] in
            guard let self, let view else { return }
            if receivedFrame {
                scheduleFrameCheck()
            } else {
                view.isPaused = true
                view.isPaused = false
                // Если отрисовка долго недоступна, повторяем попытки реже.
                scheduleFrameCheck(after: min(2, delay * 2))
            }
        }
        frameCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
    }

    private func stopFrameCheck() {
        frameCheck?.cancel()
        frameCheck = nil
    }

    override func update(_ currentTime: TimeInterval) {
        controller?.update(at: currentTime)
    }

    var cursorPosition: CGPoint? {
        guard let view, let window = view.window else { return nil }
        return convertPoint(
            fromView: view.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func localPoint(_ event: NSEvent) -> CGPoint? {
        guard let view, let window = view.window else { return nil }
        guard event.window === window else {
            // У глобального события нет координат в нашей панели. Чужие клики не ловим.
            return event.type == .mouseMoved ? cursorPosition : nil
        }
        return convertPoint(fromView: view.convert(event.locationInWindow, from: nil))
    }

    /// Берём координаты рабочего стола: окно могло переехать уже после этого события.
    private func dragPoint(_ event: NSEvent) -> CGPoint? {
        guard let view, let window = view.window, event.window === window,
            let point = event.cgEvent?.unflippedLocation
        else { return localPoint(event) }
        if controller?.simulation.isHeld == true { onCarry?(point) }
        return convertPoint(
            fromView: view.convert(window.convertPoint(fromScreen: point), from: nil))
    }

    private enum MouseTarget { case ball, pet }

    private func target(at point: CGPoint) -> MouseTarget? {
        guard frame.contains(point) else { return nil }
        if ball?.hits(point) == true { return .ball }
        return pet.hits(pet.convert(point, from: self)) ? .pet : nil
    }

    func hitsPet(at point: CGPoint) -> Bool {
        target(at: point) == .pet
    }

    func handleMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            controller?.endStroke()
            let repeated = !heldButtons.insert(event.buttonNumber).inserted
            if event.type == .leftMouseDown {
                // После пропущенного mouseUp следующее нажатие может опередить mouseMoved.
                if repeated { endDrag(at: nil, time: event.timestamp) }
                guard let point = localPoint(event) else { return }
                switch target(at: point) {
                case .ball:
                    ball?.pickUp(at: point, time: event.timestamp)
                    controller?.ballGrabbed()
                case .pet: controller?.pickUp(at: point)
                case nil: break
                }
            }
            return
        case .leftMouseDragged:
            if let point = dragPoint(event) {
                if let ball, ball.isHeld {
                    ball.drag(to: point, time: event.timestamp)
                    controller?.updateBallLook()
                    requestFrame()
                } else {
                    controller?.drag(to: point)
                }
            }
            return
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            heldButtons.remove(event.buttonNumber)
            if event.type == .leftMouseUp {
                endDrag(at: dragPoint(event), time: event.timestamp)
            }
        case .mouseMoved:
            // После системного перетаскивания монитор может пропустить mouseUp.
            cancelMouseInteraction()
            let point = localPoint(event)
            if let point { controller?.moveCursor(at: point, in: frame) }
            if let point, hitsPet(at: point) {
                controller?.movePointer(over: point, at: event.timestamp)
            } else {
                controller?.endStroke()
            }
        default:
            return
        }
        updateMouseTarget()
    }

    func cancelMouseInteraction() {
        guard !heldButtons.isEmpty else { return }
        heldButtons.removeAll()
        endDrag(at: nil, time: 0)
    }

    private func endDrag(at point: CGPoint?, time: TimeInterval) {
        if let ball, ball.isHeld {
            let thrown = ball.release(at: point, time: time)
            controller?.ballReleased(thrown: thrown)
            requestFrame()
        } else {
            if let point { controller?.drag(to: point) }
            controller?.release()
        }
    }

    func updateMouseTarget() {
        // Сохраняем получателя до отпускания последней кнопки, даже если кот ушёл.
        guard heldButtons.isEmpty, let window = view?.window, let point = cursorPosition else {
            return
        }
        let ignore = target(at: point) == nil
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
    }

    override func didFinishUpdate() {
        receivedFrame = true
        // Силуэт под неподвижным курсором может измениться.
        updateMouseTarget()
        // Если остановить SKView на первом обновлении, он иногда не возобновляет отрисовку.
        if firstUpdate {
            firstUpdate = false
            return
        }
        if fps <= 0 && !pet.hasActions() && controller?.needsUpdate != true
            && ball?.isMoving != true
        {
            stopFrameCheck()
            view?.isPaused = true
        }
    }
}
