/// По изменениям общего счётчика оцениваем темп печати. В сохранение не попадает.
struct TypingActivity {
    private var previous: UInt32?
    private var interval = 0.0
    private var pending: (presses: Double, seconds: Double)?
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
            pending = nil
            quietRemaining = 0
            return
        }
        let presses = Double(current - previous)
        // При двух нажатиях в секунду за три секунды ходьбы набирается только шесть.
        // Если нажатий мало, присоединяем предыдущий неполный интервал.
        let carry = presses < 8 ? pending : nil
        let total = presses + (carry?.presses ?? 0)
        let duration = interval + (carry?.seconds ?? 0)
        if total >= 8 && total >= duration * 1.5 {
            quietRemaining = 15
            pending = nil
        } else {
            pending = presses > 0 && presses < 8 ? (presses, interval) : nil
        }
    }
}
