import PetCore
import SwiftUI

struct BehaviorView: View {
    var snapshot: BehaviorSnapshot
    let say: () -> Void
    let run: (BehaviorSnapshot.Candidate) -> Void
    var journal = false
    var setJournal: ((Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "pawprint.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .background(.tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.occupation.title).font(.title3.bold())
                    Text(snapshot.animation.stepTitle).foregroundStyle(.secondary)
                }
                Spacer()
                if snapshot.blocker == .hidden {
                    Label("Скрыт", systemImage: "eye.slash").foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Прогулки · оценки до поправки").font(.headline)
                candidate(.walk, score: snapshot.scores?.walk)
                candidate(.settle, score: snapshot.scores?.settle)
                Text("Другие занятия").font(.headline).padding(.top, 4)
                Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        action(.habit(.wash))
                        action(.habit(.stretch))
                    }
                    GridRow {
                        action(.habit(.yawn))
                        action(.habit(.scratch))
                    }
                    GridRow {
                        action(.hide)
                        action(.zoomies)
                    }
                    action(.ball(.classic)).gridCellColumns(2)
                    GridRow {
                        action(.ball(.lazy))
                        action(.ball(.kitten))
                    }
                }
                Text("Мудрец").font(.headline).padding(.top, 4)
                Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        action(.sage(.contemplate))
                        action(.sage(.slowBlink))
                    }
                    GridRow {
                        action(.sage(.longLook))
                        action(.sage(.observe))
                    }
                    GridRow {
                        action(.sage(.request))
                        Button(action: say) {
                            Text("Изречение").frame(maxWidth: .infinity)
                        }
                        .disabled(!snapshot.canSay)
                    }
                }
                Text(availability).foregroundStyle(.secondary).font(.callout)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Последний выбор").font(.headline)
                Text(snapshot.lastDecision?.title ?? "Выбора ещё не было").monospacedDigit()
                Text(snapshot.lastDecision?.detail ?? "Случайная поправка меняет оценку буханки")
                    .foregroundStyle(.secondary).font(.callout).monospacedDigit()
            }
            if let setJournal {
                Divider()
                Toggle(
                    "Вести журнал занятий",
                    isOn: Binding(get: { journal }, set: { setJournal($0) }))
            }
        }
        .lineLimit(1)
        .padding(18)
        .frame(width: 380)
    }

    private func candidate(_ choice: BehaviorSnapshot.Candidate, score: Double?) -> some View {
        HStack(spacing: 16) {
            Text(choice.title)
            Spacer()
            Text(score.map(number) ?? "—").monospacedDigit().fontWeight(.medium)
            Button("Запустить") { run(choice) }
                .disabled(!snapshot.canStart(choice))
                .accessibilityLabel("Запустить · \(choice.title)")
        }
    }

    private func action(_ choice: BehaviorSnapshot.Candidate) -> some View {
        Button {
            run(choice)
        } label: {
            Text(choice.title).frame(maxWidth: .infinity)
        }
        .disabled(!snapshot.canStart(choice))
    }

    private var availability: String {
        switch snapshot.blocker {
        case nil: "Можно выбрать занятие вручную"
        case .inactive: "Симуляция ещё не готова"
        case .hidden: "Для запуска покажи Сенеку"
        case .scripted: "Занятия отключены флагом -OverlayWalkTo"
        case .asleep: "Дождись пробуждения Сенеки"
        case .busy: "Дождись окончания занятия"
        case .noRoom: "Недостаточно места для прогулки"
        }
    }
}

private func number(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(2)))
}

extension BehaviorSnapshot.Decision {
    var title: String {
        switch self {
        case .manual(let choice): "\(choice.title) · вручную"
        case .spontaneous(let choice): "\(choice.title) · самостоятельно"
        case .hiding: "Прятки · самостоятельно"
        case .sharedBall: "Совместная игра"
        case .cursorDart: "Охота на курсор"
        case .typing: "Тихая компания"
        case .greeting: "Встреча хозяина"
        case .appSwitch: "Смена приложения"
        case .automatic(let choice, _, _): "\(choice.title) · самостоятельно"
        }
    }

    var detail: String {
        switch self {
        case .manual: return "Сравнение оценок пропущено"
        case .sharedBall: return "Хозяин взял мячик"
        case .cursorDart: return "Курсор мелькнул рядом с мордочкой"
        case .typing: return "Хозяин печатает. Полежу рядом"
        case .greeting: return "Хозяин вернулся. Пойду поздороваюсь"
        case .appSwitch(false): return "Что там изменилось?"
        case .appSwitch(true): return "Пойду посмотрю поближе"
        case .spontaneous(.ball(.lazy)): return "Решил слегка толкнуть мячик"
        case .spontaneous(.ball(.classic)): return "Захотел погонять мячик"
        case .spontaneous(.ball(.kitten)): return "На минутку вспомнил детство"
        case .spontaneous(.zoomies): return "Много энергии и есть где разбежаться"
        case .spontaneous(.sage(.request)): return "Проголодался или соскучился"
        case .spontaneous(.sage(.observe)): return "Устроился рядом с курсором"
        case .spontaneous: return "Остался на месте вместо прогулки"
        case .hiding(.game): return "Захотел поиграть"
        case .hiding(.solitude): return "Захотел побыть один"
        case .hiding(.overstimulated): return "Снова перегладили"
        case .automatic(_, let scores, let variation):
            let sign = variation < 0 ? "−" : "+"
            return
                "Сесть \(number(scores.walk))   ·   Буханка \(number(scores.settle)) \(sign) \(number(abs(variation)))"
        }
    }
}

extension BehaviorSnapshot.Candidate {
    fileprivate var title: String {
        switch self {
        case .walk: "Пройтись и сесть"
        case .settle: "Пройтись и лечь буханкой"
        case .hide: "Спрятаться"
        case .habit(.wash): "Умыться"
        case .habit(.stretch): "Потянуться"
        case .habit(.yawn): "Зевнуть"
        case .habit(.scratch): "Почесать за ухом"
        case .ball(.classic): "Поиграть с мячиком"
        case .ball(.lazy): "Ленивый толчок"
        case .ball(.kitten): "Безумный котёнок"
        case .zoomies: "Тыгыдык"
        case .sage(.contemplate): "Созерцать"
        case .sage(.slowBlink): "Медленно моргнуть"
        case .sage(.longLook): "Долгий взгляд"
        case .sage(.observe): "Понаблюдать"
        case .sage(.request): "Стоическая просьба"
        }
    }
}

extension BehaviorSnapshot.Occupation {
    var title: String {
        switch self {
        case .idle: "Покой"
        case .stroll: "Прогулка"
        case .habit: "Кошачий быт"
        case .sage: "Мудрец"
        case .zoomies: "Тыгыдык"
        case .sleep: "Сон"
        case .waking: "Пробуждение"
        case .lunch: "Ждёт обеда"
        case .meal: "Кормление"
        case .petting: "Поглаживание"
        case .pickup: "Перенос"
        case .play: "Игра"
        case .hunt: "Охота"
        case .hiding: "Прятки"
        }
    }
}

extension PetCommand.Animation {
    var stepTitle: String {
        switch self {
        case .pose(.sit): "Сидит"
        case .pose(.walk): "Идёт"
        case .pose(.run): "Мчится к краю экрана"
        case .pose(.trackBall): "Следит за мячиком"
        case .pose(.chase): "Догоняет мячик"
        case .pose(.fetch): "Несёт тебе мячик"
        case .pose(.pounce): "Прыгает за курсором"
        case .pose(.loaf): "Лежит буханкой"
        case .pose(.hide): "Торчит только хвост"
        case .pose(.held): "На руках"
        case .pose(.fall): "Падает"
        case .pose(.sleep): "Спит"
        case .transition(from: .fall, to: _): "Приземляется"
        case .transition(from: .sleep, to: _): "Просыпается"
        case .transition(_, .walk): "Встаёт на лапы"
        case .transition(_, .run): "Готовится к рывку"
        case .transition(.run, .sit): "Делает вид, что ничего не было"
        case .transition(_, .loaf): "Подбирает лапы"
        case .transition(_, .sleep): "Сворачивается клубком"
        case .transition: "Садится"
        case .eat: "Ест"
        case .idleClip("blink"): "Моргает"
        case .idleClip("glance"), .idleClip("loafGlance"): "Поворачивает голову"
        case .idleClip("slowBlink"), .idleClip("loafBlink"): "Медленно моргает"
        case .idleClip("contemplate"): "Смотрит вдаль"
        case .idleClip("longLook"): "Смотрит на тебя"
        case .idleClip("observe"): "Наблюдает за работой"
        case .idleClip("request"): "Молча просит внимания"
        case .idleClip("earTwitch"): "Шевелит ухом"
        case .idleClip("listen"), .idleClip("listenBack"), .idleClip("listenLoaf"),
            .idleClip("listenLoafBack"):
            "Прислушивается"
        case .idleClip("stalk"), .idleClip("stalkLoaf"): "Следит за добычей"
        case .idleClip("wiggle"): "Готовится к прыжку"
        case .idleClip("searchBall"): "Ищет мячик в тайнике"
        case .idleClip("lowerBall"): "Кладёт мячик"
        case .idleClip("watchBall"): "Примеряется"
        case .idleClip("nudgeBall"): "Лениво трогает мячик"
        case .idleClip("stopBall"): "Останавливает мячик"
        case .idleClip("batBall"): "Подбивает мячик"
        case .idleClip("quickPin"): "Ловит на бегу"
        case .idleClip("quickSwing"): "Снова заносит лапу"
        case .idleClip("tapBall"): "Толкает мячик"
        case .idleClip("inviteBall"): "Зовёт тебя поиграть"
        case .idleClip("springBall"): "Готовится догнать мячик"
        case .idleClip("pinBall"): "Придерживает лапой"
        case .idleClip("swingPaw"): "Замахивается"
        case .idleClip("smackBall"): "Бьёт лапой"
        case .idleClip("catchBall"), .idleClip("catchThrow"): "Поймал!"
        case .idleClip("liftBall"): "Подбирает мячик"
        case .idleClip("deliverBall"): "Принёс!"
        case .idleClip("miss"): "Промахнулся"
        case .idleClip("tailTwitch"): "Шевелит хвостом"
        case .idleClip("purr"): "Мурчит"
        case .idleClip("hungry_stare"): "Смотрит голодным взглядом"
        case .idleClip("bowlTap"): "Стучит лапой по миске"
        case .idleClip("bowlMeow"): "Мяукает у миски"
        case .idleClip("peekEars"): "Показывает ушки"
        case .idleClip("peek"): "Выглядывает"
        case .idleClip("duck"): "Прячется от курсора"
        case .idleClip("peekAgain"): "Выглядывает снова"
        case .idleClip("reachHigh"), .idleClip("reachLow"): "Тянется лапой"
        case .idleClip("retreat"): "Убирает мордочку"
        case .idleClip("aloof"): "Отворачивается"
        case .idleClip("yawn"): "Зевает"
        case .idleClip("stretch"): "Потягивается"
        case .idleClip("wash"): "Умывается"
        case .idleClip("scratch"): "Чешет за ухом"
        case .idleClip("sulk"): "Обижается"
        case .idleClip(let name): name
        }
    }
}
