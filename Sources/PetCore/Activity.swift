/// Сценарий живёт только до завершения или замены другим занятием.
/// Каждый шаг ждёт ровно одного события — конца клипа, прибытия или таймера.
struct Activity {
    enum Step {
        case transition(from: PetCommand.Pose, to: PetCommand.Pose)
        case walk(Walk)
        case loaf(seconds: Double)
        case idleClip(String)
        case purr
        case eat

        var animation: PetCommand.Animation {
            switch self {
            case .transition(let from, let to): .transition(from: from, to: to)
            case .walk: .pose(.walk)
            case .loaf: .pose(.loaf)
            case .idleClip(let name): .idleClip(name)
            case .purr: .idleClip("purr")
            case .eat: .eat
            }
        }
    }

    let step: Step
    private let remaining: ArraySlice<Step>

    init(_ step: Step, then remaining: ArraySlice<Step> = []) {
        self.step = step
        self.remaining = remaining
    }

    var next: Activity? {
        guard let first = remaining.first else { return nil }
        return Activity(first, then: remaining.dropFirst())
    }

    static func stroll(_ path: Walk, loafFor seconds: Double? = nil) -> Activity {
        var steps: [Step] = [.walk(path), .transition(from: .walk, to: .sit)]
        if let seconds {
            steps += [
                .transition(from: .sit, to: .loaf), .loaf(seconds: seconds),
                .transition(from: .loaf, to: .sit),
            ]
        }
        return Activity(.transition(from: .sit, to: .walk), then: steps[...])
    }

    /// Из сна и буханки сначала садимся. На пути к миске можно сменить цель прямо на ходу.
    static func care(from pose: PetCommand.Pose, path: Walk? = nil, ending: Step) -> Activity {
        var steps: [Step] = []
        if pose == .sleep || pose == .loaf {
            steps.append(.transition(from: pose, to: .sit))
        }
        if let path {
            if pose != .walk { steps.append(.transition(from: .sit, to: .walk)) }
            steps.append(.walk(path))
        }
        steps.append(ending)
        return Activity(steps[0], then: steps.dropFirst())
    }
}
