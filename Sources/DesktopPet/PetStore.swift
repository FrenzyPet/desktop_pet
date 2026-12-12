import Foundation
import PetCore

struct PetStore {
    enum LoadError: Error {
        case unsupportedVersion(Int)
    }

    let url: URL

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
