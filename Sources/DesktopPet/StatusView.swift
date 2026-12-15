import PetCore
import SwiftUI

/// В поповере меняются только целые проценты, состояние и доступность действий.
struct PetStatus: Equatable {
    let satiety, energy, mood: Int
    let state: Mood
    let isHidden, isNapping, isWaitingForLunch, isRecovering, canFeed, canPet: Bool

    @MainActor
    init(_ controller: PetController) {
        let sleep = controller.simulation.sleep
        let needs = sleep.needs
        satiety = Int((needs.satiety * 100).rounded())
        energy = Int((needs.energy * 100).rounded())
        mood = Int((needs.mood * 100).rounded())
        state = sleep.mood
        isHidden = controller.simulation.isSuspended
        isNapping = controller.simulation.isNapping
        isWaitingForLunch = controller.simulation.isWaitingForLunch
        isRecovering = sleep.isRecovering
        canFeed = controller.canFeed
        canPet = controller.canPet
    }

    var description: String {
        if isNapping { return "Спит" }
        if isWaitingForLunch { return "Ждёт обеда" }
        return switch state {
        case .serene: "Безмятежен"
        case .content: "Доволен"
        case .bored: "Скучает"
        case .hungry: "Голоден"
        case .sleepy: "Хочет спать"
        case .aloof: "Отстранён"
        }
    }
}

struct StatusView: View {
    var status: PetStatus
    let portrait: CGImage?
    let controller: PetController
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let portrait {
                    Image(decorative: portrait, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 48)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Сенека").font(.title2.bold())
                    Text(status.description).foregroundStyle(.secondary)
                }
                Spacer()
                if status.isHidden {
                    Label("Скрыт", systemImage: "eye.slash").foregroundStyle(.secondary)
                }
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть статус")
                .help("Закрыть статус")
            }
            Divider()
            gauge("Сытость", symbol: "fish.fill", color: .orange, percent: status.satiety)
            gauge("Энергия", symbol: "bolt.fill", color: .teal, percent: status.energy)
            gauge("Настроение", symbol: "heart.fill", color: .pink, percent: status.mood)
            Divider()
            HStack(spacing: 10) {
                Button(action: controller.feed) {
                    Label("Покормить", systemImage: "fork.knife")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!status.canFeed)
                Button(action: controller.strokePet) {
                    Label("Погладить", systemImage: "hand.raised")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!status.canPet)
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 328)
        // Пока Сенека досыпает, обычных событий для обновления процентов может не быть.
        .task(id: status.isRecovering) {
            while controller.simulation.sleep.isRecovering {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                _ = controller.currentStatus()
            }
        }
    }

    private func gauge(_ title: String, symbol: String, color: Color, percent: Int) -> some View {
        VStack(spacing: 5) {
            HStack {
                Image(systemName: symbol).frame(width: 16).foregroundStyle(color)
                Text(title)
                Spacer()
                Text("\(percent)%").monospacedDigit()
            }
            GeometryReader { geometry in
                Capsule().fill(.quaternary)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color)
                            .frame(width: geometry.size.width * CGFloat(percent) / 100)
                    }
            }
            .frame(height: 7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(percent)%")
    }
}
