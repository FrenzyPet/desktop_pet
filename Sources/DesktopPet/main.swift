import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // без иконки в Dock

let overlay: Overlay
do {
    let defaults = UserDefaults.standard
    let pet = try PetSprite(
        coat: defaults.string(forKey: "OverlayCoat"), eyes: defaults.string(forKey: "OverlayEyes"))
    try pet.play(defaults.string(forKey: "OverlayClip") ?? "sit")
    if defaults.bool(forKey: "OverlayFlip") { pet.xScale *= -1 }
    overlay = Overlay(pet: pet)
} catch {
    NSLog("Не удалось загрузить спрайты Сенеки: %@", String(describing: error))
    exit(EXIT_FAILURE)
}
app.delegate = overlay

let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
statusItem.button?.title = "🐾"
let menu = NSMenu()
menu.addItem(
    NSMenuItem(title: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
statusItem.menu = menu

app.run()
