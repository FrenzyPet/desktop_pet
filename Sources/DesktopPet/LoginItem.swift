import Foundation
import Observation
import ServiceManagement

@MainActor
protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

/// Выбор живёт только до закрытия окна. Источник состояния — macOS.
@MainActor
@Observable
final class LoginPreference {
    private let item: any LoginItem
    private(set) var status: SMAppService.Status
    var enabled: Bool

    init(item: any LoginItem) {
        self.item = item
        let status = item.status
        self.status = status
        enabled = status == .enabled
    }

    func refresh() {
        let current = item.status
        guard current != status else { return }
        status = current
        enabled = current == .enabled
    }

    func apply() -> Bool {
        guard enabled != (status == .enabled) else { return true }
        let requested = enabled
        refresh()
        do {
            // У свежей сборки с подписью ad-hoc до первой регистрации бывает .notFound.
            if requested && (status == .notRegistered || status == .notFound) {
                try item.register()
            } else if !requested && status == .enabled {
                try item.unregister()
            }
        } catch {
            NSLog("Не удалось изменить автозапуск Сенеки: %@", String(describing: error))
        }
        status = item.status
        enabled = status == .enabled
        return enabled == requested
    }
}
