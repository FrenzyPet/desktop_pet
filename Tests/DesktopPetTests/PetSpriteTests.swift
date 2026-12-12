import SpriteKit
import Testing

@testable import DesktopPet
@testable import PetCore

@MainActor
@Test(arguments: Set(IdleRoutine.steps.map(\.clip)).sorted())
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
