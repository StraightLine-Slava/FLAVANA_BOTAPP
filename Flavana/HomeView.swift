import SwiftUI

/// Главный экран. Принцип: одна сцена, одно действие, ничего лишнего.
/// Видно только то, что требует внимания прямо сейчас; всё остальное — по запросу.
struct HomeView: View {
    let me: Person
    @EnvironmentObject private var store: SignalStore
    @AppStorage("me") private var meRaw = ""
    @Environment(\.openURL) private var openURL
    @ObservedObject private var push = PushCenter.shared

    @State private var showSignals = false
    @State private var showChat = false
    @State private var askToCall = false
    @State private var toast: String?
    @State private var confirmSwitch = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let pending = store.pendingCare(for: me) {
                    FeedItem(signal: pending, me: me, showToast: show)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                CoupleStage(me: me) { ok, isHammer in
                    show(ok ? "Сигнал ушёл \(me.other.dative)" : "Нет связи. Сигнал не ушёл.")
                    if ok && isHammer {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askToCall = true }
                    }
                }
                actions
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.spring(duration: 0.4), value: store.pendingCare(for: me)?.id)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await store.reload() }
        .sheet(isPresented: $showSignals) {
            SignalsSheet(me: me) { text, isCare in
                show(text)
                if isCare { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { askToCall = true } }
            }
            .presentationDetents([.large])
            .presentationCornerRadius(28)
        }
        .fullScreenCover(isPresented: $showChat) { ChatView(me: me) }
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

    private var header: some View {
        HStack(alignment: .center) {
            Wordmark(size: 26)
                .fixedSize()
            Spacer()
            let stars = Stats.hurtStars(for: me, signals: store.signals)
            if stars > 0 {
                HurtStars(count: stars)
            } else if store.connection == .offline {
                Text("нет связи").font(.caption).foregroundStyle(Theme.muted)
            }
            Menu {
                Text("Ты: \(me.name)")
                Button("Сменить, кто держит телефон") { confirmSwitch = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionButton(title: "Сигнал", icon: "sparkles", primary: true) { showSignals = true }
            ActionButton(title: "Чат", icon: "bubble.left.fill", badge: store.unread(for: me)) { showChat = true }
            ActionButton(title: "Звонок", icon: "phone.fill") { Telegram.open(me.other, with: openURL) }
                .disabled(Telegram.id(me.other) == nil)
        }
    }
}

struct ActionButton: View {
    let title: String
    let icon: String
    var primary = false
    var badge = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(primary ? Theme.bg : Theme.ink)
            .background(primary ? Theme.ink : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(primary ? Color.clear : Theme.line))
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(min(badge, 99))")
                        .font(.caption2.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                        .background(Theme.care, in: Capsule())
                        .padding(8)
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(badge > 0 ? "\(title), новых: \(badge)" : title)
    }
}

/// Всё, что раньше лежало на главном экране: сигналы словами, вопрос, история.
struct SignalsSheet: View {
    let me: Person
    let onSent: (String, Bool) -> Void

    @EnvironmentObject private var store: SignalStore
    @Environment(\.dismiss) private var dismiss
    @State private var careKind: SignalKind?
    @State private var question = ""
    @State private var showHistory = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Сигнал \(me.other.dative)")
                    Text("Что сейчас?").font(Theme.display(30)).foregroundStyle(Theme.ink)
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
                                    if ok { dismiss() }
                                    onSent(ok ? "Сигнал ушёл \(me.other.dative)" : "Нет связи. Сигнал не ушёл.", false)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Вопрос")
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Во сколько освободишься?", text: $question, axis: .vertical)
                            .lineLimit(1...4)
                            .padding(14)
                            .background(Theme.sunk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Button {
                            let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return }
                            Task {
                                let ok = await store.send(NewSignal(sender: me, kind: "question", tone: .warm, label: "Вопрос",
                                                                    said_before: nil, needs: [], body: text))
                                if ok { question = ""; Haptic.success(); dismiss() } else { Haptic.error() }
                                onSent(ok ? "Вопрос ушёл \(me.other.dative)" : "Нет связи. Вопрос не ушёл.", false)
                            }
                        } label: {
                            Image(systemName: "arrow.up").font(.body.weight(.heavy))
                                .foregroundStyle(Theme.bg)
                                .frame(width: 48, height: 48)
                                .background(Theme.ink, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                DisclosureGroup(isExpanded: $showHistory) {
                    FeedSection(me: me, showToast: { _ in }).padding(.top, 10)
                } label: {
                    Text("История").font(.headline).foregroundStyle(Theme.ink)
                }
                .tint(Theme.muted)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg.ignoresSafeArea())
        .sheet(item: $careKind) { kind in
            CareSheet(me: me, kind: kind) { sent in
                guard sent else { return }
                dismiss()
                onSent("Сигнал ушёл \(me.other.dative)", true)
            }
            .presentationDetents([.large])
            .presentationCornerRadius(28)
        }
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
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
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

extension View {
    func card() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.line))
    }
}
