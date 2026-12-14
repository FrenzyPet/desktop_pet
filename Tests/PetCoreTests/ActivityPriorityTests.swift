import Testing

@testable import PetCore

private let floor = WorldEvent.place(
    facingLeft: 50...920, facingRight: 80...950, vertical: 20...400, center: 500)
private let stand = PetCommand.Animation.transition(from: .sit, to: .walk)
private let sit = PetCommand.Animation.transition(from: .walk, to: .sit)
private let purr = PetCommand.Animation.idleClip("purr")
private let timer = WorldEvent.idlePauseFinished(localHour: 12)

@Test func onlyHigherPriorityCanInterruptAnOpenStep() {
    // Один и тот же клип может входить в разные сценарии.
    let order: [Activity.Priority] = [.quiet, .play, .hunt, .petting, .meal, .pickup]
    for (index, current) in order.dropLast().enumerated() {
        let activity = Activity(current, .idleClip("earTwitch"))
        for (other, request) in order.enumerated() {
            #expect(activity.canBeInterrupted(by: request) == (other > index))
        }
    }
}

@Test func identicalStepsKeepThePriorityOfTheirScenario() throws {
    let path = Walk(from: 500, to: 620)
    var stroll = Activity.stroll(path)
    var leaving = Activity.care(.walkAway(path), from: .sit)
    var meal = Activity.care(.meal(path), from: .sit)
    for animation in [stand, .pose(.walk)] {
        #expect(stroll.priority == .quiet)
        #expect(leaving.priority == .petting)
        #expect(meal.priority == .meal)
        for activity in [stroll, leaving, meal] {
            #expect(activity.step.animation == animation)
            #expect(activity.canBeInterrupted(by: .pickup))
            #expect(!activity.canBeInterrupted(by: .petting))
        }
        #expect(stroll.canBeInterrupted(by: .meal))
        #expect(leaving.canBeInterrupted(by: .meal))
        #expect(!meal.canBeInterrupted(by: .meal))
        stroll = try #require(stroll.next)
        leaving = try #require(leaving.next)
        meal = try #require(meal.next)
    }
    #expect(stroll.step.animation == sit && leaving.step.animation == sit)
    #expect(!stroll.canBeInterrupted(by: .meal))
    #expect(meal.step.animation == .eat)
    #expect(meal.canBeInterrupted(by: .pickup))
}

@Test func mealTakesOverStandUpWithoutRestartingItOrAcceptingAnotherMeal() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.2, mood: 0.5)))
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    _ = send(floor)
    #expect(send(.start(walkingTo: 900)).contains(.play(stand)))
    #expect(pet.canFeed && !pet.canPet)
    #expect(send(.feed) == [.bowl(.init(x: 620, y: 20, facesLeft: false))])
    func checkMealIsProtected() {
        #expect(!pet.canFeed && !pet.canPet)
        #expect(send(.feed).isEmpty)
        #expect(send(.pet).isEmpty)
        #expect(send(timer).isEmpty)
        #expect(pet.sleep.needs == Needs(satiety: 0.2, mood: 0.5))
    }
    checkMealIsProtected()
    #expect(send(.animationFinished(stand)) == [.play(.pose(.walk)), .schedule(.frame)])
    checkMealIsProtected()
    #expect(send(.frame(delta: 3)).contains(.play(.eat)))
    checkMealIsProtected()
    #expect(send(.animationFinished(.eat)).contains(.bowl(nil)))
    #expect(pet.sleep.needs == Needs(satiety: 1, mood: 0.5))
    #expect(pet.canFeed && pet.canPet)
}

@Test func pickupReplacesMealAndPurrWithoutResumingEitherAfterLanding() {
    var pet = PetSimulation(sleep: SleepCycle(needs: Needs(satiety: 0.2, mood: 0.5)))
    var rng = TestRandom()
    func send(_ event: WorldEvent) -> [PetCommand] {
        pet.handle(event, elapsed: 0, using: &rng)
    }

    _ = send(floor)
    _ = send(.start(walkingTo: nil))
    #expect(send(.pet).contains(.play(purr)))
    #expect(send(.pet).isEmpty)
    #expect(send(.feed).contains(.play(stand)))
    #expect(send(.animationFinished(purr)).isEmpty)
    #expect(send(.pickUp(x: 505, y: 25)) == [.bowl(nil), .play(.pose(.held)), .schedule(.none)])
    #expect(send(.animationFinished(stand)).isEmpty)
    // Повторный захват не должен сдвинуть точку, за которую держим кота.
    #expect(send(.pickUp(x: 515, y: 35)).isEmpty)
    #expect(send(.drag(x: 605, y: 105)) == [.position(x: 600, y: 100, facesLeft: false)])
    #expect(send(.release).contains(.play(.pose(.fall))))
    #expect(send(.feed).isEmpty && send(.pet).isEmpty)
    let land = PetCommand.Animation.transition(from: .fall, to: .sit)
    #expect(send(.frame(delta: 1)).contains(.play(land)))
    #expect(send(.feed).isEmpty && send(.pet).isEmpty)
    #expect(send(.animationFinished(land)).contains(.play(.pose(.sit))))
    #expect(send(.animationFinished(.eat)).isEmpty)
    #expect(pet.sleep.needs == Needs(satiety: 0.2, mood: 0.6))
    #expect(send(timer).contains(.play(.idleClip("hungry_stare"))))
}
