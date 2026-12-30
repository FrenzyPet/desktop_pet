import PetCore
import ServiceManagement
import SwiftUI

@MainActor
@Observable
final class AppearancePreview {
    enum Failure: Identifiable {
        case colors, existingSave, save, enableLogin, disableLogin
        var id: Self { self }
    }

    private(set) var pet: PetSprite
    var size: PetSize
    var dayShift: DayShift
    var soundEnabled: Bool
    var bowlSoundEnabled: Bool
    var meowEnabled: Bool
    var trillsEnabled: Bool
    var sayingFrequency: SayingFrequency
    /// nil — экран в этом окне не меняли.
    var display: String?
    var failure: Failure?
    var frame: AnimationManifest.Clip.Frame?

    var image: CGImage? {
        frame.map(pet.image(for:)) ?? pet.portrait
    }

    init(
        pet: PetSprite, dayShift: DayShift, soundEnabled: Bool, bowlSoundEnabled: Bool,
        meowEnabled: Bool, trillsEnabled: Bool, sayingFrequency: SayingFrequency
    ) {
        self.dayShift = dayShift
        self.soundEnabled = soundEnabled
        self.bowlSoundEnabled = bowlSoundEnabled
        self.meowEnabled = meowEnabled
        self.trillsEnabled = trillsEnabled
        self.sayingFrequency = sayingFrequency
        self.pet = pet
        size = pet.petSize
    }

    func select(coat: String? = nil, eyes: String? = nil) {
        let coat = coat ?? pet.coat
        let eyes = eyes ?? pet.eyes
        guard coat != pet.coat || eyes != pet.eyes else { return }
        do {
            pet = try PetSprite(coat: coat, eyes: eyes)
        } catch {
            failure = .colors
            NSLog("Не удалось примерить цвета Сенеки: %@", String(describing: error))
        }
    }
}

extension PetSize {
    fileprivate var title: String {
        switch self {
        case .small: "Маленький"
        case .regular: "Обычный"
        case .large: "Большой"
        }
    }
}

extension SayingFrequency {
    fileprivate var title: String {
        switch self {
        case .off: "Молчит"
        case .rare: "Редко"
        case .regular: "Обычно"
        }
    }
}

extension DayShift {
    fileprivate var title: String {
        switch self {
        case .early: "Жаворонок"
        case .regular: "Обычный кот"
        case .late: "Сова"
        }
    }

    fileprivate var summary: String {
        switch self {
        case .early: "Весь день на 2 часа раньше"
        case .regular: "Обычное расписание"
        case .late: "Весь день на 2 часа позже"
        }
    }

    fileprivate var wakeTime: String {
        func clock(_ minutes: Int) -> String {
            String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }
        return "\(clock(wakeWindow.lowerBound))–\(clock(wakeWindow.upperBound))"
    }
}

struct SettingsView: View {
    static let coats = [
        (key: "ginger", title: "Рыжий"), (key: "silver", title: "Серебристый"),
        (key: "brownTabby", title: "Коричневый табби"),
        (key: "blackSmoke", title: "Чёрный дымчатый"),
    ]
    static let eyes = [
        (key: "copper", title: "Медные"), (key: "amber", title: "Янтарные"),
        (key: "gold", title: "Золотые"), (key: "green", title: "Зелёные"),
        (key: "blue", title: "Голубые"),
    ]

    @Bindable var preview: AppearancePreview
    var displays: [Display]
    var currentDisplay: String?
    let login: LoginPreference?
    let welcome: Bool
    let apply: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: welcome ? (login == nil ? 18 : 14) : 9) {
            AppearancePortrait(preview: preview)
            VStack(alignment: .leading, spacing: 8) {
                Text("Окрас").font(.headline)
                LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 8) {
                    ForEach(Self.coats, id: \.key) { coat in
                        let selected = preview.pet.coat == coat.key
                        choice(coat.title, selected) {
                            HStack(spacing: 7) {
                                swatch(preview.pet.palette?.coats[coat.key]?["fur"], size: 14)
                                Text(coat.title)
                                Spacer(minLength: 0)
                                checkmark(selected)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                        } action: {
                            preview.select(coat: coat.key)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Глаза").font(.headline)
                HStack(spacing: 6) {
                    ForEach(Self.eyes, id: \.key) { eyes in
                        let selected = preview.pet.eyes == eyes.key
                        choice(eyes.title, selected) {
                            VStack(spacing: 5) {
                                swatch(preview.pet.palette?.eyes[eyes.key], size: 24)
                                    .overlay {
                                        Capsule().fill(.black.opacity(0.82)).frame(
                                            width: 7, height: 18)
                                        Circle().fill(.white).frame(width: 4, height: 4).offset(
                                            x: -3, y: -5)
                                    }
                                Text(eyes.title).font(.callout)
                            }
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .overlay(alignment: .topTrailing) {
                                checkmark(selected).padding(5)
                            }
                        } action: {
                            preview.select(eyes: eyes.key)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Размер").font(.headline)
                options(PetSize.allCases, selection: $preview.size, title: \.title)
            }
            if !welcome {
                daySchedule
                VStack(alignment: .leading, spacing: 8) {
                    Text("Звуки").font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        GridRow {
                            Toggle("Мурчание", isOn: $preview.soundEnabled)
                            Toggle("Звон миски", isOn: $preview.bowlSoundEnabled)
                        }
                        GridRow {
                            Toggle("Мяуканье", isOn: $preview.meowEnabled)
                            Toggle("Трели и чириканье", isOn: $preview.trillsEnabled)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Одной строкой, чтобы окно помещалось по высоте на экране 1440×900.
                HStack {
                    Text("Изречения").font(.headline)
                    Spacer()
                    Picker("Изречения", selection: $preview.sayingFrequency) {
                        ForEach(SayingFrequency.allCases, id: \.self) { Text($0.title) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if offersDisplays {
                    HStack {
                        Text("Экран").font(.headline)
                        Spacer()
                        Picker("Экран", selection: display) {
                            ForEach(displays, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
            }
            if let login {
                LoginRow(login: login)
            }
            Divider()
            HStack {
                Spacer()
                Button(welcome ? "Выйти" : "Отмена", action: cancel).keyboardShortcut(.cancelAction)
                Button(welcome ? "Познакомиться" : "Применить", action: apply)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 424)
        .alert(item: $preview.failure) { failure in
            switch failure {
            case .colors:
                Alert(
                    title: Text("Не удалось примерить цвета"),
                    dismissButton: .cancel(Text("Закрыть")))
            case .existingSave:
                Alert(
                    title: Text("У Сенеки уже есть сохранение"),
                    message: Text(
                        "Во время примерки появился файл state.json. Он остался без изменений. "
                            + "Чтобы загрузить его, откройте приложение заново."),
                    dismissButton: .default(Text("Выйти"), action: cancel))
            case .save:
                Alert(
                    title: Text("Не удалось сохранить выбор"),
                    message: Text(
                        "Проверьте свободное место и права на запись в папку DesktopPet. "
                            + "Затем снова нажмите «Познакомиться»."),
                    dismissButton: .cancel(Text("Вернуться к примерке")))
            case .enableLogin, .disableLogin:
                Alert(
                    title: Text(
                        failure == .disableLogin
                            ? "Не удалось подтвердить отключение автозапуска"
                            : "Не удалось подтвердить включение автозапуска"),
                    message: Text("Проверьте объекты входа в системных настройках macOS."),
                    primaryButton: .default(Text("Настройки macOS…")) {
                        cancel()
                        SMAppService.openSystemSettingsLoginItems()
                    },
                    secondaryButton: .cancel(Text("Закрыть"), action: cancel))
            }
        }
    }

    var offersDisplays: Bool { displays.count > 1 }
    /// Экран, выбранный в этом окне, пока он подключён.
    var chosenDisplay: String? { displays.first { $0.id == preview.display }?.id }
    var shownDisplay: String? { chosenDisplay ?? currentDisplay }

    private var display: Binding<String?> {
        Binding(get: { shownDisplay }, set: { preview.display = $0 })
    }

    private var daySchedule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Распорядок дня").font(.headline)
                Spacer()
                Text("Подъём \(preview.dayShift.wakeTime)")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            options(DayShift.allCases, selection: $preview.dayShift, title: \.title)
            Text("\(preview.dayShift.summary). Смена режима в 06:00.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func options<Value: Hashable>(
        _ values: [Value], selection: Binding<Value>, title: KeyPath<Value, String>
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { value in
                let selected = selection.wrappedValue == value
                let label = value[keyPath: title]
                choice(label, selected) {
                    Text(label)
                        .padding(.trailing, 8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .overlay(alignment: .trailing) {
                            checkmark(selected).padding(.trailing, 8)
                        }
                } action: {
                    selection.wrappedValue = value
                }
            }
        }
    }

    private func swatch(_ hex: String?, size: CGFloat) -> some View {
        let rgb = UInt32(hex ?? "", radix: 16) ?? 0
        let color = Color(
            .sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
            blue: Double(rgb & 255) / 255)
        return Circle().fill(color).frame(width: size, height: size)
            .overlay(Circle().strokeBorder(.black.opacity(0.12)))
    }

    private func checkmark(_ selected: Bool) -> some View {
        Image(systemName: "checkmark").font(.caption.bold())
            .foregroundStyle(Color.accentColor).opacity(selected ? 1 : 0)
    }

    private func choice(
        _ title: String, _ selected: Bool, @ViewBuilder label: () -> some View,
        action: @escaping () -> Void
    ) -> some View {
        let border = RoundedRectangle(cornerRadius: 9)
        return Button(action: action) {
            label()
                .background(
                    selected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.04),
                    in: border
                )
                .overlay(
                    border.strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.2))
                )
                .contentShape(border)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LoginRow: View {
    @Bindable var login: LoginPreference

    var body: some View {
        HStack {
            switch login.status {
            case .enabled, .notRegistered, .notFound:
                Toggle(isOn: $login.enabled) {
                    Text("Запускать Сенеку при входе в macOS")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            case .requiresApproval:
                Text("Автозапуск выключен в macOS")
                Spacer()
                Button("Настройки macOS…") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link)
            default:
                Text("Автозапуск недоступен").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(height: 26)
    }
}

private struct AppearancePortrait: View {
    let preview: AppearancePreview
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            let colors: [Color] =
                scheme == .dark
                ? [
                    Color(red: 0.14, green: 0.19, blue: 0.29),
                    Color(red: 0.34, green: 0.33, blue: 0.42),
                ]
                : [
                    Color(red: 0.79, green: 0.89, blue: 0.91),
                    Color(red: 1, green: 0.94, blue: 0.84),
                ]
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.black.opacity(0.07)).frame(height: 36)
            let scale = preview.size.scale
            Ellipse().fill(.black.opacity(0.13))
                .frame(width: 54 * scale, height: 4 * scale).padding(.bottom, 20 - 2 * scale)
            if let image = preview.image {
                Canvas { context, size in
                    context.withCGContext { cg in
                        cg.interpolationQuality = .none
                        cg.translateBy(x: 0, y: size.height)
                        cg.scaleBy(x: 1, y: -1)
                        cg.draw(image, in: CGRect(origin: .zero, size: size))
                    }
                }
                .frame(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                .padding(.bottom, 20)
            }
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            var routine = IdleRoutine()
            var rng = SystemRandomNumberGenerator()
            defer { preview.frame = nil }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(routine.pause(using: &rng)))
                    let name = routine.nextClip(for: .content)
                    guard let clip = preview.pet.manifest.clips[name] else { return }
                    for step in clip.frames {
                        preview.frame = step
                        try await Task.sleep(for: .milliseconds(step.ms))
                    }
                    preview.frame = nil
                }
            } catch { return }
        }
    }
}
