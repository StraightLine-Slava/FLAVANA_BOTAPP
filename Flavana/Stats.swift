import SwiftUI

/// «Таблица отношений» — считается из того, что вы и так делаете в приложении.
struct RelationStats {
    var overall: Int
    var warmth: Double, warmthCount: Int
    var attention: Double
    var speed: Double, speedText: String
    var words: Double
    var chat: Double, chatCount: Int
    var hammers: Int
    var streak: Int
    var days: Int?

    var mood: String {
        switch overall {
        case 85...: return "Горячо"
        case 65..<85: return "Тепло"
        case 45..<65: return "Ровно"
        default: return "Нужен разговор"
        }
    }
}

struct PersonStats {
    var tenderness: Double, tendernessCount: Int
    var responsiveness: Double
    var speed: Double, speedText: String
}

enum Stats {
    static func multiplier(_ s: Signal) -> Int {
        guard let r = s.label.range(of: "×"), let n = Int(s.label[r.upperBound...].trimmingCharacters(in: .whitespaces)) else { return 1 }
        return max(1, n)
    }

    static func isWarm(_ s: Signal) -> Bool { s.tone == .warm && !s.isQuestion }

    /// Минуты от тревожного сигнала до первого ответа второго человека.
    static func replyMinutes(_ s: Signal) -> Double? {
        guard let r = s.sortedReplies.first(where: { $0.sender != s.sender }) else { return nil }
        return max(0, r.createdAt.timeIntervalSince(s.createdAt) / 60)
    }

    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted(); let m = s.count / 2
        return s.count % 2 == 0 ? (s[m - 1] + s[m]) / 2 : s[m]
    }

    static func speedText(_ minutes: Double?) -> String {
        guard let m = minutes else { return "—" }
        if m < 1 { return "< 1 мин" }
        if m < 60 { return "\(Int(m.rounded())) мин" }
        return String(format: "%.1f ч", m / 60)
    }

    static func speedBar(_ minutes: Double?) -> Double {
        guard let m = minutes else { return 0.5 }
        return min(1, max(0.06, 1 - m / 120))
    }

    static func relation(signals: [Signal], messages: [Message], since: Date?) -> RelationStats {
        let now = Date()
        let week = now.addingTimeInterval(-7 * 86_400)
        let month = now.addingTimeInterval(-30 * 86_400)

        let warm7 = signals.filter { $0.createdAt > week && isWarm($0) }.reduce(0) { $0 + multiplier($1) }
        let care30 = signals.filter { $0.createdAt > month && $0.tone == .care }
        let answered = care30.compactMap(replyMinutes)
        let attention = care30.isEmpty ? 1 : Double(answered.count) / Double(care30.count)
        let med = median(answered)
        let words = care30.isEmpty ? 1 : Double(care30.filter { $0.saidBefore != false }.count) / Double(care30.count)
        let msgs7 = messages.filter { $0.createdAt > week }.count
        let hammers7 = signals.filter { $0.createdAt > week && $0.kind == "hammer" }.reduce(0) { $0 + multiplier($1) }

        let warmth = min(1, Double(warm7) / 30)
        let chat = min(1, Double(msgs7) / 100)
        let speed = speedBar(med)
        let raw = (warmth * 0.25 + attention * 0.3 + speed * 0.15 + words * 0.15 + chat * 0.15) * 100 - Double(hammers7) * 2
        let overall = Int(min(100, max(5, raw)).rounded())

        // Серия: дни подряд (до сегодня или вчера) с хотя бы одним тёплым сигналом
        let cal = Calendar.current
        let warmDays = Set(signals.filter(isWarm).map { cal.startOfDay(for: $0.createdAt) })
        var day = cal.startOfDay(for: now)
        if !warmDays.contains(day) { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var streak = 0
        while warmDays.contains(day) {
            streak += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }

        let days = since.map { cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: cal.startOfDay(for: now)).day ?? 0 }

        return RelationStats(overall: overall, warmth: warmth, warmthCount: warm7, attention: attention,
                             speed: speed, speedText: speedText(med), words: words, chat: chat, chatCount: msgs7,
                             hammers: hammers7, streak: streak, days: days)
    }

    static func person(_ p: Person, signals: [Signal]) -> PersonStats {
        let now = Date()
        let week = now.addingTimeInterval(-7 * 86_400)
        let month = now.addingTimeInterval(-30 * 86_400)
        let warm = signals.filter { $0.sender == p && $0.createdAt > week && isWarm($0) }.reduce(0) { $0 + multiplier($1) }
        let incoming = signals.filter { $0.sender == p.other && $0.createdAt > month && $0.tone == .care }
        let times = incoming.compactMap { s -> Double? in
            guard let r = s.sortedReplies.first(where: { $0.sender == p }) else { return nil }
            return max(0, r.createdAt.timeIntervalSince(s.createdAt) / 60)
        }
        let resp = incoming.isEmpty ? 1 : Double(times.count) / Double(incoming.count)
        let med = median(times)
        return PersonStats(tenderness: min(1, Double(warm) / 20), tendernessCount: warm,
                           responsiveness: resp, speed: speedBar(med), speedText: speedText(med))
    }

    /// «Уровень обиды» для того, кто смотрит: неотвеченные тревожные сигналы второго за сутки (удар молотка ×N = N звёзд).
    static func hurtStars(for me: Person, signals: [Signal]) -> Int {
        let day = Date().addingTimeInterval(-86_400)
        let open = signals.filter {
            $0.sender == me.other && $0.tone == .care && $0.createdAt > day &&
            !($0.replies ?? []).contains(where: { $0.sender == me })
        }
        return min(5, open.reduce(0) { $0 + ($1.kind == "hammer" ? multiplier($1) : 1) })
    }
}

// MARK: - Views

/// Сегментная шкала: 10 делений, как в игровом меню.
struct SegmentBar: View {
    let value: Double
    var color: Color = .white
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<10, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Double(i) < (value * 10).rounded() ? color : Color.white.opacity(0.14))
                    .frame(height: 6)
            }
        }
        .animation(.spring(duration: 0.6), value: value)
    }
}

struct StatRow: View {
    let label: String
    let value: Double
    let text: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label.uppercased()).font(.caption2.weight(.heavy)).tracking(1.6)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(text).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
            }
            SegmentBar(value: value, color: color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Обратная сторона сердца.
struct RelationsBoard: View {
    let stats: RelationStats
    let onSetSince: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ОТНОШЕНИЯ").font(.caption2.weight(.heavy)).tracking(3).foregroundStyle(Color(hex: 0xFF7385))
                    Text(stats.mood).font(Theme.italic(22)).foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Text("\(stats.overall)").font(Theme.display(64)).foregroundColor(.white).monospacedDigit()
                    + Text("%").font(Theme.display(28)).foregroundColor(.white.opacity(0.6))
            }

            VStack(spacing: 14) {
                StatRow(label: "Тепло", value: stats.warmth, text: "\(stats.warmthCount) за неделю", color: Color(hex: 0xFFB36B))
                StatRow(label: "Внимание", value: stats.attention, text: "\(Int((stats.attention * 100).rounded()))% ответов")
                StatRow(label: "Скорость ответа", value: stats.speed, text: stats.speedText)
                StatRow(label: "Сказано словами", value: stats.words, text: "\(Int((stats.words * 100).rounded()))%")
                StatRow(label: "Переписка", value: stats.chat, text: "\(stats.chatCount) сообщ.")
                StatRow(label: "Удары молотком", value: min(1, Double(stats.hammers) / 15), text: "\(stats.hammers)",
                        color: Color(hex: 0xFF5A6E))
            }

            HStack(spacing: 10) {
                Button(action: onSetSince) {
                    fact(stats.days.map { "\($0)" } ?? "?", stats.days == nil ? "указать дату" : daysWord(stats.days ?? 0) + " вместе")
                }
                .buttonStyle(.plain)
                fact(stats.streak > 0 ? "🔥 \(stats.streak)" : "—", "дней тепла подряд")
            }
        }
        .padding(20)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
    }

    private func fact(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
            Text(caption).font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func daysWord(_ n: Int) -> String {
        let m10 = n % 10, m100 = n % 100
        if m10 == 1 && m100 != 11 { return "день" }
        if (2...4).contains(m10) && !(12...14).contains(m100) { return "дня" }
        return "дней"
    }
}

/// «Уровень обиды»: 5 звёзд в шапке. Гаснут, когда отвечаешь.
struct HurtStars: View {
    let count: Int
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(i < count ? Theme.care : Theme.line)
                    .scaleEffect(i < count && pulse ? 1.15 : 1)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever()) { pulse = true } }
        .accessibilityLabel("Уровень обиды: \(count) из 5")
    }
}

struct SinceSheet: View {
    @EnvironmentObject private var store: SignalStore
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("С какого дня вы вместе?").font(Theme.display(26)).foregroundStyle(Theme.ink)
            DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "ru_RU"))
            Button("Сохранить") {
                Task { await store.setSince(date); dismiss() }
            }
            .buttonStyle(BigButtonStyle(fill: Theme.ink, fg: Theme.bg))
        }
        .padding(22)
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { if let s = store.sinceDate { date = s } }
    }
}
