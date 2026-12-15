import Testing

@testable import PetCore

@Test func sixHoursWithoutFoodLeaveSenecaContent() {
    var needs = Needs()
    var mood = Mood(needs: needs)
    #expect(mood == .serene)
    needs.advance(by: 3 * 3600, sleeping: false)
    mood.update(for: needs)
    #expect(mood == .content)
    needs.advance(by: 3 * 3600, sleeping: false)
    mood.update(for: needs)
    #expect(mood == .content)
}

@Test(arguments: [
    (Mood.aloof, Needs(mood: 0.15), Needs(mood: 0.20), Needs(mood: 0.25), Mood.bored),
    (.hungry, Needs(satiety: 0.30), Needs(satiety: 0.35), Needs(satiety: 0.40), .content),
    (.sleepy, Needs(energy: 0.30), Needs(energy: 0.35), Needs(energy: 0.40), .content),
    (.bored, Needs(mood: 0.40), Needs(mood: 0.45), Needs(mood: 0.50), .content),
    (.serene, Needs(mood: 0.80), Needs(mood: 0.75), Needs(mood: 0.70), .content),
])
func moodUsesSeparateEntryAndExitThresholds(
    state: Mood, entry: Needs, between: Needs, exit: Needs, other: Mood
) {
    var mood = Mood(needs: between)
    #expect(mood == other)
    mood.update(for: entry)
    #expect(mood == state)
    mood.update(for: between)
    #expect(mood == state)
    mood.update(for: exit)
    #expect(mood == other)
    mood.update(for: between)
    #expect(mood == other)
}

@Test func serenityRequiresAllThreeNeeds() {
    for needs in [Needs(satiety: 0.7), Needs(energy: 0.7), Needs(mood: 0.7)] {
        var mood = Mood(needs: Needs())
        mood.update(for: needs)
        #expect(mood == .content)
        mood.update(for: Needs(satiety: 0.8, energy: 0.8, mood: 0.8))
        #expect(mood == .serene)
    }
}

@Test func higherPriorityMoodInterruptsBeforeRecovery() {
    var mood = Mood(needs: Needs(mood: 0.3))
    #expect(mood == .bored)
    mood.update(for: Needs(energy: 0.2, mood: 0.45))
    #expect(mood == .sleepy)
    mood.update(for: Needs(satiety: 0.2, energy: 0.35, mood: 0.3))
    #expect(mood == .hungry)
    mood.update(for: Needs(satiety: 0.35, energy: 0.2, mood: 0.3))
    #expect(mood == .hungry)
    mood.update(for: Needs(satiety: 0.35, energy: 0.2, mood: 0.1))
    #expect(mood == .aloof)
    mood.update(for: Needs(satiety: 0, energy: 0, mood: 0))
    #expect(mood == .aloof)
    mood.update(for: Needs(satiety: 0, energy: 0, mood: 0.25))
    #expect(mood == .hungry)
    mood.update(for: Needs(energy: 0, mood: 0.25))
    #expect(mood == .sleepy)
    mood.update(for: Needs())
    #expect(mood == .serene)
}

@Test func tailFollowsMoodPriorityAndHysteresis() {
    var mood = Mood(needs: Needs())
    #expect(mood.tail == .raised)
    mood.update(for: Needs(satiety: 0.6))
    #expect(mood.tail == .relaxed)
    mood.update(for: Needs(mood: 0.3))
    #expect(mood.tail == .drooping)
    mood.update(for: Needs(energy: 0.3, mood: 0.3))
    #expect(mood.tail == .resting)
    mood.update(for: Needs(satiety: 0.3, energy: 0.3))
    #expect(mood.tail == .hooked)
    mood.update(for: Needs(satiety: 0.35))
    #expect(mood.tail == .hooked)
    mood.update(for: Needs(satiety: 0.3, mood: 0.1))
    #expect(mood.tail == .stiff)
}
