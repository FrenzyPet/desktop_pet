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
    static let coats = [(key: "ginger", title: "Рыжий"), (key: "silver", title: "Серебристый")]
    static let eyes = [(key: "amber", title: "Янтарные"), (key: "green", title: "Зелёные")]

    @Bindable var preview: AppearancePreview
    let apply: (PetSprite) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            AppearancePortrait(preview: preview)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Окрас").gridColumnAlignment(.leading)
                    ForEach(Self.coats, id: \.key) { coat in
                        let fur = preview.pet.palette?.coats[coat.key]?["fur"]
                        choice(coat.title, fur, preview.pet.coat == coat.key) {
                            preview.select(coat: coat.key)
                        }
                    }
                }
                GridRow {
                    Text("Глаза")
                    ForEach(Self.eyes, id: \.key) { eyes in
                        let iris = preview.pet.palette?.eyes[eyes.key]
                        choice(eyes.title, iris, preview.pet.eyes == eyes.key) {
                            preview.select(eyes: eyes.key)
                        }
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
        _ title: String, _ hex: String?, _ selected: Bool, action: @escaping () -> Void
    ) -> some View {
        let border = RoundedRectangle(cornerRadius: 9)
        return Button(action: action) {
            HStack(spacing: 7) {
                if let hex, let rgb = UInt32(hex, radix: 16) {
                    let color = Color(
                        .sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
                        blue: Double(rgb & 255) / 255)
                    Circle().fill(color).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.black.opacity(0.12)))
                }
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
