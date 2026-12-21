import AVFAudio
import Foundation

@MainActor
protocol PurrPlaying {
    func play()
    func stop()
}

@MainActor
final class PurrSound: PurrPlaying {
    private var player: AVAudioPlayer?

    static func makePlayer() throws -> AVAudioPlayer {
        guard
            let url = Bundle.module.url(
                forResource: "purr", withExtension: "wav", subdirectory: "Sounds")
        else { throw CocoaError(.fileNoSuchFile) }
        return try AVAudioPlayer(contentsOf: url)
    }

    func play() {
        do {
            let sound = try player ?? Self.makePlayer()
            sound.currentTime = 0
            if sound.play() {
                player = sound
            } else {
                player = nil
                NSLog("Не удалось воспроизвести мурчание Сенеки")
            }
        } catch {
            NSLog("Не удалось загрузить мурчание Сенеки: %@", String(describing: error))
        }
    }

    func stop() {
        if player?.isPlaying == true { player?.stop() }
    }
}
