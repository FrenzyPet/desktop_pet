import AppKit
import ColorSync

/// Подключённый экран. Рамки заданы в общих координатах рабочего стола.
struct Display {
    /// UUID переживает переподключение, а номер экрана после него может смениться.
    let id: String
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect

    /// Первым идёт основной экран.
    @MainActor static func connected() -> [Display] {
        NSScreen.screens.map { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            let number = (screen.deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
            return Display(
                id: uuid.flatMap { CFUUIDCreateString(nil, $0) as String? } ?? String(number),
                name: screen.localizedName, frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
    }
}
