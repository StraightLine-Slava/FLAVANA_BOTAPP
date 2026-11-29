import SwiftUI

struct FeedSection: View {
    let me: Person
    let showToast: (String) -> Void
    @EnvironmentObject private var store: SignalStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Между нами")
                Text("Лента").font(Theme.display(28)).foregroundStyle(Theme.ink)
            }
            if store.signals.isEmpty {
                Text(store.connection == .connecting ? "Загружаем сигналы…" : "Пока тихо. Первый сигнал появится здесь у вас обоих.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [6])))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(store.signals) { signal in
                        FeedItem(signal: signal, me: me, showToast: showToast)
                    }
                }
            }
        }
    }
}

struct FeedItem: View {
    let signal: Signal
    let me: Person
    let showToast: (String) -> Void
    @EnvironmentObject private var store: SignalStore
    @State private var writing = false
    @State private var draft = ""

    private var mine: Bool { signal.sender == me }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(mine ? "Ты → \(me.other.name)" : "\(signal.sender.name) → тебе")
                Spacer()
                Text(signal.createdAt.ago)
            }
            .font(.caption).foregroundStyle(Theme.muted)

            HStack(spacing: 8) {
                Circle().fill(Theme.color(signal.tone)).frame(width: 8, height: 8)
                Text(signal.isQuestion ? "Вопрос" : signal.label).font(.body.weight(.bold)).foregroundStyle(Theme.ink)
            }

            if signal.saidBefore == false {
                Text(mine ? "Ты говоришь об этом впервые"
                          : "Говорит об этом впервые, раньше не \(signal.sender.g("сказала", "сказал"))")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            if let needs = signal.needs, !needs.isEmpty {
                Text("Нужно: " + needs.joined(separator: ", ").lowercased())
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            if let body = signal.body, !body.isEmpty {
                Text("«\(body)»").font(Theme.italic(19)).foregroundStyle(Theme.ink)
            }

            if !signal.sortedReplies.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Divider().overlay(Theme.line)
                    ForEach(signal.sortedReplies) { reply in
                        (Text(reply.sender == me ? "Ты: " : "\(reply.sender.name): ").fontWeight(.bold)
                         + Text(reply.body))
                            .font(.subheadline).foregroundStyle(Theme.ink)
                    }
                }
            }

            if !mine { replyControls }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(mine ? Color.clear : Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(!mine && signal.tone == .care ? Theme.care : Theme.line,
                        style: StrokeStyle(lineWidth: !mine && signal.tone == .care ? 1.5 : 1, dash: mine ? [5] : []))
        )
    }

    @ViewBuilder
    private var replyControls: some View {
        FlowLayout(spacing: 6) {
            ForEach(signal.isQuestion ? SignalKind.questionReplies : SignalKind.quickReplies, id: \.self) { text in
                Pill(text: text) { send(text) }
            }
            if !writing { Pill(text: "Свой ответ…") { writing = true } }
        }
        if writing {
            HStack(spacing: 8) {
                TextField("Ответ", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(12)
                    .background(Theme.sunk, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button {
                    send(draft)
                } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.bold))
                        .frame(width: 42, height: 42)
                        .foregroundStyle(Theme.bg)
                        .background(Theme.ink, in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func send(_ text: String) {
        Task {
            let ok = await store.reply(to: signal.id, from: me, text: text)
            if ok { draft = ""; writing = false; Haptic.success() } else { Haptic.error() }
            showToast(ok ? "Ответ ушёл \(me.other.dative)" : "Нет связи. Ответ не ушёл.")
        }
    }
}
