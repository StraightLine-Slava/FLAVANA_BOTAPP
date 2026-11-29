import SwiftUI

/// Короткая пауза перед тревожным сигналом: сказал(а) ли словами, что нужно, своими словами.
struct CareSheet: View {
    let me: Person
    let kind: SignalKind
    let onDone: (Bool) -> Void

    @EnvironmentObject private var store: SignalStore
    @Environment(\.dismiss) private var dismiss

    @State private var saidBefore: Bool?
    @State private var needs: Set<String> = []
    @State private var text = ""
    @State private var sending = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Перед тем как обидеться")
                    Text(kind.label(for: me)).font(Theme.display(32)).foregroundStyle(Theme.ink)
                    Text("Пара вопросов. Это займёт минуту.").font(.subheadline).foregroundStyle(Theme.muted)
                }

                question("Ты уже \(me.g("сказала", "сказал")) \(me.other.dative) об этом словами?") {
                    FlowLayout {
                        Pill(text: me.g("Да, сказала", "Да, сказал"), on: saidBefore == true) { saidBefore = true }
                        Pill(text: "Ещё нет", on: saidBefore == false) { saidBefore = false }
                    }
                    if saidBefore == false {
                        Text("Тогда этот сигнал и есть первый шаг. \(me.other.name) не угадывает мысли, а узнает прямо сейчас.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                }

                question("Что тебе сейчас нужно?") {
                    FlowLayout {
                        ForEach(SignalKind.needs(for: me), id: \.self) { need in
                            Pill(text: need, on: needs.contains(need)) {
                                if needs.contains(need) { needs.remove(need) } else { needs.insert(need) }
                            }
                        }
                    }
                }

                Text("Если сейчас уйти или замолчать, это вас сблизит или отдалит?")
                    .font(Theme.italic(21))
                    .foregroundStyle(Theme.ink)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.careSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                question("Скажи своими словами") {
                    TextField(me.g("Например: мне грустно сидеть одной, я думала, ты освободишься к часу",
                                   "Например: мне неприятно, что ты ушла, не сказав"),
                              text: $text, axis: .vertical)
                        .lineLimit(3...6)
                        .padding(14)
                        .background(Theme.sunk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("Необязательно.").font(.footnote).foregroundStyle(Theme.muted)
                }

                if failed {
                    Text("Нет связи. Сигнал не ушёл, попробуй ещё раз или позвони.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.care)
                }

                VStack(spacing: 10) {
                    Button(sending ? "Отправляем…" : "Отправить сигнал") { Task { await send() } }
                        .buttonStyle(BigButtonStyle(fill: Theme.care, fg: Theme.bg))
                        .disabled(sending)
                    Button("Не сейчас") { dismiss() }
                        .buttonStyle(BigButtonStyle(fill: Theme.sunk, fg: Theme.ink))
                }
            }
            .padding(22)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg.ignoresSafeArea())
    }

    @ViewBuilder
    private func question<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            content()
        }
    }

    private func send() async {
        sending = true
        failed = false
        let ordered = SignalKind.needs(for: me).filter { needs.contains($0) }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = await store.send(NewSignal(sender: me, kind: kind.id, tone: .care, label: kind.label(for: me),
                                            said_before: saidBefore, needs: ordered,
                                            body: body.isEmpty ? nil : body))
        sending = false
        if ok {
            Haptic.success()
            dismiss()
            onDone(true)
        } else {
            Haptic.error()
            failed = true
        }
    }
}
