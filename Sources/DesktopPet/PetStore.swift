import Darwin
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
    var journal: URL { url.deletingLastPathComponent().appending(path: "journal") }

    struct Session {
        let store: PetStore
        let saved: PetState?
    }

    /// Не даёт двум копиям приложения перезаписывать сохранение друг друга. Блокируем отдельный файл:
    /// `state.json` при каждой записи подменяется новым. Файл не закрываем, блокировку снимет система
    /// при завершении процесса, даже аварийном. Другие ошибки запуску не мешают.
    func lock() -> Bool {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appending(path: "state.lock").path
        return Darwin.open(path, O_CREAT | O_RDONLY | O_EXLOCK | O_NONBLOCK, 0o600) >= 0
            || errno != EWOULDBLOCK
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
            // Битая символическая ссылка читается как отсутствующий файл, но занимает путь:
            // знакомство не смогло бы записать первый снимок и повторялось бы при каждом запуске.
            if (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil {
                throw LoadError.unreadable
            }
            return nil
        }
    }

    func create(_ state: PetState) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Пока открыта примерочная, на месте сохранения может появиться другой файл.
        // Публикуем готовый JSON одним переименованием без замены существующего пути.
        let temporary = directory.appending(path: ".\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try JSONEncoder().encode(state).write(to: temporary, options: .withoutOverwriting)
        guard renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func save(_ state: PetState) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
