import Foundation
import PetCore

@MainActor
final class PetController {
    private let pet: PetSprite
    private var idle = IdleRoutine()
    private var rng = SystemRandomNumberGenerator()

    init(pet: PetSprite) {
        self.pet = pet
    }

    func scheduleIdleMotion() {
        let step = idle.next(using: &rng)
        // SKAction.wait держал бы рендер включённым на всю паузу.
        DispatchQueue.main.asyncAfter(deadline: .now() + step.pause) { [weak self] in
            guard let self else { return }
            do {
                try pet.play(step.clip) { [weak self] in self?.scheduleIdleMotion() }
            } catch {
                NSLog("Не удалось проиграть анимацию Сенеки: %@", String(describing: error))
            }
        }
    }
}
