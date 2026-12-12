import Foundation
import PetCore

struct PetStore {
    enum LoadError: Error {
        case unsupportedVersion(Int)
    }

    let url: URL

    struct Session {
        let store: PetStore
        let saved: PetState?
    }

    // Спрайт и симуляция должны стартовать из одного снимка.
    func open() -> Session? {
        do {
            return Session(store: self, saved: try load())
        } catch {
            // Не перезаписываем файл, который эта версия приложения не смогла прочитать.
            NSLog("Не удалось загрузить состояние Сенеки: %@", String(describing: error))
            return nil
        }
    }

    func load() throws -> PetState? {
        do {
            let state = try JSONDecoder().decode(PetState.self, from: Data(contentsOf: url))
            guard state.version == PetState.currentVersion else {
                throw LoadError.unsupportedVersion(state.version)
            }
            return state
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func save(_ state: PetState) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
