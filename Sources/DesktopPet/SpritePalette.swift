import CoreGraphics

struct SpritePalette: Decodable {
    let baseCoat, baseEyes: String
    let fixed, eyes: [String: String]
    let coats: [String: [String: String]]

    func replacements(coat: String?, eyes eyeColor: String?) throws -> [UInt32: UInt32] {
        guard let source = coats[baseCoat], let iris = eyes[baseEyes]
        else { throw SpriteError.invalidPalette }
        let coatName = coat ?? baseCoat
        let eyeName = eyeColor ?? baseEyes
        guard let target = coats[coatName] else { throw SpriteError.unknownCoat(coatName) }
        guard let eye = eyes[eyeName] else { throw SpriteError.unknownEyes(eyeName) }
        guard source.count == target.count else { throw SpriteError.invalidPalette }

        var colors: [UInt32: UInt32] = [:]
        func rgb(_ hex: String) throws -> UInt32 {
            guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16)
            else { throw SpriteError.invalidPalette }
            return value
        }
        func add(_ from: String, _ to: String?) throws {
            let key = try rgb(from)
            guard let to, colors[key] == nil else { throw SpriteError.invalidPalette }
            colors[key] = try rgb(to)
        }
        for color in fixed.values { try add(color, color) }
        for (role, color) in source { try add(color, target[role]) }
        try add(iris, eye)
        return colors
    }

    static func apply(_ colors: [UInt32: UInt32], to sheet: CGContext, rows: Int? = nil) throws {
        let height = rows ?? sheet.height
        guard sheet.bitsPerPixel == 32, (0...sheet.height).contains(height), let data = sheet.data
        else {
            throw SpriteError.invalidPalette
        }
        // RGBA в памяти, независимо от порядка байтов процессора.
        for y in 0..<height {
            let row = data.advanced(by: y * sheet.bytesPerRow)
            for x in 0..<sheet.width {
                let pixel = row.advanced(by: x * 4)
                let rgba = UInt32(bigEndian: pixel.loadUnaligned(as: UInt32.self))
                let alpha = rgba & 0xFF
                if alpha == 0 { continue }
                guard alpha == 255, let rgb = colors[rgba >> 8]
                else { throw SpriteError.invalidPixel(String(format: "%08X", rgba)) }
                pixel.storeBytes(of: (rgb << 8 | alpha).bigEndian, as: UInt32.self)
            }
        }
    }
}
