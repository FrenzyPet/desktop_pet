import AppKit
import PetCore
import ServiceManagement

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // без иконки в Dock

let overlay: Overlay
do {
    let defaults = UserDefaults.standard
    let store = PetStore(
        url: URL.applicationSupportDirectory.appending(path: "DesktopPet/state.json"))
    let previewClip = defaults.string(forKey: "OverlayClip")
    let fps = defaults.integer(forKey: "OverlayFPS")
    // Предпросмотр и замеры сохранение не трогают, их можно запускать рядом с Сенекой.
    if previewClip == nil, fps <= 0, !store.lock() {
        let alert = NSAlert()
        alert.messageText = "Сенека уже здесь"
        alert.informativeText = "Чтобы открыть эту копию, сначала закрой другую через 🐾 → «Выйти»."
        app.activate()
        alert.runModal()
        exit(EXIT_SUCCESS)
    }
    overlay = try Overlay(
        store: store,
        loginItem: Bundle.main.bundleURL.pathExtension == "app" ? SMAppService.mainApp : nil,
        previewClip: previewClip, fps: fps, coat: defaults.string(forKey: "OverlayCoat"),
        eyes: defaults.string(forKey: "OverlayEyes"), flip: defaults.bool(forKey: "OverlayFlip"),
        previewMood: defaults.string(forKey: "OverlayMood").flatMap(Mood.init(rawValue:)))
} catch {
    NSLog("Не удалось загрузить спрайты Сенеки: %@", String(describing: error))
    exit(EXIT_FAILURE)
}
app.delegate = overlay

let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
statusItem.button?.title = "🐾"
statusItem.menu = overlay.makeMenu(relativeTo: statusItem.button)

app.run()
