import PetCore
import SpriteKit
import Testing

@testable import DesktopPet

@MainActor
private struct RunScene {
    let renderer: SKRenderer
    let scene: OverlayScene
    let controller: PetController
    var pet: PetSprite { scene.pet }
    var animation: PetCommand.Animation { controller.simulation.behavior(localHour: 12).animation }

    init(width: Int) throws {
        _ = NSApplication.shared
        renderer = SKRenderer(device: try #require(MTLCreateSystemDefaultDevice()))
        scene = OverlayScene(pet: try PetSprite())
        scene.size = CGSize(width: width, height: 500)
        renderer.scene = scene
        controller = PetController(
            pet: scene.pet, schedule: { _, _ in }, now: PetController.EventTime.noon)
        scene.controller = controller
        controller.place(in: scene.frame)
        controller.start(walkingTo: nil)
        controller.startActivity(.zoomies)
    }

    func render(_ tick: Int) {
        renderer.update(atTime: 1 + Double(tick) / 60)
    }
}

@MainActor
@Test func pickupAtTopOfHopKeepsHeightAndFallsOnRelease() throws {
    let run = try RunScene(width: 800)
    for tick in 0...180 {
        run.render(tick)
        guard run.animation == .pose(.run), run.pet.frame.minY >= 19 else { continue }
        let height = run.pet.frame.minY
        let point = CGPoint(x: run.pet.position.x - 15, y: height + 87)
        try #require(run.scene.hitsPet(at: point))
        run.controller.pickUp(at: point)
        #expect(run.animation == .pose(.held))
        #expect(run.pet.frame.minY == height)
        #expect(run.scene.hitsPet(at: point))
        run.controller.drag(to: point)
        #expect(run.pet.frame.minY == height)
        run.controller.release()
        #expect(run.animation == .pose(.fall))
        for step in 1...60 { run.render(tick + step) }
        #expect(run.pet.frame.minY == 0)
        #expect(run.animation == .pose(.sit))
        return
    }
    Issue.record("Сенека не подпрыгнул")
}

@MainActor
@Test(arguments: [1024, 1440, 1920])
func zoomiesFinishTheCurrentHopAtTheEdge(width: Int) throws {
    let run = try RunScene(width: width)
    var lastHeight: CGFloat?
    var atEdge = false
    for tick in 0...480 {
        run.render(tick)
        let height = run.pet.frame.minY
        switch run.animation {
        case .pose(.run):
            lastHeight = height
        case .transition(.run, .sit):
            if !atEdge {
                #expect(height == lastHeight)
                atEdge = true
            }
            #expect(run.pet.frame.maxX == CGFloat(width))
            // Между соседними кадрами подскока перепад не больше пяти пикселей при 2×.
            #expect(abs(height - (lastHeight ?? 0)) <= 10)
            lastHeight = height
        case .pose(.sit):
            #expect(atEdge && height == 0)
            #expect(!run.controller.needsUpdate)
            return
        default: break
        }
    }
    Issue.record("Сенека не завершил тыгыдык")
}
