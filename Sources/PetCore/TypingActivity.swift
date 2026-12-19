/// Из двух показаний общего счётчика оцениваем темп печати. В сохранение не попадает.
struct TypingActivity {
    private var previous: UInt32?
    private var interval = 0.0
    private var quietRemaining = 0.0

    var isActive: Bool { quietRemaining > 0 }

    mutating func advance(by elapsed: Double, count: () -> UInt32) {
        guard elapsed.isFinite, elapsed >= 0 else { return }
        interval += elapsed
        quietRemaining = max(0, quietRemaining - elapsed)
        // Пользуемся событиями симуляции. Даже во время ходьбы не опрашиваем каждый кадр.
        guard previous == nil || interval >= 3 else { return }
        let current = count()
        defer {
            previous = current
            interval = 0
        }
        guard let previous, current >= previous, interval <= 35 else {
            quietRemaining = 0
            return
        }
        let presses = Double(current - previous)
        if presses >= 8 && presses >= interval * 1.5 {
            // Оставляем время задуматься между фразами.
            quietRemaining = 15
        }
    }
}
