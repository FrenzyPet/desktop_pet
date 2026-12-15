import Foundation
import Testing

@testable import PetCore

@Test func needsAfterSixHoursAwakeWithoutCare() {
    var needs = Needs()
    #expect(needs == Needs(satiety: 1, energy: 1, mood: 1))
    needs.advance(by: 6 * 3600, sleeping: false)
    #expect(abs(needs.satiety - 0.85) < 1e-12)
    #expect(abs(needs.energy - 0.40) < 1e-12)
    #expect(abs(needs.mood - 0.70) < 1e-12)
}

@Test func needsDecayIndependentlyOfTickSize() {
    var single = Needs(satiety: 0.1, energy: 0.8, mood: 0.5)
    var stepped = single
    single.advance(by: 3600, sleeping: false)
    for _ in 0..<120 {
        stepped.advance(by: 30, sleeping: false)
    }
    #expect(abs(single.satiety - 0.075) < 1e-12 && abs(stepped.satiety - single.satiety) < 1e-12)
    #expect(abs(single.energy - 0.7) < 1e-12)
    #expect(abs(single.mood - 0.45) < 1e-12)
    #expect(abs(stepped.energy - single.energy) < 1e-12)
    #expect(abs(stepped.mood - single.mood) < 1e-12)
}

@Test func needsIgnoreInvalidIntervals() {
    let initial = Needs(satiety: 0.2, energy: 0.5, mood: 0.8)
    for seconds in [0.0, -3600, .nan, .infinity, -.infinity] {
        var needs = initial
        needs.advance(by: seconds, sleeping: false)
        #expect(needs == initial)
    }
}

@Test func needsClampInitialLevels() {
    let needs = Needs(satiety: -0.5, energy: 1.5, mood: .nan)
    #expect(needs == Needs(satiety: 0, energy: 1, mood: 0))
}

@Test func needsStayInRangeWhenDecoded() throws {
    let data = Data(#"{"satiety":1.5,"energy":-0.1,"mood":0.6}"#.utf8)
    let needs = try JSONDecoder().decode(Needs.self, from: data)
    #expect(needs == Needs(satiety: 1, energy: 0, mood: 0.6))
    let encoded = try JSONEncoder().encode(needs)
    #expect(try JSONDecoder().decode(Needs.self, from: encoded) == needs)
}

@Test func needsNeverGoBelowZero() {
    var needs = Needs()
    needs.advance(by: 3600 * 24 * 365, sleeping: false)
    #expect(needs == Needs(satiety: 0, energy: 0, mood: 0))
}
