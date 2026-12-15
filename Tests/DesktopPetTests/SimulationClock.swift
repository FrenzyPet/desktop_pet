import Foundation
import PetCore

@testable import DesktopPet

extension PetController.EventTime {
    init(total: Double, awake: Double) {
        self.init(
            total: total, awake: awake,
            local: LocalTime(
                date: Date(timeIntervalSinceReferenceDate: 12 * 3600 + total), zone: .gmt))
    }

    static func noon() -> Self { Self(total: 0, awake: 0) }
}
