import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
@Test(arguments: ["sit", "loaf", "walk", "held", "fall", "land"])
func coatAndEyesAreIndependent(clip: String) throws {
    func pixels(coat: String? = nil, eyes: String? = nil, following: Bool = false) throws
        -> [UInt32]
    {
        let pet = try PetSprite(coat: coat, eyes: eyes)
        try pet.play(clip)
        if following { pet.look = .init(x: -1, y: 1, ear: -1) }
        let frame = try #require(pet.texture?.cgImage())
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var pixels = [UInt32](repeating: 0, count: frame.width * frame.height)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(
                CGContext(
                    data: bytes.baseAddress, width: frame.width, height: frame.height,
                    bitsPerComponent: 8, bytesPerRow: frame.width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        }
        return pixels.map { $0.bigEndian }
    }

    let original = try pixels()
    #expect(try pixels(coat: "ginger", eyes: "amber") == original)
    let silver = try pixels(coat: "silver")
    #expect(original.contains(0xDD8E_55FF))
    #expect(silver.contains(0xA1AE_C5FF))
    #expect(original.contains(0xFFCB_52FF))
    let fixed: Set<UInt32> = [0, 0x261E_2DFF, 0xEC86_81FF, 0xFFCB_52FF]
    #expect(
        zip(original, silver).allSatisfy { before, after in
            if fixed.contains(before) { return before == after }
            return before != after && after & 0xFF == 255
        })
    for (coat, amber) in [("ginger", original), ("silver", silver)] {
        let green = try pixels(coat: coat, eyes: "green")
        #expect(green == amber.map { $0 == 0xFFCB_52FF ? 0x57E4_9DFF : $0 })
    }
    if clip == "sit" || clip == "loaf" {
        let listening = try pixels(coat: "silver", eyes: "green", following: true)
        // В каждом глазу 4×3 пикселя, из них 2×2 занимает зрачок с бликом.
        #expect(listening.count { $0 == 0x57E4_9DFF } == 16)
        #expect(!listening.contains(0xFFCB_52FF))
    }
}

@Test func rejectsUnlistedAndTranslucentPixels() throws {
    let context = try #require(
        CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    context.fill(rect)
    #expect(throws: SpriteError.invalidPixel("000000FF")) {
        try SpritePalette.apply([:], to: context)
    }
    context.clear(rect)
    context.setAlpha(0.5)
    context.fill(rect)
    #expect(throws: SpriteError.invalidPixel("00000080")) {
        try SpritePalette.apply([0: 0], to: context)
    }
}

@MainActor
@Test func rejectsUnknownColors() {
    #expect(throws: SpriteError.unknownCoat("missing")) { _ = try PetSprite(coat: "missing") }
    #expect(throws: SpriteError.unknownEyes("missing")) { _ = try PetSprite(eyes: "missing") }
}

@Test func rejectsAmbiguousOrIncompletePalette() {
    let palette = SpritePalette(
        baseCoat: "base", baseEyes: "amber", fixed: [:], eyes: ["amber": "FFCB52"],
        coats: [
            "base": ["fur": "DD8E55"], "missing": ["stripe": "123456"], "bad": ["fur": "ZZZZZZ"],
        ])
    for name in ["missing", "bad"] {
        #expect(throws: SpriteError.invalidPalette) {
            try palette.replacements(coat: name, eyes: nil)
        }
    }
    let duplicate = SpritePalette(
        baseCoat: "base", baseEyes: "amber", fixed: ["nose": "ffcb52"],
        eyes: palette.eyes, coats: palette.coats)
    #expect(throws: SpriteError.invalidPalette) {
        try duplicate.replacements(coat: nil, eyes: nil)
    }
}
