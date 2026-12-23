import Foundation
import PetCore

/// Дневник занятий для живой недели: файл на день, строка на событие, столбцы через табуляцию.
/// Из внешнего мира сюда попадают только время и причины выбора самого Сенеки.
struct Journal {
    static let daysKept = 30
    let directory: URL
    /// Mac засыпает не сразу. Занятие, начатое в этот промежуток, растянулось бы на всю ночь.
    var isPaused = false
    private var last: BehaviorSnapshot?

    init(directory: URL) { self.directory = directory }

    mutating func record(
        _ snapshot: BehaviorSnapshot, status: PetStatus, after commands: [PetCommand],
        at time: LocalTime
    ) {
        guard !isPaused, snapshot.blocker != .hidden, snapshot.blocker != .inactive else { return }
        // Решение, принятое до начала записи, к текущему занятию может не относиться.
        let decided = last.map { $0.decisionCount != snapshot.decisionCount } ?? false
        if decided || last?.occupation != snapshot.occupation {
            let decision = decided ? snapshot.lastDecision : nil
            write(
                "Занятие", snapshot.occupation.title, decision?.title ?? "", decision?.detail ?? "",
                "сытость \(status.satiety)", "энергия \(status.energy)",
                "настроение \(status.mood)", at: time)
        }
        last = snapshot
        for command in commands {
            switch command {
            case .play(let step) where step == .idleClip("request") || step.isLunchHint:
                write("Просьба", step.stepTitle, at: time)
            case .say(let text): write("Реплика", text, at: time)
            default: break
            }
        }
    }

    /// Без этой строки ночь выключенного Mac выглядела бы как долгое безделье.
    /// После перерыва текущее занятие записываем заново.
    mutating func interrupt(_ reason: String, at time: LocalTime) {
        last = nil
        write("Перерыв", reason, at: time)
    }

    private func write(_ columns: String..., at time: LocalTime) {
        let stamp = Self.stamp(time.date, in: time.zone)
        let file = directory.appending(path: "\(stamp.prefix(10)).tsv")
        let files = FileManager.default
        do {
            let isNewDay = !files.fileExists(atPath: file.path)
            if isNewDay {
                try files.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data().write(to: file, options: .withoutOverwriting)
            }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            let line = ([stamp] + columns).joined(separator: "\t") + "\n"
            try handle.write(contentsOf: Data(line.utf8))
            if isNewDay { try removeOldDays(before: file) }
        } catch {
            NSLog("Не удалось записать журнал Сенеки: %@", String(describing: error))
        }
    }

    /// Считаем файлы, а не дни: сбой часов не должен стереть собранную неделю.
    /// Если часы ушли назад, сегодняшний файл может оказаться самым старым. Его не трогаем.
    private func removeOldDays(before today: URL) throws {
        let days = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey]
        ).filter {
            let name = $0.lastPathComponent
            return try name.wholeMatch(of: /\d{4}-\d{2}-\d{2}\.tsv/) != nil
                && name != today.lastPathComponent
                && $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        }
        let sorted = days.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in sorted.dropLast(Self.daysKept - 1) {
            try FileManager.default.removeItem(at: file)
        }
    }

    private static func stamp(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: zone))
    }
}
