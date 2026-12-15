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
    var rng = TestRandom()
    pet.walk(to: left ? 0 : 500)
    #expect(pet.facesLeft == left)
    #expect(pet.animation == .transition(from: .sit, to: .walk))
    pet.advance(by: 10)
    #expect(pet.x == 200)
    #expect(pet.nextTick(using: &rng) == .none)
    pet.animationFinished(pet.animation)
    #expect(pet.animation == .pose(.walk))
    #expect(pet.nextTick(using: &rng) == .frame)
    pet.advance(by: 10)
    #expect(pet.x == (left ? 50 : 350))
    #expect(pet.animation == .transition(from: .walk, to: .sit))
    #expect(pet.nextTick(using: &rng) == .none)
    pet.animationFinished(pet.animation)
    #expect(pet.animation == .pose(.sit))
    #expect(pet.nextTick(using: &rng) != .none)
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
    pet.animationFinished(standUp)
    #expect(pet.animation == .pose(.held))
    pet.release()
    let land = pet.animation
    #expect(land == .transition(from: .fall, to: .sit))
    pet.pickUp(atX: 200, y: 60)
    pet.animationFinished(land)
    pet.walk(to: 350)
    pet.advance(by: 10)
    #expect(pet.animation == .pose(.held))
    #expect(pet.x == 200 && pet.y == 20)
}

@Test func dragPreservesOffsetAfterClampingAndDiscardsWalk() {
    var pet = placedPet()
    pet.walk(to: 0)
    pet.animationFinished(pet.animation)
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
    pet.animationFinished(pet.animation)
    pet.advance(by: 10)
    #expect(pet.animation == .pose(.sit))
    #expect(pet.x == 250 && pet.y == 20)
}

@Test func catchingInFlightResetsSpeedAndOnlyLandingRestartsIdle() {
    var pet = placedPet()
    var rng = TestRandom()
    pet.pickUp(atX: pet.x, y: pet.y)
    #expect(pet.nextTick(using: &rng) == .none)
    pet.drag(toX: 200, y: 350)
    pet.release()
    #expect(pet.nextTick(using: &rng) == .frame)
    pet.advance(by: 0.25)
    let firstDrop = 350 - pet.y
    #expect(firstDrop > 0)
    pet.pickUp(atX: pet.x, y: pet.y)
    pet.place(facingLeft: 0...200, facingRight: 0...180, vertical: 30...250, center: 100)
    #expect(pet.x == 180 && pet.y == 250)
    pet.release()
    pet.advance(by: 0.25)
    #expect(250 - pet.y == firstDrop)
    #expect(pet.nextTick(using: &rng) == .frame)
    pet.place(facingLeft: 0...200, facingRight: 0...180, vertical: 80...250, center: 100)
    pet.advance(by: 1)
    #expect(pet.y == 80)
    #expect(pet.nextTick(using: &rng) == .none)
    pet.animationFinished(pet.animation)
    #expect(pet.nextTick(using: &rng) != .none)
}

private let clipsBeforeWalk = 5...8

/// В сценариях прогулки проигрываем короткую вставку целиком за один шаг.
private func finishPause(_ pet: inout PetMotion, using rng: inout TestRandom) -> String? {
    pet.idlePauseFinished(sleep: SleepCycle(), localHour: 12, using: &rng)
    guard case .idleClip(let name) = pet.animation else { return nil }
    pet.animationFinished(pet.animation)
    return name
}

@Test(arguments: [false, true])
func pickupPreservesOnlyActualLoaf(reachedLoaf: Bool) throws {
    var pet = placedPet()
    pet.start(walkingTo: nil)
    pet.walk(to: 240, loafFor: 15)
    pet.animationFinished(pet.animation)
    pet.advance(by: 1)
    pet.animationFinished(pet.animation)
    try #require(pet.animation == .transition(from: .sit, to: .loaf))
    if reachedLoaf { pet.animationFinished(pet.animation) }

    pet.pickUp(atX: pet.x, y: pet.y)
    pet.release()
    pet.animationFinished(pet.animation)
    // При одинаковом разбросе выбор меняется только из-за недавнего отдыха.
    var rng = TestRandom(state: 2)
    for _ in 0...clipsBeforeWalk.upperBound where pet.animation == .pose(.sit) {
        _ = finishPause(&pet, using: &rng)
    }
    try #require(pet.animation == .transition(from: .sit, to: .walk))
    pet.animationFinished(pet.animation)
    pet.advance(by: 6)
    pet.animationFinished(pet.animation)
    #expect(pet.animation == (reachedLoaf ? .pose(.sit) : .transition(from: .sit, to: .loaf)))
}

@Test func idleClipWaitsForCompletionAndCanBeInterrupted() {
    var pet = placedPet()
    var rng = TestRandom()
    pet.idlePauseFinished(sleep: SleepCycle(), localHour: 12, using: &rng)
    let blink = pet.animation
    #expect(blink == .idleClip("blink"))
    #expect(pet.nextTick(using: &rng) == .none)
    pet.idlePauseFinished(sleep: SleepCycle(), localHour: 12, using: &rng)
    #expect(pet.animation == blink)
    pet.animationFinished(blink)
    guard case .after(let delay) = pet.nextTick(using: &rng) else {
        Issue.record("После моргания должна начаться новая пауза")
        return
    }
    #expect((4...6).contains(delay))
    pet.idlePauseFinished(sleep: SleepCycle(), localHour: 12, using: &rng)
    let twitch = pet.animation
    #expect(twitch == .idleClip("tailTwitch"))
    pet.pickUp(atX: pet.x, y: pet.y)
    pet.animationFinished(twitch)
    #expect(pet.animation == .pose(.held))
    #expect(pet.nextTick(using: &rng) == .none)
}

@Test func wandersBetweenRestsAndChoosesDifferentDestinations() throws {
    var pet = PetMotion()
    pet.place(facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500)
    pet.start(walkingTo: nil)
    var rng = TestRandom()
    var counts = Set<Int>()
    var distances = Set<Double>()
    var loafCount = 0
    var mayContinue = false
    var extraWalks = 0
    for _ in 0..<200 {
        var clips = 0
        for _ in 0...clipsBeforeWalk.upperBound {
            guard case .after(let pause) = pet.nextTick(using: &rng) else {
                Issue.record("Сидящий кот должен дождаться следующего тика")
                return
            }
            #expect((2...16).contains(pause))
            guard let clip = finishPause(&pet, using: &rng) else { break }
            #expect(IdleRoutine.steps.contains { $0.gesture.clip(for: .content) == clip })
            clips += 1
        }
        if clips == 0 {
            #expect(mayContinue)
            extraWalks += 1
        } else {
            #expect(clipsBeforeWalk.contains(clips))
            counts.insert(clips)
        }
        try #require(pet.animation == .transition(from: .sit, to: .walk))
        let start = pet.x
        pet.animationFinished(pet.animation)
        pet.advance(by: 6)
        let distance = abs(pet.x - start)
        #expect((96...288).contains(distance))
        #expect(pet.facesLeft == (pet.x < start))
        #expect((pet.facesLeft ? 50...920 : 80...950).contains(pet.x))
        distances.insert(distance)
        #expect(pet.animation == .transition(from: .walk, to: .sit))
        pet.animationFinished(pet.animation)
        mayContinue = clips > 0 && pet.animation == .pose(.sit)
        if pet.animation == .transition(from: .sit, to: .loaf) {
            loafCount += 1
            pet.animationFinished(pet.animation)
            try #require(pet.animation == .pose(.loaf))
            guard case .after(let seconds) = pet.nextTick(using: &rng) else {
                Issue.record("Буханка должна ждать таймера")
                return
            }
            #expect((12...30).contains(seconds))
            pet.idlePauseFinished(sleep: SleepCycle(), localHour: 12, using: &rng)
            #expect(pet.animation == .transition(from: .loaf, to: .sit))
            pet.animationFinished(pet.animation)
        }
        #expect(pet.animation == .pose(.sit))
    }
    #expect((1..<200).contains(loafCount))
    #expect((1..<20).contains(extraWalks))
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
        #expect(finishPause(&pet, using: &rng) != nil)
        #expect(pet.facesLeft == left)
        #expect(pet.x == (left ? 0 : 127))
    }

    #expect(pet.nextTick(using: &rng) != .none)
    pet.place(facingLeft: 0...96, facingRight: 32...128, vertical: 0...100, center: 64)
    for _ in 0...clipsBeforeWalk.upperBound where pet.animation == .pose(.sit) {
        _ = finishPause(&pet, using: &rng)
    }
    #expect(pet.facesLeft != left)
    #expect(pet.x == (left ? 32 : 96))
    pet.animationFinished(pet.animation)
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
            #expect(finishPause(&pet, using: &rng) != nil)
        }
        pet.pickUp(atX: pet.x, y: pet.y)
        #expect(finishPause(&pet, using: &rng) == nil)
        #expect(pet.animation == .pose(.held))
        pet.release()
        pet.animationFinished(pet.animation)
    }
    for _ in 0...clipsBeforeWalk.upperBound where pet.animation == .pose(.sit) {
        _ = finishPause(&pet, using: &rng)
    }
    #expect(pet.animation == .transition(from: .sit, to: .walk))
}

@Test func explicitTargetKeepsWanderingOffAfterArrival() {
    var pet = placedPet()
    var rng = TestRandom()
    pet.start(walkingTo: 250)
    pet.animationFinished(pet.animation)
    pet.advance(by: 2)
    pet.animationFinished(pet.animation)
    for _ in 0...clipsBeforeWalk.upperBound {
        #expect(finishPause(&pet, using: &rng) != nil)
    }
    #expect(pet.x == 250)
    #expect(pet.animation == .pose(.sit))
}
