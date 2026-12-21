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
    private let name: String
    private var player: AVAudioPlayer?

    init(_ name: String) {
        self.name = name
    }

    func makePlayer() throws -> AVAudioPlayer {
        guard
            let url = Bundle.module.url(
                forResource: name, withExtension: "wav", subdirectory: "Sounds")
        else { throw CocoaError(.fileNoSuchFile) }
        return try AVAudioPlayer(contentsOf: url)
    }

    func prepare() {
        do {
            if player == nil { player = try makePlayer() }
            player?.prepareToPlay()
        } catch {
            NSLog("Не удалось загрузить звук %@: %@", name, String(describing: error))
        }
    }

    func play() {
        if player == nil { prepare() }
        guard let player else { return }
        player.currentTime = 0
        if !player.play() {
            self.player = nil
            NSLog("Не удалось воспроизвести звук %@", name)
        }
    }

    func stop() {
        player?.stop()
    }
}
