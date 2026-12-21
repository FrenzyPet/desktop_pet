import SpriteKit
import Testing

@testable import DesktopPet
@testable import PetCore

private let idleClips = Set(
    IdleRoutine.steps.flatMap { step in
        [Mood.content, .hungry, .aloof].map { step.gesture.clip(for: $0) }
    })

@MainActor
@Test(
    arguments: idleClips.sorted() + [
        "yawn", "stretch", "wash", "scratch", "sulk", "bowlTap", "bowlMeow",
    ])
func idleMotionReturnsToSit(_ name: String) throws {
    let pet = try PetSprite()
    let sit = try #require(pet.manifest.clips["sit"]?.frames.first?.index)
    let clip = try #require(pet.manifest.clips[name])
    #expect(!clip.loop)
    #expect(clip.frames.first?.index == sit)
    #expect(clip.frames.contains { $0.index != sit })
    #expect(clip.frames.last?.index == sit)
}

@MainActor
@Test func fetchKeepsTheWalkingStrideAtItsFasterFrameRate() throws {
    let clips = try PetSprite().manifest.clips
    let walk = try #require(clips["walk"])
    let fetch = try #require(clips["fetch"])
    try #require(walk.frames.map(\.index) == fetch.frames.map(\.index))
    for (normal, carrying) in zip(walk.frames, fetch.frames) {
        // За одинаковый кадр лапы должны пройти одно и то же расстояние.
        let walkDistance = Walk.speed * Double(normal.ms) / 1000
        let fetchDistance = Walk.fetchSpeed * Double(carrying.ms) / 1000
        #expect(abs(walkDistance - fetchDistance) < 0.001)
    }
}

@MainActor
@Test(arguments: ["walk", "run", "chase", "fetch"])
func resizingMidStrideKeepsThePoseAndChangesTheCadence(name: String) throws {
    _ = NSApplication.shared
    let renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
    let pet = try PetSprite()
    let scene = OverlayScene(pet: pet)
    renderer.scene = scene
    try pet.play(name)
    let frames = try #require(pet.manifest.clips[name]?.frames)
    let cycle = Double(frames.reduce(0) { $0 + $1.ms }) / 1000
    var time = 1.0
    let tick = 1.0 / 120
    func advance() {
        time += tick
        renderer.update(atTime: time)
    }
    let first = pet.texture
    for _ in 0..<120 where pet.texture === first { advance() }
    let pose = try #require(pet.texture)
    try #require(pose !== first)
    for size in [PetSize.small, .large, .regular] {
        pet.petSize = size
        advance()
        #expect(pet.texture === pose)
        let start = time
        let duration = cycle * size.scale / PetSize.regular.scale
        for _ in frames {
            let previous = pet.texture
            while pet.texture === previous && time - start < duration + 2 * tick { advance() }
            try #require(pet.texture !== previous)
        }
        #expect(pet.texture === pose)
        #expect(abs(time - start - duration) <= 2 * tick)
    }
}

@MainActor
@Test func runningLiftsBothTheSpriteAndItsClickMask() throws {
    let pet = try PetSprite(coat: "silver", eyes: "green")
    let manifest = pet.manifest
    let takeoff = try #require(manifest.transitions["sit"]?["run"])
    let landing = try #require(manifest.transitions["run"]?["sit"])
    let sit = manifest.clips["sit"]?.frames.first?.index
    #expect(manifest.clips[takeoff]?.frames.first?.index == sit)
    #expect(manifest.clips[landing]?.frames.last?.index == sit)
    let run = try #require(manifest.clips["run"])
    #expect(run.loop && run.frames.contains { ($0.lift ?? 0) > 0 })
    let walk = try #require(manifest.clips["walk"])
    #expect(Set(run.frames.map(\.index)).isDisjoint(with: walk.frames.map(\.index)))
    try pet.play("run")
    for frame in run.frames {
        let lift = frame.lift ?? 0
        func silhouette(above floor: Int) -> [Bool] {
            (0..<manifest.height).flatMap { y in
                (0..<manifest.width).map { x in
                    pet.hits(CGPoint(x: x - manifest.pivot.x, y: y + floor))
                }
            }
        }
        // Верх дуги спины выше ушей и в толчке, и в полёте.
        pet.show(.init(index: frame.index, ms: frame.ms))
        func top(_ columns: Range<Int>) -> Int? {
            (0..<manifest.height).reversed().first { y in
                columns.contains { x in
                    pet.hits(CGPoint(x: x - manifest.pivot.x, y: y))
                }
            }
        }
        let back = try #require(top(22..<38))
        let ears = try #require(top(40..<manifest.width))
        #expect(back > ears)
        let original = silhouette(above: 0)
        pet.show(frame)
        #expect(pet.frame.minY == CGFloat(lift) * pet.yScale)
        #expect(silhouette(above: lift) == original)
        try pet.play(landing)
        #expect(pet.frame.minY == CGFloat(lift) * pet.yScale)
        if lift > 0 { #expect(silhouette(above: lift) == original) }
        try pet.play("held")
        #expect(pet.frame.minY == 0)
    }
}

@MainActor
@Test func bundledAnimations() throws {
    let pet = try PetSprite()
    try pet.play("sit")
    #expect(!pet.hasActions())
    #expect(pet.texture?.filteringMode == .nearest)
    let transition = try #require(pet.manifest.transitions["sit"]?["loaf"])
    try pet.play(transition)
    #expect(pet.hasActions())
    try pet.play("loaf")
    #expect(!pet.hasActions())
    #expect(throws: SpriteError.invalidClip("missing")) { try pet.play("missing") }
}

private func manifest(
    index: Int = 0, ms: Int = 100, poses: [String] = ["sit", "loaf"], transition: String? = nil
) -> AnimationManifest {
    AnimationManifest(
        sheet: "test.png", width: 3, height: 2, pivot: .init(x: 1, y: 1),
        poses: poses, transitions: transition.map { ["sit": ["loaf": $0]] } ?? [:],
        clips: [
            "sit": .init(loop: true, frames: [.init(index: index, ms: ms)]),
            "loaf": .init(loop: true, frames: [.init(index: 3, ms: 100)]),
            "down": .init(loop: false, frames: [.init(index: 1, ms: 200)]),
        ])
}

@Test func rejectsBrokenAnimations() {
    #expect(throws: SpriteError.invalidGeometry) {
        try manifest().validate(sheetWidth: 5, sheetHeight: 4)
    }
    #expect(throws: SpriteError.invalidClip("sit")) {
        try manifest(index: 4).validate(sheetWidth: 6, sheetHeight: 4)
    }
    #expect(throws: SpriteError.invalidClip("sit")) {
        try manifest(ms: 0).validate(sheetWidth: 6, sheetHeight: 4)
    }
    #expect(throws: SpriteError.invalidPose("sit")) {
        try manifest(poses: ["loaf"]).validate(sheetWidth: 6, sheetHeight: 4)
    }
    #expect(throws: SpriteError.invalidPose("walk")) {
        try manifest(poses: ["sit", "walk"]).validate(sheetWidth: 6, sheetHeight: 4)
    }
    for name in ["missing", "loaf"] {
        #expect(throws: SpriteError.invalidTransition("sit", "loaf")) {
            try manifest(transition: name).validate(sheetWidth: 6, sheetHeight: 4)
        }
    }
}

@MainActor
@Test func displayP3TagPreservesPaletteBytes() throws {
    let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let context = try #require(
        CGContext(
            data: nil, width: 6, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let amber = try #require(
        CGColor(colorSpace: space, components: [1, 203.0 / 255, 82.0 / 255, 1]))
    context.setFillColor(amber)
    context.fill(CGRect(x: 0, y: 0, width: 6, height: 4))

    let pet = try PetSprite(
        manifest: manifest(), image: #require(context.makeImage()), colors: [0xFFCB52: 0x57E49D])
    #expect(pet.hits(.zero))
}

@MainActor
@Test func hitFollowsFramePivotAndDirection() throws {
    // В первом кадре закрашен верхний левый пиксель, в четвёртом — нижний правый.
    let context = try #require(
        CGContext(
            data: nil, width: 6, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.fill(CGRect(x: 0, y: 3, width: 1, height: 1))
    context.fill(CGRect(x: 5, y: 0, width: 1, height: 1))
    let pet = try PetSprite(
        manifest: manifest(), image: #require(context.makeImage()), colors: [0: 0])
    let scene = OverlayScene(pet: pet)
    func hits(_ x: CGFloat, _ y: CGFloat) -> Bool {
        pet.hits(pet.convert(CGPoint(x: x, y: y), from: scene))
    }
    try pet.play("sit")
    #expect(pet.frame == CGRect(x: -2, y: -2, width: 6, height: 4))
    #expect(hits(-1, 1))
    #expect(!hits(-2.01, 1))
    #expect(!hits(-1, 2))
    #expect(!hits(3, -1))
    try pet.play("loaf")
    #expect(!hits(-1, 1))
    #expect(hits(3, -1))
    pet.xScale *= -1
    #expect(!hits(3, -1))
    #expect(hits(-3, -1))
}

@MainActor
@Test(arguments: ["hungry_stare", "aloof", "sulk", "bowlTap", "bowlMeow"])
func gazePausesRenderingResumesAndFinishesOnce(_ name: String) throws {
    _ = NSApplication.shared
    let view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
    let pet = try PetSprite(coat: "silver", eyes: "green")
    let scene = OverlayScene(pet: pet)
    view.presentScene(scene)
    defer { view.presentScene(nil) }
    let frames = try #require(pet.manifest.clips[name]?.frames)
    var completions = 0
    try pet.play(name) { completions += 1 }
    let sitting = pet.texture
    for frame in frames {
        #expect(completions == 0)
        if frame.ms >= 1000 {
            let gaze = pet.texture
            #expect(gaze !== sitting)
            scene.didFinishUpdate()
            scene.didFinishUpdate()
            #expect(view.isPaused && !pet.hasActions())
            let pending = try #require(pet.pendingFrame)
            view.presentScene(nil)
            #expect(pending.isCancelled && pet.pendingFrame == nil)
            view.presentScene(scene)
            #expect(pet.texture === gaze)
        }
        let tick = try #require(pet.pendingFrame)
        tick.perform()
        tick.cancel()
    }
    #expect(completions == 1 && pet.pendingFrame == nil)
    #expect(pet.texture === sitting)
    try pet.play(name) { completions += 1 }
    let interrupted = try #require(pet.pendingFrame)
    try pet.play("purr")
    #expect(interrupted.isCancelled && pet.pendingFrame == nil)
    interrupted.perform()
    #expect(completions == 1 && pet.hasActions())
}
