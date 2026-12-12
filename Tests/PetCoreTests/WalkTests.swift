import Testing

@testable import PetCore

@Test(arguments: [false, true])
func walksAtSteadySpeedWithoutOvershooting(left: Bool) {
    let target = left ? 40.0 : 160.0
    let walk = Walk(from: 100, to: target)
    let floor = 0.0...200.0
    #expect(walk.facesLeft == left)
    let half = walk.advance(from: 100, by: 0.5, within: floor)
    #expect(!half.arrived)
    #expect(half.x == (left ? 76 : 124))
    let twoSteps = walk.advance(from: half.x, by: 0.5, within: floor)
    #expect(twoSteps.x == walk.advance(from: 100, by: 1, within: floor).x)
    let end = walk.advance(from: twoSteps.x, by: 10, within: floor)
    #expect(end.arrived)
    #expect(end.x == target)
}

@Test func walkStopsAtCurrentEdges() {
    for target in [-500.0, 500.0] {
        let walk = Walk(from: 100, to: target)
        let step = walk.advance(from: 100, by: 0.5, within: 0...200)
        let end = walk.advance(from: step.x, by: 1, within: 60...140)
        #expect(end.x == (target < 0 ? 60 : 140))
        #expect(end.arrived)
    }
}

@Test func walkCanStayPut() {
    let walk = Walk(from: 50, to: 100)
    for seconds in [-1.0, 0] {
        let step = walk.advance(from: 50, by: seconds, within: 0...100)
        #expect(step.x == 50)
        #expect(!step.arrived)
    }
    #expect(walk.advance(from: 50, by: 0, within: 50...50).arrived)
    #expect(Walk(from: 50, to: 50).advance(from: 50, by: 1, within: 0...100).arrived)
}
