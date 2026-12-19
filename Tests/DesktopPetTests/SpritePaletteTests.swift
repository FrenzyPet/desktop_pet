import SpriteKit
import Testing

@testable import DesktopPet

private func rgba(_ frame: CGImage) throws -> [UInt32] {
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
        return try rgba(frame)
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

@MainActor
@Test func stripesBlendIntoFurOnBlackSmokeButStayVisibleOnBrownTabby() throws {
    let palette = try #require(PetSprite().palette)
    let tabby = try #require(palette.coats["brownTabby"])
    let smoke = try #require(palette.coats["blackSmoke"])
    let outline = try #require(palette.fixed["outline"])
    #expect(tabby["stripes"] != tabby["fur"])
    #expect(smoke["stripes"] == smoke["fur"])
    #expect(!smoke.values.contains(outline))
}

@MainActor
@Test(arguments: await SettingsView.coats.map(\.key))
func eyeColorFollowsCursorAndPupilDilation(coat: String) throws {
    let base = try PetSprite(coat: coat)
    let palette = try #require(base.palette)
    let names = SettingsView.eyes.map(\.key)
    #expect(Set(names.compactMap { palette.eyes[$0] }).count == names.count)

    func frames(_ pet: PetSprite) throws -> [[UInt32]] {
        var result: [[UInt32]] = []
        for pose in ["sit", "loaf"] {
            try pet.play(pose)
            for x in -1...1 {
                for y in -1...1 {
                    pet.look = .init(x: x, y: y, ear: x)
                    result.append(try rgba(#require(pet.texture?.cgImage())))
                }
            }
        }
        // При охоте зрачки меняются в самих кадрах спрайт-листа.
        var seen = Set<Int>()
        for name in ["stalk", "stalkLoaf", "wiggle", "pounce"] {
            let clip = try #require(pet.manifest.clips[name])
            for frame in clip.frames where seen.insert(frame.index).inserted {
                result.append(try rgba(pet.image(for: frame)))
            }
        }
        return result
    }

    let original = try frames(base)
    let amber: UInt32 = 0xFFCB_52FF
    #expect(original.allSatisfy { $0.contains(amber) })
    for name in names where name != palette.baseEyes {
        let hex = try #require(palette.eyes[name])
        let target = try #require(UInt32(hex, radix: 16)) << 8 | 255
        let actual = try frames(PetSprite(coat: coat, eyes: name))
        for (index, pixels) in original.enumerated() {
            let expected = pixels.map { $0 == amber ? target : $0 }
            #expect(actual[index] == expected, "Глаза \(name), кадр \(index)")
        }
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
