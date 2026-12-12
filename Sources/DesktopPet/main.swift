import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // без иконки в Dock

let overlay = Overlay()
app.delegate = overlay

let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
statusItem.button?.title = "🐾"
let menu = NSMenu()
menu.addItem(
    NSMenuItem(title: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
statusItem.menu = menu

app.run()
