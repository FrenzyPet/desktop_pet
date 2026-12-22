import AVFAudio
import Foundation

@MainActor
protocol SoundPlaying {
    func prepare()
    func play()
    func stop()
}

@MainActor
final class PetSound: SoundPlaying {
    private let names: [String]
    private var player: AVAudioPlayer?

    /// Из нескольких записей при каждой подготовке берём случайную.
    init(_ names: String...) {
        self.names = names
    }

    func makePlayer() throws -> AVAudioPlayer {
        guard let name = names.randomElement(),
            let url = Bundle.module.url(
                forResource: name, withExtension: "wav", subdirectory: "Sounds")
        else { throw CocoaError(.fileNoSuchFile) }
        return try AVAudioPlayer(contentsOf: url)
    }

    func prepare() {
        do {
            if player == nil || names.count > 1 { player = try makePlayer() }
            player?.prepareToPlay()
        } catch {
            NSLog(
                "Не удалось загрузить звук %@: %@", names.joined(separator: ", "),
                String(describing: error))
        }
    }

    func play() {
        if player == nil { prepare() }
        guard let player else { return }
        player.currentTime = 0
        if !player.play() {
            self.player = nil
            NSLog("Не удалось воспроизвести звук %@", names.joined(separator: ", "))
        }
    }

    func stop() {
        player?.stop()
    }
}
