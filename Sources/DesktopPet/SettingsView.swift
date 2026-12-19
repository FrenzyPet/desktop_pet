import PetCore
import SwiftUI

@MainActor
@Observable
final class AppearancePreview {
    private(set) var pet: PetSprite
    var failed = false
    var frame: AnimationManifest.Clip.Frame?

    var image: CGImage? {
        frame.map(pet.image(for:)) ?? pet.portrait
    }

    init(pet: PetSprite) {
        self.pet = pet
    }

    func select(coat: String? = nil, eyes: String? = nil) {
        let coat = coat ?? pet.coat
        let eyes = eyes ?? pet.eyes
        guard coat != pet.coat || eyes != pet.eyes else { return }
        do {
            pet = try PetSprite(coat: coat, eyes: eyes)
        } catch {
            failed = true
            NSLog("Не удалось примерить цвета Сенеки: %@", String(describing: error))
        }
    }
}

struct SettingsView: View {
    @Bindable var preview: AppearancePreview
    let apply: (PetSprite) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            AppearancePortrait(preview: preview)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Окрас").gridColumnAlignment(.leading)
                    choice(
                        "Рыжий", Color(red: 0.87, green: 0.56, blue: 0.33),
                        preview.pet.coat == "ginger"
                    ) {
                        preview.select(coat: "ginger")
                    }
                    choice(
                        "Серебристый", Color(red: 0.63, green: 0.68, blue: 0.77),
                        preview.pet.coat == "silver"
                    ) {
                        preview.select(coat: "silver")
                    }
                }
                GridRow {
                    Text("Глаза")
                    choice(
                        "Янтарные", Color(red: 1, green: 0.8, blue: 0.32),
                        preview.pet.eyes == "amber"
                    ) {
                        preview.select(eyes: "amber")
                    }
                    choice(
                        "Зелёные", Color(red: 0.34, green: 0.89, blue: 0.62),
                        preview.pet.eyes == "green"
                    ) {
                        preview.select(eyes: "green")
                    }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Отмена", action: cancel).keyboardShortcut(.cancelAction)
                Button("Применить") { apply(preview.pet) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 412)
        .alert("Не удалось примерить цвета", isPresented: $preview.failed) {
            Button("Закрыть", role: .cancel) {}
        }
    }

    private func choice(
        _ title: String, _ color: Color, _ selected: Bool, action: @escaping () -> Void
    ) -> some View {
        let border = RoundedRectangle(cornerRadius: 9)
        return Button(action: action) {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(.black.opacity(0.12)))
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "checkmark").font(.caption.bold())
                    .foregroundStyle(Color.accentColor).opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                selected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.04),
                in: border
            )
            .overlay(border.strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.2)))
            .contentShape(border)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            Ellipse().fill(.black.opacity(0.13)).frame(width: 214, height: 12).padding(.bottom, 16)
            if let image = preview.image {
                Canvas { context, size in
                    context.withCGContext { cg in
                        cg.interpolationQuality = .none
                        cg.translateBy(x: 0, y: size.height)
                        cg.scaleBy(x: 1, y: -1)
                        cg.draw(image, in: CGRect(origin: .zero, size: size))
                    }
                }
                .aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
                .frame(height: 192).padding(.bottom, 22)
            }
        }
        .frame(height: 236)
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
