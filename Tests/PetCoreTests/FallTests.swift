import Testing

@testable import PetCore

@Test func fallAcceleratesIndependentlyOfFrameRate() {
    var fall = Fall()
    let first = fall.advance(from: 600, by: 0.25, floor: 40)
    let second = fall.advance(from: first.y, by: 0.25, floor: 40)
    #expect(!first.landed && !second.landed)
    #expect(first.y - second.y > 600 - first.y)
    var single = Fall()
    #expect(single.advance(from: 600, by: 0.5, floor: 40).y == second.y)
}

@Test func fallStopsAtCurrentFloor() {
    var fall = Fall()
    #expect(fall.advance(from: 100, by: -1, floor: 20).y == 100)
    let end = fall.advance(from: 100, by: 5, floor: 35)
    #expect(end.landed)
    #expect(end.y == 35)
    #expect(fall.advance(from: 35, by: 0, floor: 35).landed)
}
