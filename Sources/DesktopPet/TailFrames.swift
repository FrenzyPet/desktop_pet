import CoreGraphics
import PetCore

extension AnimationManifest {
    /// Сдвиги столбцов в пикселях от кончика хвоста к основанию. Ниже minY остаются лапы.
    struct TailFrames: Decodable {
        let indices: [Int]
        let minY: Int
        let offsets: [String: [Int]]
    }

    /// Собираем целые кадры один раз при загрузке. Текстуры и маска кликов читают один лист.
    func appendTails(to sheet: CGContext, originalHeight: Int) throws -> [Mood.Tail: [Int: Int]] {
        guard sheet.bitsPerPixel == 32, let data = sheet.data else {
            throw SpriteError.invalidSheet(self.sheet)
        }
        let columns = sheet.width / width
        let count = originalHeight / height * columns
        let stride = sheet.bytesPerRow / 4
        let pixels = data.bindMemory(to: UInt32.self, capacity: stride * sheet.height)
        func origin(_ index: Int) -> UnsafeMutablePointer<UInt32> {
            pixels + (index / columns * height * stride + index % columns * width)
        }

        func copyFrame(_ index: Int, to next: Int, rows: Int, shifts: [Int]) throws {
            let source = origin(index)
            let target = origin(next)
            for row in 0..<height {
                let start = row < rows ? shifts.count : 0
                let offset = row * stride + start
                (target + offset).update(from: source + offset, count: width - start)
                for x in 0..<start {
                    let pixel = source[row * stride + x]
                    guard pixel != 0 else { continue }
                    // PNG идёт сверху вниз. Проверяем, что хвост не обрезан и не задевает лапы.
                    let y = row - shifts[x]
                    guard (0..<rows).contains(y) else { throw SpriteError.invalidTail }
                    target[y * stride + x] = pixel
                }
            }
        }

        var variants: [Mood.Tail: [Int: Int]] = [:]
        var next = count
        for group in tails ?? [] {
            guard (0..<height).contains(group.minY) else { throw SpriteError.invalidTail }
            for (name, shifts) in group.offsets {
                guard let tail = Mood.Tail(rawValue: name), shifts.count <= width,
                    shifts.allSatisfy({ (-height...height).contains($0) })
                else { throw SpriteError.invalidTail }
                for index in group.indices {
                    guard (0..<count).contains(index), variants[tail]?[index] == nil,
                        next < sheet.height / height * columns
                    else { throw SpriteError.invalidTail }
                    try copyFrame(index, to: next, rows: height - group.minY, shifts: shifts)
                    variants[tail, default: [:]][index] = next
                    next += 1
                }
            }
        }
        return variants
    }
}
