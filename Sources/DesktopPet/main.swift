import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // без иконки в Dock

let overlay: Overlay
do {
    let defaults = UserDefaults.standard
    let pet = try PetSprite(
        coat: defaults.string(forKey: "OverlayCoat"), eyes: defaults.string(forKey: "OverlayEyes"))
    if defaults.bool(forKey: "OverlayFlip") { pet.xScale *= -1 }
    let store = PetStore(
        url: URL.applicationSupportDirectory.appending(path: "DesktopPet/state.json"))
    overlay = try Overlay(
        pet: pet, previewClip: defaults.string(forKey: "OverlayClip"), store: store)
} catch {
    NSLog("Не удалось загрузить спрайты Сенеки: %@", String(describing: error))
    exit(EXIT_FAILURE)
}
app.delegate = overlay

let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
statusItem.button?.title = "🐾"
statusItem.menu = overlay.makeMenu()

app.run()
