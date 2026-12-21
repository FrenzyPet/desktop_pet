import ImageIO
import PetCore
import SpriteKit

enum SpriteError: Error, Equatable {
    case invalidSheet(String)
    case invalidPalette
    case unknownCoat(String)
    case unknownEyes(String)
    case invalidPixel(String)
    case invalidGeometry
    case invalidTail
    case invalidClip(String)
    case invalidPose(String)
    case invalidTransition(String, String)
}

struct AnimationManifest: Decodable {
    struct Pivot: Decodable {
        let x, y: Int
    }

    struct Clip: Decodable {
        struct Frame: Decodable {
            let index, ms: Int
            var overlay: String?
            var bowlOffset: Int?
            var soundCue: Bool?
            var mouth: Pivot?
            var lift: Int?
        }

        let loop: Bool
        var frames: [Frame]
        var pivotX: Int?
    }

    let sheet: String
    let width, height: Int
    let pivot: Pivot
    let poses: [String]
    let transitions: [String: [String: String]]
    let clips: [String: Clip]
    var tails: [TailFrames]?
    var faces: [String: Pivot]?

    func validate(sheetWidth: Int, sheetHeight: Int) throws {
        guard width > 0, height > 0, sheetWidth % width == 0, sheetHeight % height == 0,
            (0...width).contains(pivot.x), (0...height).contains(pivot.y)
        else { throw SpriteError.invalidGeometry }

        let count = (sheetWidth / width) * (sheetHeight / height)
        for (name, clip) in clips {
            guard !clip.frames.isEmpty, (0...width).contains(clip.pivotX ?? pivot.x),
                clip.frames.allSatisfy({
                    (0..<count).contains($0.index) && $0.ms > 0
                        && (0..<height).contains($0.lift ?? 0)
                })
            else { throw SpriteError.invalidClip(name) }
        }
        guard poses.contains("sit") else { throw SpriteError.invalidPose("sit") }
        for pose in poses where clips[pose] == nil { throw SpriteError.invalidPose(pose) }
        for (from, targets) in transitions {
            for (to, name) in targets {
                guard poses.contains(from), poses.contains(to), clips[name]?.loop == false
                else { throw SpriteError.invalidTransition(from, to) }
            }
        }
    }
}

final class PetSprite: SKSpriteNode {
    private struct TimedClip {
        let clip: AnimationManifest.Clip
        let completion: (@MainActor @Sendable () -> Void)?
        var index = 0
    }

    let manifest: AnimationManifest
    let bowl = FoodBowl()
    var pendingSound: (any SoundPlaying)?
    private(set) var palette: SpritePalette?
    private(set) var coat: String?
    private(set) var eyes: String?
    private var strideClip: AnimationManifest.Clip?
    var petSize: PetSize = .regular {
        didSet {
            xScale = xScale < 0 ? -petSize.scale : petSize.scale
            yScale = petSize.scale
            if let strideClip,
                let current = strideClip.frames.firstIndex(where: { $0.index == baseIndex })
            {
                runFrames(strideClip, startingAt: current)
            }
        }
    }

    // Номера добавленных кадров взгляда и хвоста относятся только к своему листу.
    private struct Sheet {
        let textures: [SKTexture]
        let mask: CGContext
        let variants: [Mood.Tail: [Int: Int]]
        let looks: [Int: [CursorAttention.Look: Int]]
    }
    private var sheet: Sheet
    private var baseIndex = 0
    private(set) var mouth = CGPoint.zero
    private var lift = 0
    var liftInPoints: CGFloat { CGFloat(lift) * abs(yScale) }
    var tail: Mood.Tail? { didSet { if tail != oldValue { updateVariant() } } }
    var look: CursorAttention.Look? { didSet { if look != oldValue { updateVariant() } } }
    private var overlays: [String: SKSpriteNode] = [:]
    private var activeOverlay: SKSpriteNode?
    private var timedClip: TimedClip?
    private(set) var pendingFrame: DispatchWorkItem?
    private var index = 0

    convenience init(
        bundle: Bundle = .module, coat: String? = nil, eyes: String? = nil,
        savedCoat: String? = nil, savedEyes: String? = nil
    ) throws {
        guard let directory = bundle.url(forResource: "Sprites", withExtension: nil)
        else { throw CocoaError(.fileNoSuchFile) }
        let decoder = JSONDecoder()
        let manifest = try decoder.decode(
            AnimationManifest.self,
            from: Data(contentsOf: directory.appending(path: "animations.json")))
        let palette = try decoder.decode(
            SpritePalette.self, from: Data(contentsOf: directory.appending(path: "palette.json")))
        // Если цвет исчез из палитры, заменяем только его. Ошибка в явном флаге остаётся ошибкой.
        let coat =
            coat ?? savedCoat.flatMap { palette.coats[$0] == nil ? nil : $0 } ?? palette.baseCoat
        let eyes =
            eyes ?? savedEyes.flatMap { palette.eyes[$0] == nil ? nil : $0 } ?? palette.baseEyes
        func loadImage(_ name: String) throws -> CGImage {
            let url = directory.appending(path: name)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw SpriteError.invalidSheet(name) }
            return image
        }
        try self.init(
            manifest: manifest, image: loadImage(manifest.sheet),
            colors: palette.replacements(coat: coat, eyes: eyes))
        self.palette = palette
        self.coat = coat
        self.eyes = eyes
        let names = manifest.clips.values.flatMap { $0.frames.compactMap(\.overlay) }
        for name in Set(names) {
            let image = try loadImage(name)
            guard image.width == manifest.width, image.height == manifest.height else {
                throw SpriteError.invalidSheet(name)
            }
            let texture = SKTexture(cgImage: image)
            texture.filteringMode = .nearest
            let node = SKSpriteNode(texture: texture)
            node.anchorPoint = anchorPoint
            node.zPosition = 1
            overlays[name] = node
        }
    }

    init(manifest: AnimationManifest, image: CGImage, colors: [UInt32: UInt32]) throws {
        self.manifest = manifest
        try manifest.validate(sheetWidth: image.width, sheetHeight: image.height)
        let columns = image.width / manifest.width
        let tails = manifest.tails ?? []
        let tailCount = tails.reduce(0) { $0 + $1.indices.count * $1.offsets.count }
        let extraFrames = tailCount + manifest.lookCount
        let extraRows = (extraFrames + columns - 1) / columns
        let extraHeight = extraRows * manifest.height

        guard
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let mask = CGContext(
                data: nil, width: image.width, height: image.height + extraHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                    | CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw SpriteError.invalidSheet(manifest.sheet) }
        // RGB — ключ палитры. Назначаем sRGB без пересчёта байтов по профилю PNG.
        let image = image.copy(colorSpace: space) ?? image
        mask.draw(image, in: CGRect(x: 0, y: extraHeight, width: image.width, height: image.height))
        try SpritePalette.apply(colors, to: mask, rows: image.height)
        mask.clear(CGRect(x: 0, y: 0, width: image.width, height: extraHeight))
        let variants = try manifest.appendTails(to: mask, originalHeight: image.height)
        let looks = try manifest.appendLooks(
            to: mask, start: image.height / manifest.height * columns + tailCount, tails: variants)
        guard let sheet = mask.makeImage() else { throw SpriteError.invalidSheet(manifest.sheet) }

        let w = manifest.width
        let h = manifest.height
        var textures: [SKTexture] = []
        for y in stride(from: 0, to: sheet.height, by: h) {
            for x in stride(from: 0, to: image.width, by: w) {
                guard let frame = sheet.cropping(to: CGRect(x: x, y: y, width: w, height: h))
                else { throw SpriteError.invalidSheet(manifest.sheet) }
                let texture = SKTexture(cgImage: frame)
                texture.filteringMode = .nearest
                textures.append(texture)
            }
        }
        self.sheet = Sheet(textures: textures, mask: mask, variants: variants, looks: looks)
        super.init(texture: textures[0], color: .clear, size: CGSize(width: w, height: h))
        anchorPoint = CGPoint(
            x: CGFloat(manifest.pivot.x) / CGFloat(w), y: CGFloat(manifest.pivot.y) / CGFloat(h))
        setScale(petSize.scale)
    }

    required init?(coder: NSCoder) { fatalError() }

    var portrait: CGImage? {
        guard let frame = manifest.clips["sit"]?.frames.first else { return nil }
        return image(for: frame)
    }

    func image(for frame: AnimationManifest.Clip.Frame) -> CGImage {
        sheet.textures[frame.index].cgImage()
    }

    func applyAppearance(of preview: PetSprite) {
        guard coat != preview.coat || eyes != preview.eyes else { return }
        coat = preview.coat
        eyes = preview.eyes
        sheet = preview.sheet
        // Сохраняем текущий шаг анимации, таймер дыхания и положение на сцене.
        updateTexture()
        (scene as? OverlayScene)?.requestFrame()
    }

    func play(_ name: String, completion: (@MainActor @Sendable () -> Void)? = nil) throws {
        guard var clip = manifest.clips[name] else { throw SpriteError.invalidClip(name) }
        // Если Сенека уже смотрит на хозяина, не отворачиваемся перед морганием.
        // Из профиля берём короткий промежуточный кадр поворота из текущего клипа.
        if name == "slowBlink" || name == "loafBlink", let current = timedClip {
            let frames = current.clip.frames
            for i in current.index..<frames.count {
                guard let start = clip.frames.firstIndex(where: { $0.index == frames[i].index })
                else { continue }
                clip.frames.removeFirst(start)
                if i > current.index + 1, frames[i - 1].ms < 500 {
                    clip.frames.insert(frames[i - 1], at: 0)
                }
                break
            }
        }
        // У края движение по X уже закончилось. Доигрываем только текущий подскок до касания пола.
        if lift > 0, name == manifest.transitions["run"]?["sit"],
            let run = manifest.clips["run"]?.frames,
            let current = run.firstIndex(where: { $0.index == baseIndex })
        {
            let airborne = run[current...].prefix { ($0.lift ?? 0) > 0 }
            clip.frames.insert(contentsOf: airborne, at: 0)
        }
        removeAction(forKey: "clip")
        strideClip = nil
        pauseTimedClip()
        timedClip = nil
        // Для вытянутой лапы нужно больше места перед краем, чем для хвоста.
        anchorPoint.x = CGFloat(clip.pivotX ?? manifest.pivot.x) / CGFloat(manifest.width)
        show(clip.frames[0])
        (scene as? OverlayScene)?.requestFrame()
        if clip.loop && clip.frames.count == 1 { return }
        // SKAction.wait держал бы рендер включённым, пока Сенека смотрит или спит.
        if clip.frames.contains(where: { $0.ms >= 500 }) {
            timedClip = TimedClip(clip: clip, completion: completion)
            if scene?.view != nil { resumeTimedClip() }
            return
        }

        if ["walk", "run", "chase", "fetch"].contains(name) { strideClip = clip }
        runFrames(clip, completion: completion)
    }

    private func runFrames(
        _ clip: AnimationManifest.Clip, startingAt start: Int = 0,
        completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        // Меняем длину пауз шага. Смена скорости узла при подъёме может заморозить цикл.
        let durationScale = strideClip == nil ? 1 : petSize.scale / PetSize.regular.scale
        let sequence = SKAction.sequence(
            clip.frames.indices.flatMap { offset -> [SKAction] in
                let frame = clip.frames[(start + offset) % clip.frames.count]
                return [
                    SKAction.run { [weak self] in self?.show(frame) },
                    SKAction.wait(forDuration: Double(frame.ms) / 1000 * durationScale),
                ]
            })
        if clip.loop {
            run(.repeatForever(sequence), withKey: "clip")
        } else if let completion {
            run(.sequence([sequence, .run(completion)]), withKey: "clip")
        } else {
            run(sequence, withKey: "clip")
        }
    }

    func resumeTimedClip() {
        guard let playback = timedClip, pendingFrame == nil else { return }
        let frame = playback.clip.frames[playback.index]
        show(frame)
        let work = DispatchWorkItem { [weak self] in
            guard let self, let playback = timedClip else { return }
            pendingFrame = nil
            let next = playback.index + 1
            let count = playback.clip.frames.count
            if next == count && !playback.clip.loop {
                timedClip = nil
                playback.completion?()
                return
            }
            timedClip?.index = next % count
            resumeTimedClip()
            (scene as? OverlayScene)?.requestFrame()
        }
        pendingFrame = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(frame.ms), execute: work)
    }

    func pauseTimedClip() {
        pendingFrame?.cancel()
        pendingFrame = nil
        if timedClip?.clip.loop == true { timedClip?.index = 0 }
    }

    private func updateVariant() {
        let previous = index
        updateTexture()
        if previous != index { (scene as? OverlayScene)?.requestFrame() }
    }

    private func updateTexture() {
        let body = tail.flatMap { sheet.variants[$0]?[baseIndex] } ?? baseIndex
        let next = look.flatMap { sheet.looks[body]?[$0] } ?? body
        guard next != index || texture !== sheet.textures[next] else { return }
        index = next
        texture = sheet.textures[index]
    }

    func show(_ frame: AnimationManifest.Clip.Frame) {
        // Лапы отрываются от пола. Координата на сцене остаётся у основания прыжка.
        lift = frame.lift ?? 0
        anchorPoint.y = CGFloat(manifest.pivot.y - lift) / CGFloat(manifest.height)
        if let point = frame.mouth {
            mouth = CGPoint(x: point.x - manifest.pivot.x, y: point.y - manifest.pivot.y)
        }
        baseIndex = frame.index
        updateTexture()
        bowl?.shift(by: frame.bowlOffset ?? 0)
        if frame.soundCue == true {
            // Повторный показ кадра после паузы не должен запускать звук заново.
            pendingSound?.play()
            pendingSound = nil
        }
        // Декор следует за спрайтом, но не попадает в маску кликов.
        let overlay = frame.overlay.flatMap { overlays[$0] }
        if activeOverlay !== overlay {
            activeOverlay?.removeFromParent()
            activeOverlay = overlay
            if let overlay { addChild(overlay) }
        }
    }

    func hits(_ point: CGPoint) -> Bool {
        let w = manifest.width
        let h = manifest.height
        let x = point.x + anchorPoint.x * CGFloat(w)
        let y = point.y + CGFloat(manifest.pivot.y - lift)
        guard x >= 0, x < CGFloat(w), y >= 0, y < CGFloat(h) else { return false }
        // Строки PNG идут сверху вниз, локальная ось Y спрайта направлена вверх.
        let mask = sheet.mask
        let columns = mask.width / w
        let row = index / columns * h + h - 1 - Int(y)
        let column = index % columns * w + Int(x)
        let alpha = row * mask.bytesPerRow + column * 4 + 3
        return (mask.data?.load(fromByteOffset: alpha, as: UInt8.self) ?? 0) > 0
    }
}
