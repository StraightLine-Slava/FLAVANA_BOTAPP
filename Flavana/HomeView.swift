import SwiftUI

struct HomeView: View {
    let me: Person
    @EnvironmentObject private var store: SignalStore
    @AppStorage("me") private var meRaw = ""
    @Environment(\.openURL) private var openURL

    @State private var careKind: SignalKind?
    @State private var question = ""
    @State private var askToCall = false
    @State private var toast: String?
    @State private var confirmSwitch = false
    @State private var showChat = false
    @ObservedObject private var push = PushCenter.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                topBar
                header
                StatusPill(me: me)
                if !Config.isConfigured { setupBanner }
                CoupleStage(me: me) { ok, isHammer in
                    show(ok ? "Сигнал ушёл \(me.other.dative)" : "Нет связи. Сигнал не ушёл.")
                    if ok && isHammer {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askToCall = true }
                    }
                }
                signalsSection
                questionCard
                callCard
                FeedSection(me: me, showToast: show)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await store.reload() }
        .sheet(item: $careKind) { kind in
            CareSheet(me: me, kind: kind) { sent in
                guard sent else { return }
                show("Сигнал ушёл \(me.other.dative)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askToCall = true }
            }
            .presentationDetents([.large])
            .presentationCornerRadius(28)
        }
        .alert("Сигнал отправлен", isPresented: $askToCall) {
            if Telegram.id(me.other) != nil {
                Button("Позвонить \(me.other.dative)") { Telegram.open(me.other, with: openURL) }
            }
            Button("Потом", role: .cancel) {}
        } message: {
            Text("Голос лучше текста. Позвонить прямо сейчас?")
        }
        .confirmationDialog("Сменить, кто держит телефон?", isPresented: $confirmSwitch) {
            Button("Сменить") { meRaw = "" }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.bg)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: toast)
        .overlay(alignment: .bottomTrailing) {
            ChatButton(unread: store.unread(for: me)) { showChat = true }
                .padding(.trailing, 18)
                .padding(.bottom, toast == nil ? 18 : 74)
        }
        .fullScreenCover(isPresented: $showChat) {
            ChatView(me: me)
        }
        .onChange(of: push.openChat) { _, open in
            if open { showChat = true; push.openChat = false }
        }
        .onAppear {
            if push.openChat { showChat = true; push.openChat = false }
        }
    }

    private func show(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { if toast == text { toast = nil } }
    }

    // MARK: sections

    private var topBar: some View {
        HStack {
            Text("Ты: ").foregroundColor(Theme.muted) + Text(me.name).fontWeight(.semibold).foregroundColor(Theme.ink)
            Spacer()
            Button("сменить") { confirmSwitch = true }
                .font(.footnote).foregroundStyle(Theme.muted)
        }
        .font(.footnote)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Wordmark(size: 46)
            Text("сигнал раньше обиды").font(Theme.italic(19)).foregroundStyle(Theme.muted)
        }
    }

    private var setupBanner: some View {
        Text("Заполни Config.swift: адрес Supabase и ключ. Без них сигналы не уходят.")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.care)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.careSoft, in: RoundedRectangle(cornerRadius: 14))
    }

    private var signalsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Отправить сигнал")
                Text("Или словами").font(Theme.display(28)).foregroundStyle(Theme.ink)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(SignalKind.all) { kind in
                    SignalTile(kind: kind, me: me) {
                        if kind.tone == .care {
                            careKind = kind
                        } else {
                            Task {
                                let ok = await store.send(NewSignal(sender: me, kind: kind.id, tone: .warm,
                                                                    label: kind.label(for: me), said_before: nil,
                                                                    needs: [], body: nil))
                                ok ? Haptic.success() : Haptic.error()
                                show(ok ? "Сигнал ушёл \(me.other.dative)" : "Нет связи. Сигнал не ушёл.")
                            }
                        }
                    }
                }
            }
        }
    }

    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: "Вопрос")
            Text("Задать вопрос \(me.other.dative)").font(Theme.display(24)).foregroundStyle(Theme.ink)
            TextField("Например: во сколько ты освободишься?", text: $question, axis: .vertical)
                .lineLimit(2...5)
                .padding(14)
                .background(Theme.sunk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button("Отправить вопрос") {
                let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                Task {
                    let ok = await store.send(NewSignal(sender: me, kind: "question", tone: .warm, label: "Вопрос",
                                                        said_before: nil, needs: [], body: text))
                    if ok { question = ""; Haptic.success() } else { Haptic.error() }
                    show(ok ? "Вопрос ушёл \(me.other.dative)" : "Нет связи. Вопрос не ушёл.")
                }
            }
            .buttonStyle(BigButtonStyle(fill: Theme.ink, fg: Theme.bg))
            .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .card()
    }

    private var callCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Telegram.open(me.other, with: openURL)
            } label: {
                Label("Позвонить \(me.other.dative)", systemImage: "phone.fill")
            }
            .buttonStyle(BigButtonStyle(fill: Theme.warm, fg: Theme.bg))
            .disabled(Telegram.id(me.other) == nil)
            Text(Telegram.id(me.other) == nil
                 ? "Добавь Telegram ID \(me.other.genitive) в Config.swift."
                 : "Откроется чат в Telegram, там нажми на трубку.")
                .font(.footnote).foregroundStyle(Theme.muted)
        }
        .card()
    }
}

struct SignalTile: View {
    let kind: SignalKind
    let me: Person
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: kind.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.color(kind.tone))
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.label(for: me)).font(.callout.weight(.bold)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(kind.sub(for: me)).font(.caption).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
            .background(Theme.soft(kind.tone), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct StatusPill: View {
    let me: Person
    @EnvironmentObject private var store: SignalStore
    @State private var pulse = false

    var body: some View {
        let pending = store.pendingCare(for: me)
        let lastFromOther = store.signals.first { $0.sender == me.other }
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor(pending: pending != nil))
                .frame(width: 8, height: 8)
                .scaleEffect(pending != nil && pulse ? 1.6 : 1)
                .opacity(pending != nil && pulse ? 0.5 : 1)
            Text(text(pending: pending, last: lastFromOther))
                .font(.footnote.weight(pending != nil ? .semibold : .regular))
                .foregroundStyle(pending != nil ? Theme.care : Theme.muted)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().stroke(Theme.line))
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } }
    }

    private func dotColor(pending: Bool) -> Color {
        if pending { return Theme.care }
        return store.connection == .live ? Theme.warm : Theme.line
    }

    private func text(pending: Signal?, last: Signal?) -> String {
        if let pending { return "\(me.other.name) ждёт ответа: \(pending.label.lowercased())" }
        switch store.connection {
        case .connecting: return "Подключаемся…"
        case .offline: return "Нет связи, пробуем снова"
        case .live:
            if let last { return "Последний сигнал от \(me.other.genitive): \(last.createdAt.ago)" }
            return "На связи"
        }
    }
}

extension View {
    func card() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.line))
    }
}
