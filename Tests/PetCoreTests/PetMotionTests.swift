import Testing

@testable import PetCore

private func placedPet(facesLeft: Bool = false) -> PetMotion {
    var pet = PetMotion(facesLeft: facesLeft)
    pet.place(facingLeft: 50...320, facingRight: 80...350, vertical: 20...400, center: 200)
    return pet
}

@Test(arguments: [false, true])
func walkWaitsForTransitionsAndUsesFacingBounds(left: Bool) {
    var pet = placedPet()
    var rng = SystemRandomNumberGenerator()
    pet.walk(to: left ? 0 : 500)
    #expect(pet.facesLeft == left)
    #expect(pet.animation == .transition(from: .sit, to: .walk))
    pet.advance(by: 10)
    #expect(pet.x == 200)
    #expect(!pet.needsUpdate)
    pet.transitionFinished(pet.animation)
    #expect(pet.animation == .pose(.walk))
    #expect(pet.needsUpdate)
    pet.advance(by: 10)
    #expect(pet.x == (left ? 50 : 350))
    #expect(pet.animation == .transition(from: .walk, to: .sit))
    #expect(pet.nextIdlePause(using: &rng) == nil)
    pet.transitionFinished(pet.animation)
    #expect(pet.animation == .pose(.sit))
    #expect(pet.nextIdlePause(using: &rng) != nil)
}

@Test func noWalkPreservesFacingAndPosition() {
    var pet = placedPet(facesLeft: true)
    for target in [200, Double.nan, .infinity] {
        pet.walk(to: target)
        #expect(pet.animation == .pose(.sit))
        #expect(pet.facesLeft)
        #expect(pet.x == 200)
    }
}

@Test func pickupCancelsPendingTransitionsEvenIfTheirCompletionArrives() {
    var pet = placedPet()
    pet.walk(to: 300)
    let standUp = pet.animation
    pet.pickUp(atX: 200, y: 60)
    pet.transitionFinished(standUp)
    #expect(pet.animation == .pose(.held))
    pet.release()
    let land = pet.animation
    #expect(land == .transition(from: .fall, to: .sit))
    pet.pickUp(atX: 200, y: 60)
    pet.transitionFinished(land)
    pet.walk(to: 350)
    pet.advance(by: 10)
    #expect(pet.animation == .pose(.held))
    #expect(pet.x == 200 && pet.y == 20)
}

@Test func dragPreservesOffsetAfterClampingAndDiscardsWalk() {
    var pet = placedPet()
    pet.walk(to: 0)
    pet.transitionFinished(pet.animation)
    pet.advance(by: 1)
    pet.pickUp(atX: pet.x + 5, y: pet.y + 30)
    pet.drag(toX: 500, y: 800)
    #expect(pet.x == 320 && pet.y == 400)
    pet.drag(toX: 255, y: 330)
    #expect(pet.x == 250 && pet.y == 300)
    pet.release()
    #expect(pet.animation == .pose(.fall))
    pet.advance(by: 2)
    #expect(pet.animation == .transition(from: .fall, to: .sit))
    pet.transitionFinished(pet.animation)
    pet.advance(by: 10)
    #expect(pet.animation == .pose(.sit))
    #expect(pet.x == 250 && pet.y == 20)
}

@Test func catchingInFlightResetsSpeedAndOnlyLandingRestartsIdle() {
    var pet = placedPet()
    var rng = SystemRandomNumberGenerator()
    pet.pickUp(atX: pet.x, y: pet.y)
    #expect(pet.nextIdlePause(using: &rng) == nil)
    pet.drag(toX: 200, y: 350)
    pet.release()
    pet.advance(by: 0.25)
    let firstDrop = 350 - pet.y
    #expect(firstDrop > 0)
    pet.pickUp(atX: pet.x, y: pet.y)
    pet.place(facingLeft: 0...200, facingRight: 0...180, vertical: 30...250, center: 100)
    #expect(pet.x == 180 && pet.y == 250)
    pet.release()
    pet.advance(by: 0.25)
    #expect(250 - pet.y == firstDrop)
    #expect(pet.nextIdlePause(using: &rng) == nil)
    pet.place(facingLeft: 0...200, facingRight: 0...180, vertical: 80...250, center: 100)
    pet.advance(by: 1)
    #expect(pet.y == 80)
    #expect(pet.nextIdlePause(using: &rng) == nil)
    pet.transitionFinished(pet.animation)
    #expect(pet.nextIdlePause(using: &rng) != nil)
}

private let clipsBeforeWalk = 15...30

@Test func wandersBetweenRestsAndChoosesDifferentDestinations() throws {
    var pet = PetMotion()
    pet.place(facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500)
    pet.start(walkingTo: nil)
    var rng = TestRandom()
    var counts = Set<Int>()
    var distances = Set<Double>()
    for _ in 0..<20 {
        var clips = 0
        for _ in 0...clipsBeforeWalk.upperBound {
            let pause = try #require(pet.nextIdlePause(using: &rng))
            #expect((2...16).contains(pause))
            guard let clip = pet.idlePauseFinished(using: &rng) else { break }
            #expect(clip == "blink" || clip == "tailTwitch")
            clips += 1
        }
        #expect(clipsBeforeWalk.contains(clips))
        counts.insert(clips)
        try #require(pet.animation == .transition(from: .sit, to: .walk))
        let start = pet.x
        pet.transitionFinished(pet.animation)
        pet.advance(by: 6)
        let distance = abs(pet.x - start)
        #expect((96...288).contains(distance))
        #expect(pet.facesLeft == (pet.x < start))
        #expect((pet.facesLeft ? 50...920 : 80...950).contains(pet.x))
        distances.insert(distance)
        #expect(pet.animation == .transition(from: .walk, to: .sit))
        pet.transitionFinished(pet.animation)
    }
    #expect(counts.count > 1)
    #expect(distances.count > 1)
}

@Test(arguments: [false, true])
func wanderUsesCurrentFloorAndCountsDistanceAfterTurning(left: Bool) {
    var pet = PetMotion(facesLeft: left)
    var rng = TestRandom()
    pet.place(facingLeft: 0...95, facingRight: 32...127, vertical: 0...100, center: left ? 0 : 127)
    pet.start(walkingTo: nil)
    for _ in 0...clipsBeforeWalk.upperBound {
        #expect(pet.idlePauseFinished(using: &rng) != nil)
        #expect(pet.facesLeft == left)
        #expect(pet.x == (left ? 0 : 127))
    }

    #expect(pet.nextIdlePause(using: &rng) != nil)
    pet.place(facingLeft: 0...96, facingRight: 32...128, vertical: 0...100, center: 64)
    for _ in 0...clipsBeforeWalk.upperBound where pet.animation == .pose(.sit) {
        _ = pet.idlePauseFinished(using: &rng)
    }
    #expect(pet.facesLeft != left)
    #expect(pet.x == (left ? 32 : 96))
    pet.transitionFinished(pet.animation)
    pet.advance(by: 2)
    #expect(pet.x == (left ? 128 : 0))
    #expect(pet.animation == .transition(from: .walk, to: .sit))
}

@Test func pickupRestartsRestBeforeWandering() {
    var pet = placedPet()
    var rng = TestRandom()
    pet.start(walkingTo: nil)
    for _ in 0..<3 {
        for _ in 0..<clipsBeforeWalk.lowerBound {
            #expect(pet.idlePauseFinished(using: &rng) != nil)
        }
        pet.pickUp(atX: pet.x, y: pet.y)
        #expect(pet.idlePauseFinished(using: &rng) == nil)
        #expect(pet.animation == .pose(.held))
        pet.release()
        pet.transitionFinished(pet.animation)
    }
    for _ in 0...clipsBeforeWalk.upperBound where pet.animation == .pose(.sit) {
        _ = pet.idlePauseFinished(using: &rng)
    }
    #expect(pet.animation == .transition(from: .sit, to: .walk))
}

@Test func explicitTargetKeepsWanderingOffAfterArrival() {
    var pet = placedPet()
    var rng = TestRandom()
    pet.start(walkingTo: 250)
    pet.transitionFinished(pet.animation)
    pet.advance(by: 2)
    pet.transitionFinished(pet.animation)
    for _ in 0...clipsBeforeWalk.upperBound {
        #expect(pet.idlePauseFinished(using: &rng) != nil)
    }
    #expect(pet.x == 250)
    #expect(pet.animation == .pose(.sit))
}
