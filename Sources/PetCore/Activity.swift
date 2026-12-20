/// Сценарий живёт только до завершения или замены другим занятием.
/// В укрытии клипы и движения курсора меняют позу до срабатывания таймера выхода.
struct Activity {
    /// Порядок от низшего к высшему. Приоритет сохраняется на всех шагах сценария.
    enum Priority: Comparable {
        case quiet, play, hunt, petting, meal, pickup
    }

    enum WakeGesture: String {
        case yawn, stretch, wash, sulk
    }

    enum HuntClip: String {
        case listen, listenBack, listenLoaf, listenLoafBack
        case stalk, stalkLoaf, wiggle, miss
    }

    enum Step {
        case transition(from: PetCommand.Pose, to: PetCommand.Pose)
        case walk(Walk)
        case hunt(HuntClip)
        case ball(BallStep)
        case pounce(Pounce)
        case loaf(seconds: Double)
        case loafBlink, glance, loafGlance, lookAround
        case hide(Hiding)
        case idleClip(String)
        case habit(BehaviorSnapshot.Habit)
        case sage(BehaviorSnapshot.Sage)
        case wake(WakeGesture)
        case purr
        case eat

        var animation: PetCommand.Animation {
            switch self {
            case .transition(let from, let to): .transition(from: from, to: to)
            case .walk(let path): .pose(path.running ? .run : .walk)
            case .ball(let step): step.animation
            case .hunt(let clip): .idleClip(clip.rawValue)
            case .pounce: .pose(.pounce)
            case .loaf: .pose(.loaf)
            case .loafBlink: .idleClip("loafBlink")
            case .glance, .lookAround: .idleClip("glance")
            case .loafGlance: .idleClip("loafGlance")
            case .hide(let hiding): hiding.animation
            case .idleClip(let name): .idleClip(name)
            case .habit(let gesture): .idleClip(gesture.rawValue)
            case .sage(let scene): .idleClip(scene.rawValue)
            case .wake(let gesture): .idleClip(gesture.rawValue)
            case .purr: .idleClip("purr")
            case .eat: .eat
            }
        }
    }

    let priority: Priority
    var step: Step
    private let remaining: ArraySlice<Step>
    /// Сцена «Мудреца» остаётся ею до конца, включая подъём из буханки.
    let isSage: Bool

    init(
        _ priority: Priority, _ step: Step, then remaining: ArraySlice<Step> = [],
        sage: Bool = false
    ) {
        self.priority = priority
        self.step = step
        self.remaining = remaining
        isSage = sage
    }

    var next: Activity? {
        guard let first = remaining.first else { return nil }
        return Activity(priority, first, then: remaining.dropFirst(), sage: isSage)
    }

    /// После короткого жеста возвращаемся к оставшейся части отдыха.
    func inserting(_ gesture: Step) -> Activity {
        Activity(priority, gesture, then: [step] + remaining, sage: isSage)
    }

    var isHiding: Bool {
        if case .hide = remaining.last ?? step { return true }
        return false
    }

    var isBallGame: Bool {
        if case .ball = remaining.last ?? step { return true }
        return false
    }

    var isFetching: Bool {
        if case .ball(.delivered) = remaining.last ?? step { return true }
        return false
    }

    var seekingBall: Bool {
        guard isBallGame else { return false }
        if case .ball(.search) = step { return true }
        if case .ball = step { return false }
        return remaining.contains {
            if case .ball(.search) = $0 { return true }
            return false
        }
    }

    var isZoomies: Bool {
        if case .transition(from: .run, to: .sit) = remaining.last ?? step { return true }
        return false
    }

    /// Среди визитов к курсору только «Тихая компания» заканчивается буханкой.
    var approachesForCompany: Bool {
        guard isSage else { return false }
        return remaining.contains {
            if case .transition(from: .sit, to: .loaf) = $0 { return true }
            return false
        }
    }

    func canBeInterrupted(by request: Priority) -> Bool {
        guard request > priority else { return false }
        if request == .pickup { return true }
        switch step {
        case .ball(.search), .ball(.carry), .ball(.chase), .ball(.pursue), .ball(.fetch):
            return request == .meal
        case .ball, .idleClip, .habit, .sage, .wake, .loaf, .loafBlink, .glance, .loafGlance,
            .lookAround, .purr, .hunt:
            return true
        case .walk where request == .play: return true
        case .transition(from: .sit, to: .walk), .walk, .hide:
            // Зов к миске сохраняет текущий подъём или меняет цель прямо на ходу.
            return request == .meal
        case .pounce, .transition, .eat: return false
        }
    }

    static var wakeUp: Activity {
        Activity(.quiet, .wake(.yawn), then: [.wake(.stretch), .wake(.wash)])
    }

    static func entrance(_ path: Walk) -> Activity {
        Activity(.quiet, .walk(path), then: [.transition(from: .walk, to: .sit), .lookAround])
    }

    static func hunt(from pose: PetCommand.Pose, direction: CursorAttention.Dart, jump: Pounce)
        -> Activity
    {
        // После разворота к добыче оставляем повёрнутым то же ухо.
        let listen: HuntClip
        if pose == .loaf {
            listen = direction == .across ? .listenLoafBack : .listenLoaf
        } else {
            listen = direction == .across ? .listenBack : .listen
        }
        return Activity(
            .hunt, .hunt(listen),
            then: [
                .hunt(pose == .loaf ? .stalkLoaf : .stalk), .hunt(.wiggle), .pounce(jump),
                .hunt(.miss), .habit(.wash),
            ])
    }

    static func chaseThrow(from pose: PetCommand.Pose) -> Activity {
        var steps: [Step] = [.ball(.spring), .ball(.pursue), .ball(.caughtThrow)]
        if pose != .sit { steps.insert(.transition(from: pose, to: .sit), at: 0) }
        return Activity(.play, steps[0], then: steps.dropFirst())
    }

    static func fetch(to cursorX: Double) -> Activity {
        Activity(
            .play, .ball(.lift),
            then: [
                .ball(.fetch(cursorX: cursorX, turned: false)), .ball(.delivered),
            ])
    }

    static func zoomies(from x: Double, to target: Double) -> Activity {
        Activity(
            .play, .transition(from: .sit, to: .run),
            then: [
                .walk(Walk(from: x, to: target, running: true)), .transition(from: .run, to: .sit),
            ])
    }

    static func sage(_ scene: BehaviorSnapshot.Sage, path: Walk? = nil) -> Activity {
        if scene == .contemplate {
            return Activity(
                .quiet, .transition(from: .sit, to: .loaf),
                then: [.sage(scene), .transition(from: .loaf, to: .sit)], sage: true)
        }
        return visit(path, then: .sage(scene))
    }

    static let companyInterval = 5.0

    static func greet(_ path: Walk?) -> Activity {
        visit(path, then: .habit(.stretch), remaining: [.sage(.slowBlink)])
    }

    static func keepCompany(_ path: Walk?) -> Activity {
        visit(
            path, then: .transition(from: .sit, to: .loaf),
            remaining: [.loaf(seconds: companyInterval), .transition(from: .loaf, to: .sit)])
    }

    private static func visit(
        _ path: Walk?, then first: Step, remaining: ArraySlice<Step> = []
    ) -> Activity {
        guard let path else { return Activity(.quiet, first, then: remaining, sage: true) }
        return Activity(
            .quiet, .transition(from: .sit, to: .walk),
            then: [.walk(path), .transition(from: .walk, to: .sit), first] + remaining, sage: true)
    }

    static func stroll(_ path: Walk, loafFor seconds: Double? = nil) -> Activity {
        var steps: [Step] = [.walk(path), .transition(from: .walk, to: .sit)]
        if let seconds {
            steps += [
                .transition(from: .sit, to: .loaf), .loaf(seconds: seconds),
                .transition(from: .loaf, to: .sit),
            ]
        }
        return Activity(.quiet, .transition(from: .sit, to: .walk), then: steps[...])
    }

    static func hide(
        _ path: Walk, at shelter: Hiding, from pose: PetCommand.Pose, priority: Priority
    ) -> Activity {
        let stand = Step.transition(from: .sit, to: .walk)
        var steps: [Step] = [
            stand, .walk(path), .transition(from: .walk, to: .sit), .hide(shelter),
        ]
        if pose == .loaf { steps.insert(.transition(from: .loaf, to: .sit), at: 0) }
        return Activity(priority, steps[0], then: steps.dropFirst())
    }

    enum Care {
        case meal(Walk?)
        case purr
        case walkAway(Walk)
    }

    /// Из сна и буханки сначала садимся.
    static func care(_ action: Care, from pose: PetCommand.Pose) -> Activity {
        var steps: [Step] = []
        if pose == .sleep || pose == .loaf {
            steps.append(.transition(from: pose, to: .sit))
        }
        func approach(_ path: Walk) {
            if pose != .walk { steps.append(.transition(from: .sit, to: .walk)) }
            steps.append(.walk(path))
        }
        let priority: Priority
        switch action {
        case .meal(let path):
            priority = .meal
            if let path { approach(path) }
            steps.append(.eat)
        case .purr:
            priority = .petting
            steps.append(.purr)
        case .walkAway(let path):
            priority = .petting
            approach(path)
            steps.append(.transition(from: .walk, to: .sit))
        }
        return Activity(priority, steps[0], then: steps.dropFirst())
    }
}
