import AppKit
import PetCore
import SwiftUI
import Testing

@testable import DesktopPet

/// Строки журнала без времени, разбитые на столбцы.
private func entries(in directory: URL, day: String = "2001-01-01") throws -> [[String]] {
    try String(contentsOf: directory.appending(path: "\(day).tsv"), encoding: .utf8)
        .split(separator: "\n")
        .map {
            $0.split(separator: "\t", omittingEmptySubsequences: false).dropFirst().map(String.init)
        }
}

@MainActor
@Test func journalIsSwitchedInThePanelAndSurvivesRestart() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PetStore(url: directory.appending(path: "state.json"))
    try store.save(
        PetState(
            sleep: SleepCycle(needs: Needs(satiety: 0.45, energy: 0.8, mood: 0.6)),
            savedAt: PetController.EventTime.noon().local.date))
    let needs = ["сытость 45", "энергия 80", "настроение 60"]
    func open(_ overlay: Overlay) throws -> NSHostingController<BehaviorView> {
        let menu = overlay.makeMenu()
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Отладка Сенеки"))
        return try #require(
            overlay.behaviorPanel?.contentViewController as? NSHostingController<BehaviorView>)
    }
    func start(_ overlay: Overlay) throws -> PetController {
        let controller = try #require(overlay.scene.controller)
        controller.place(in: CGRect(x: 0, y: 0, width: 900, height: 300))
        controller.start(walkingTo: nil)
        return controller
    }

    let overlay = try Overlay(store: store, now: PetController.EventTime.noon)
    let controller = try start(overlay)
    let host = try open(overlay)
    controller.startActivity(.settle)
    #expect(!host.rootView.journal)
    #expect(!FileManager.default.fileExists(atPath: store.journal.path))

    // Решение, принятое до включения, причиной текущего занятия не считаем.
    let setJournal = try #require(host.rootView.setJournal)
    setJournal(true)
    #expect(host.rootView.journal)
    #expect(try entries(in: store.journal) == [["Занятие", "Прогулка", "", ""] + needs])
    #expect(try store.load()?.journalEnabled == true)
    controller.terminate()
    overlay.behaviorPanel?.close()

    let restored = try Overlay(store: store, now: PetController.EventTime.noon)
    let next = try start(restored)
    #expect(try open(restored).rootView.journal)
    next.startActivity(.habit(.wash))
    next.showSaying()
    #expect(next.bubble != nil)
    next.systemWillSleep()
    // Mac ещё не уснул, но новых занятий до пробуждения быть не должно, даже если сменится время.
    _ = next.currentStatus()
    for name in [
        .NSSystemClockDidChange, NSWorkspace.didWakeNotification, .NSSystemTimeZoneDidChange,
    ] {
        restored.perform(
            NSSelectorFromString("systemDidWake:"), with: NSNotification(name: name, object: nil))
    }
    next.suspend()
    next.terminate()
    // У скрытого кота выход ничего не добавляет.
    // Реплику выбирает случай, поэтому её текст не сверяем.
    let rows = try entries(in: store.journal).dropFirst().map {
        $0[0] == "Реплика" ? [$0[0]] : $0
    }
    // Сложение массивов внутри большого литерала Swift 6.2 не успевает разобрать.
    let calm = ["Занятие", "Покой", "", ""] + needs
    let wash =
        ["Занятие", "Кошачий быт", "Умыться · вручную", "Сравнение оценок пропущено"] + needs
    let expected: [[String]] = [
        ["Перерыв", "Приложение закрыто"],
        ["Перерыв", "Приложение запущено"],
        calm,
        wash,
        ["Реплика"],
        ["Перерыв", "Mac засыпает"],
        ["Перерыв", "Изменилось время"],
        ["Перерыв", "Mac проснулся"],
        calm,
        ["Перерыв", "Изменилось время"],
        calm,
        ["Перерыв", "Сенека скрыт"],
    ]
    #expect(rows == expected)
    next.setJournal(false)
    let count = try entries(in: store.journal).count
    next.startActivity(.settle)
    #expect(try entries(in: store.journal).count == count)
    #expect(try store.load()?.journalEnabled == false)
    restored.behaviorPanel?.close()

    // Без сохранения выбор негде запомнить.
    let unsaved = try Overlay()
    #expect(try open(unsaved).rootView.setJournal == nil)
    unsaved.behaviorPanel?.close()
}

@MainActor
@Test func journalKeepsRequestsSayingsAndRepeatedDecisions() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let controller = PetController(
        pet: try PetSprite(), schedule: { _, _ in }, now: PetController.EventTime.noon)
    let noon = PetController.EventTime.noon().local
    var journal = Journal(directory: directory)
    // До появления на экране записывать нечего.
    journal.record(
        controller.currentBehavior(), status: controller.currentStatus(), after: [], at: noon)
    controller.place(in: CGRect(x: 0, y: 0, width: 900, height: 300))
    controller.start(walkingTo: nil)
    journal.record(
        controller.currentBehavior(), status: controller.currentStatus(), after: [], at: noon)
    journal.record(
        controller.currentBehavior(), status: controller.currentStatus(),
        after: [
            .play(.idleClip("blink")), .play(.idleClip("request")), .play(.idleClip("bowlMeow")),
            .say("Мрр"),
        ], at: noon)
    for _ in 0..<2 {
        controller.startActivity(.habit(.wash))
        journal.record(
            controller.currentBehavior(), status: controller.currentStatus(), after: [], at: noon)
        // Повторный снимок того же занятия ничего не добавляет.
        journal.record(
            controller.currentBehavior(), status: controller.currentStatus(), after: [], at: noon)
        // Сон Mac обрывает умывание, следующее начинается с того же решения.
        controller.systemDidWake()
    }
    let needs = ["сытость 100", "энергия 100", "настроение 100"]
    let wash =
        ["Занятие", "Кошачий быт", "Умыться · вручную", "Сравнение оценок пропущено"] + needs
    let rows = try entries(in: directory)
    #expect(
        rows == [
            ["Занятие", "Покой", "", ""] + needs,
            ["Просьба", "Молча просит внимания"],
            ["Просьба", "Мяукает у миски"],
            ["Реплика", "Мрр"],
            wash, wash,
        ])
}

@MainActor
@Test func journalStartsAFilePerDayAndRemovesOnlyItsOldOnes() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: directory) }
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    // Вместе с двумя новыми днями получится на один файл больше, чем храним.
    let old = (1..<Journal.daysKept).map { String(format: "2000-11-%02d.tsv", $0) }
    for name in old + ["1999-notes.tsv"] {
        try Data("было\n".utf8).write(to: directory.appending(path: name))
    }
    // Папка с именем журнала — чужая, даже если она самая старая.
    let folder = directory.appending(path: "1998-11-01.tsv")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("чужое".utf8).write(to: folder.appending(path: "заметка"))
    var journal = Journal(directory: directory)
    let noon = PetController.EventTime.noon().local
    journal.interrupt("Сенека скрыт", at: noon)
    journal.interrupt("Сенека скрыт", at: noon)
    // День считаем по местным часам: в Москве уже второе января.
    let moscow = try #require(TimeZone(secondsFromGMT: 3 * 3600))
    journal.interrupt(
        "Сенека скрыт", at: LocalTime(date: noon.date.addingTimeInterval(9.5 * 3600), zone: moscow))
    #expect(
        try files.contentsOfDirectory(atPath: directory.path).sorted()
            == ["1998-11-01.tsv", "1999-notes.tsv"] + old.dropFirst() + [
                "2001-01-01.tsv", "2001-01-02.tsv",
            ])
    #expect(try files.contentsOfDirectory(atPath: folder.path) == ["заметка"])
    #expect(try entries(in: directory).count == 2)
    #expect(
        try String(contentsOf: directory.appending(path: "2001-01-02.tsv"), encoding: .utf8)
            == "2001-01-02 00:30:00+0300\tПерерыв\tСенека скрыт\n")
    // Часы ушли назад, и сегодняшний файл оказался старше тридцати накопленных.
    for _ in 0..<2 {
        journal.interrupt(
            "Сенека скрыт",
            at: LocalTime(date: noon.date.addingTimeInterval(-730 * 24 * 3600), zone: .gmt))
    }
    #expect(try entries(in: directory, day: "1999-01-02").count == 2)
}
