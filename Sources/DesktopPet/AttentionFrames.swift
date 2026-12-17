import CoreGraphics
import PetCore

extension AnimationManifest {
    // Девять направлений взгляда. Ухо может ещё слушать с одной стороны,
    // когда курсор уже пролетел на другую.
    private static let looks = (-1...1).flatMap { x in
        (-1...1).flatMap { y in
            (-1...1).map { CursorAttention.Look(x: x, y: y, ear: $0) }
        }
    }

    var lookCount: Int {
        guard let faces else { return 0 }
        var count = 0
        for pose in faces.keys {
            guard let index = clips[pose]?.frames.first?.index else { continue }
            count += 1
            for group in tails ?? [] where group.indices.contains(index) {
                count += group.offsets.count
            }
        }
        return count * Self.looks.count
    }

    /// Для текущего пиксельного листа обе мордочки одинаковы. Положение переносицы
    /// задаёт манифест, цвета берём из уже перекрашенного кадра.
    func appendLooks(
        to sheet: CGContext, start: Int, tails: [Mood.Tail: [Int: Int]]
    ) throws -> [Int: [CursorAttention.Look: Int]] {
        guard let faces else { return [:] }
        let columns = sheet.width / width
        let stride = sheet.bytesPerRow / 4
        let capacity = columns * (sheet.height / height)
        guard let data = sheet.data, sheet.bitsPerPixel == 32, start + lookCount <= capacity
        else { throw SpriteError.invalidGeometry }
        let pixels = data.bindMemory(to: UInt32.self, capacity: stride * sheet.height)
        func origin(_ index: Int) -> UnsafeMutablePointer<UInt32> {
            pixels + (index / columns * height * stride + index % columns * width)
        }

        // Кисточка отводится вбок, розовая раковина раскрывается. Ряды от макушки вниз.
        let listening = [
            "           ",
            "           ",
            "#          ",
            "###        ",
            "##X####    ",
            " #XSff#####",
            "  #S+@SXfff",
            "  #S+@ooXSf",
            "   #S+@oXSf",
            "    #S@XSXf",
            "    #XSX@Sf",
        ]
        var result: [Int: [CursorAttention.Look: Int]] = [:]
        var next = start
        for (pose, face) in faces {
            guard let base = clips[pose]?.frames.first?.index,
                face.x >= 17, face.x < width - 16, face.y >= 2, face.y < height - 15
            else { throw SpriteError.invalidGeometry }
            let center = (height - 1 - face.y) * stride + face.x
            let source = origin(base) + center
            let outline = source[-7]
            let iris = source[-6]
            let colors: [Character: UInt32] = [
                " ": 0, "#": outline, "X": source[-8 * stride - 8],
                "S": source[-8 * stride - 12], "+": source[-8 * stride - 11],
                "@": source[-8 * stride - 10], "o": source[-8 * stride - 9],
                "f": source[0],
            ]
            for index in [base] + tails.values.compactMap({ $0[base] }) {
                for look in Self.looks {
                    let frame = origin(next)
                    let body = origin(index)
                    for row in 0..<height {
                        (frame + row * stride).update(from: body + row * stride, count: width)
                    }
                    let head = frame + center
                    // Два зрачка движутся вместе в пределах четырёх пикселей радужки.
                    for eye in [-6, 3] {
                        for row in 0...2 {
                            for column in 0...3 {
                                let pupil =
                                    (1 + look.x...2 + look.x).contains(column)
                                    && abs(row - 1 + look.y) <= 1
                                head[row * stride + eye + column] = pupil ? outline : iris
                            }
                        }
                        // Светлая точка отделяет зрачок от тёмного края века.
                        head[(look.y < 0 ? stride : 0) + eye + 1 + look.x] = source[-2 * stride - 6]
                    }
                    if look.ear != 0 {
                        for (row, line) in listening.enumerated() {
                            for (column, pixel) in line.enumerated() {
                                let x = look.ear < 0 ? column - 17 : 16 - column
                                head[(row - 15) * stride + x] = colors[pixel]!
                            }
                        }
                    }
                    result[index, default: [:]][look] = next
                    next += 1
                }
            }
        }
        return result
    }
}
