import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

private let moods: [Mood] = [.serene, .content, .bored, .hungry, .sleepy, .aloof]

@MainActor
@Test func moodChangesOnlyTheTailInEveryFrame() throws {
    let pet = try PetSprite(coat: "silver", eyes: "green")
    // Берём кадры из клипов, чтобы заметить пропуск любого индекса в tails.
    let names = [
        "sit", "walk", "standUp", "sitDown", "blink", "tailTwitch", "earTwitch", "hide",
        "hungry_stare", "aloof", "purr", "eat", "yawn", "stretch", "wash", "lieDown",
        "slowBlink", "longLook", "observe", "request",
    ]
    func silhouette(_ columns: Range<Int>) -> [Bool] {
        columns.flatMap { x in
            (0..<pet.manifest.height).map { y in
                pet.hits(CGPoint(x: x - pet.manifest.pivot.x, y: y))
            }
        }
    }
    var checked = Set<Int>()
    for name in names {
        let clip = try #require(pet.manifest.clips[name])
        for frame in clip.frames where checked.insert(frame.index).inserted {
            pet.tail = nil
            pet.show(frame)
            let body = silhouette(18..<pet.manifest.width)
            let count = silhouette(0..<18).count { $0 }
            var tails = Set<[Bool]>()
            for mood in moods {
                pet.tail = mood.tail
                let tail = silhouette(0..<18)
                #expect(tail.count { $0 } == count, "Кадр \(frame.index), \(mood)")
                #expect(silhouette(18..<pet.manifest.width) == body, "Кадр \(frame.index), \(mood)")
                #expect(pet.texture?.filteringMode == .nearest)
                tails.insert(tail)
            }
            // По пути к общей позе loaf различия между настроениями постепенно исчезают.
            if name != "lieDown" {
                #expect(tails.count == moods.count, "Клип \(name), кадр \(frame.index)")
            }
        }
    }
}

@MainActor
@Test func tailSettlesGraduallyBetweenSitAndLoaf() throws {
    let pet = try PetSprite()
    let clips = pet.manifest.clips
    let frames = try #require(clips["lieDown"]?.frames)
    try #require(frames.count == 4)
    #expect(frames.first?.index == clips["sit"]?.frames.first?.index)
    #expect(frames.last?.index == clips["loaf"]?.frames.first?.index)
    let down = frames.map(\.index)
    let up = Array(down.reversed())
    #expect(clips["curlUp"]?.frames.prefix(down.count).map(\.index) == down)
    #expect(clips["sitUp"]?.frames.map(\.index) == up)
    #expect(clips["wakeUp"]?.frames.suffix(up.count).map(\.index) == up)

    // В каждом следующем кадре хвост смещается на пиксель вправо.
    // Сравниваем высоту одних и тех же столбцов от кончика до изгиба.
    var sitting: [Mood: [Int]] = [:]
    for (step, frame) in frames.enumerated() {
        pet.show(frame)
        func contour(_ tail: Mood.Tail?) throws -> [Int] {
            pet.tail = tail
            return try (2...12).map { x in
                let localX = x + step - pet.manifest.pivot.x
                return try #require(
                    (0..<pet.manifest.height).first {
                        pet.hits(CGPoint(x: localX, y: $0))
                    })
            }
        }
        let base = try contour(nil)
        for mood in moods {
            let offsets = zip(try contour(mood.tail), base).map(-)
            if step == 0 {
                sitting[mood] = offsets
                continue
            }
            let remaining = 1 - Double(step) / Double(frames.count - 1)
            let expected = try #require(sitting[mood]).map {
                Int((Double($0) * remaining).rounded())
            }
            #expect(offsets == expected, "Кадр \(frame.index), \(mood)")
        }
    }
}

@MainActor
@Test(arguments: ["sit", "walk"])
func moodChangePreservesPlayback(clip: String) throws {
    let pet = try PetSprite()
    try pet.play(clip)
    let action = pet.action(forKey: "clip")
    for mood in moods {
        pet.tail = mood.tail
        #expect(pet.action(forKey: "clip") === action)
    }
    #expect(pet.hasActions() == (clip == "walk"))
}

@MainActor
@Test func hungerUpdatesRestingTailWithoutRestartingIdlePause() throws {
    _ = NSApplication.shared
    let pet = try PetSprite()
    var time = 0.0
    var ticks: [DispatchWorkItem] = []
    let date = PetController.EventTime.noon().local.date
    let saved = PetState(sleep: SleepCycle(needs: Needs(satiety: 0.30001)), savedAt: date)
    let controller = PetController(
        pet: pet,
        session: .init(
            store: PetStore(url: URL.temporaryDirectory.appending(path: UUID().uuidString)),
            saved: saved),
        schedule: { _, work in ticks.append(work) },
        now: { .init(total: time, awake: time) })
    controller.start(walkingTo: nil)
    #expect(pet.tail == .relaxed)
    let before = pet.texture
    let pause = try #require(ticks.last)
    time = 3
    #expect(controller.currentStatus().state == .hungry)
    #expect(pet.tail == .hooked && pet.texture !== before)
    #expect(ticks.last === pause && !pause.isCancelled && !pet.hasActions())
    let hungry = pet.texture
    pause.perform()
    #expect(pet.texture === hungry)
}

@MainActor
@Test func previewMoodChangesTailWithoutStartingSimulation() throws {
    _ = NSApplication.shared
    let preview = try Overlay(previewClip: "sit", flip: true, previewMood: .sleepy)
    let pet = preview.scene.pet
    #expect(preview.scene.controller == nil && pet.tail == .resting)
    #expect(pet.xScale < 0 && !pet.hasActions())
    #expect(pet.hits(CGPoint(x: -36, y: 3)))
    #expect(!pet.hits(CGPoint(x: -36, y: 13)))
    try pet.play("sleep")
    let sleeping = pet.texture
    pet.tail = Mood.hungry.tail
    #expect(pet.texture === sleeping)
}

@Test func rejectsTailThatWouldClipOrMoveIntoPaws() throws {
    let mask = try #require(
        CGContext(
            data: nil, width: 1, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // Верхние три строки — исходный кадр, нижние три — место для варианта.
    mask.fill(CGRect(x: 0, y: 4, width: 1, height: 1))
    for shift in [-1, 2] {
        let manifest = AnimationManifest(
            sheet: "test.png", width: 1, height: 3, pivot: .init(x: 0, y: 0),
            poses: [], transitions: [:], clips: [:],
            tails: [.init(indices: [0], minY: 1, offsets: ["raised": [shift]])])
        #expect(throws: SpriteError.invalidTail) {
            try manifest.appendTails(to: mask, originalHeight: 3)
        }
    }
}
