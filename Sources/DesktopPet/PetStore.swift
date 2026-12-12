import Foundation
import PetCore

struct PetStore {
    enum LoadError: Error {
        case olderVersion(Int)
        case newerVersion(Int)
        case corrupt
        case unreadable
    }

    private struct Header: Decodable {
        let version: Int
    }

    let url: URL

    struct Session {
        let store: PetStore
        let saved: PetState?
    }

    // Спрайт и симуляция должны стартовать из одного снимка.
    func open() throws(LoadError) -> Session {
        do {
            return Session(store: self, saved: try load())
        } catch {
            NSLog("Не удалось загрузить состояние Сенеки: %@", String(describing: error))
            if let reason = error as? LoadError { throw reason }
            if error is DecodingError { throw .corrupt }
            throw .unreadable
        }
    }

    func load() throws -> PetState? {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            // У другой версии может не быть ни одного из ожидаемых полей, кроме version.
            let header = try decoder.decode(Header.self, from: data)
            if header.version < PetState.currentVersion {
                throw LoadError.olderVersion(header.version)
            }
            if header.version > PetState.currentVersion {
                throw LoadError.newerVersion(header.version)
            }
            return try decoder.decode(PetState.self, from: data)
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
