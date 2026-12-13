import Testing

@testable import PetCore

struct TestRandom: RandomNumberGenerator {
    var state: UInt64 = 1

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1
        return state
    }
}

@Test func idleMotionsHaveUnevenPausesAndRepeat() {
    var idle = IdleRoutine()
    var rng = TestRandom()
    let cycle = IdleRoutine.steps.count
    let steps = (0..<(2 * cycle)).map { _ in
        (pause: idle.pause(using: &rng), clip: idle.nextClip(for: .content))
    }
    let clips = steps.map(\.clip)
    #expect(clips.first == "blink")
    #expect(Set(clips) == ["blink", "tailTwitch", "earTwitch"])
    #expect(clips.prefix(cycle).count { $0 == "earTwitch" } == 1)
    #expect(clips.prefix(cycle) == clips.suffix(cycle))
    #expect(steps.allSatisfy { (2...16).contains($0.pause) })
    #expect(steps.contains { $0.pause <= 3 })
    #expect(steps.contains { $0.pause >= 12 })
    #expect(steps[0].pause != steps[cycle].pause)
}

@Test(arguments: [Mood.serene, .content, .bored, .sleepy, .hungry, .aloof])
func moodChangesOnlyTwoBlinksPerCycle(mood: Mood) {
    var idle = IdleRoutine()
    let clips = IdleRoutine.steps.map { _ in idle.nextClip(for: mood) }
    let gaze = mood == .hungry ? "hungry_stare" : mood == .aloof ? "aloof" : "blink"
    #expect(
        clips == [
            gaze, "tailTwitch", "blink", "earTwitch", "tailTwitch", gaze, "blink", "tailTwitch",
        ])
}
