import SwiftUI

struct Message: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let sender: Person
    let body: String
    let readAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, sender, body
        case createdAt = "created_at"
        case readAt = "read_at"
    }
}

struct NewMessage: Encodable, Sendable {
    let sender: Person
    let body: String
}

struct ChatView: View {
    let me: Person
    @EnvironmentObject private var store: SignalStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var draft = ""
    @State private var sending = false
    @State private var failed = false
    @FocusState private var focused: Bool

    private var lastMineRead: UUID? {
        store.messages.last(where: { $0.sender == me && $0.readAt != nil })?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.line)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if store.messages.isEmpty {
                            Text("Здесь только вы двое. Напиши \(me.other.dative) первой строчкой.")
                                .font(.subheadline).foregroundStyle(Theme.muted)
                                .multilineTextAlignment(.center)
                                .padding(.top, 60).padding(.horizontal, 30)
                        }
                        ForEach(Array(store.messages.enumerated()), id: \.element.id) { index, message in
                            if index == 0 || !Calendar.current.isDate(message.createdAt, inSameDayAs: store.messages[index - 1].createdAt) {
                                DayLabel(date: message.createdAt).padding(.vertical, 10)
                            }
                            Bubble(message: message,
                                   mine: message.sender == me,
                                   tail: index == store.messages.count - 1 || store.messages[index + 1].sender != message.sender,
                                   showRead: message.id == lastMineRead)
                                .id(message.id)
                        }
                        Color.clear.frame(height: 6).id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: store.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    Task { await store.markRead(for: me) }
                }
                .onChange(of: focused) { _, isOn in
                    if isOn {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                    }
                }
            }
            inputBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .task {
            PushCenter.shared.chatVisible = true
            await store.reloadMessages()
            await store.markRead(for: me)
        }
        .onDisappear { PushCenter.shared.chatVisible = false }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.body.weight(.bold))
                    .frame(width: 36, height: 36)
                    .background(Theme.sunk, in: Circle())
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                Text(me.other.name).font(Theme.display(24)).foregroundStyle(Theme.ink)
                Text(store.connection == .live ? "на связи" : "нет связи")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if Telegram.id(me.other) != nil {
                Button { Telegram.open(me.other, with: openURL) } label: {
                    Image(systemName: "phone.fill").font(.body.weight(.bold))
                        .foregroundStyle(Theme.bg)
                        .frame(width: 40, height: 40)
                        .background(Theme.warm, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Позвонить \(me.other.dative)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            if failed {
                Text("Не отправилось. Проверь связь и нажми ещё раз.")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.care)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Сообщение", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line))
                Button { Task { await send() } } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.heavy))
                        .foregroundStyle(Theme.bg)
                        .frame(width: 44, height: 44)
                        .background(canSend ? Theme.care : Theme.line, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.bg)
    }

    private var canSend: Bool { !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        failed = false
        draft = ""
        let ok = await store.sendMessage(NewMessage(sender: me, body: text))
        sending = false
        if !ok { draft = text; failed = true; Haptic.error() }
    }
}

private struct DayLabel: View {
    let date: Date
    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.sunk, in: Capsule())
    }
    private var label: String {
        if Calendar.current.isDateInToday(date) { return "Сегодня" }
        if Calendar.current.isDateInYesterday(date) { return "Вчера" }
        return date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU")))
    }
}

private struct Bubble: View {
    let message: Message
    let mine: Bool
    let tail: Bool
    let showRead: Bool

    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            HStack(alignment: .bottom, spacing: 6) {
                if mine { Spacer(minLength: 50) }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(message.body)
                        .font(.body)
                        .foregroundStyle(mine ? Theme.bg : Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(mine ? Theme.bg.opacity(0.65) : Theme.muted)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(mine ? Theme.ink : Theme.surface,
                            in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mine || !tail ? 20 : 6,
                                                       bottomTrailingRadius: mine && tail ? 6 : 20, topTrailingRadius: 20,
                                                       style: .continuous))
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mine || !tail ? 20 : 6,
                                           bottomTrailingRadius: mine && tail ? 6 : 20, topTrailingRadius: 20,
                                           style: .continuous)
                        .stroke(mine ? Color.clear : Theme.line)
                )
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)
                if !mine { Spacer(minLength: 50) }
            }
            if showRead {
                Text("Прочитано").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
                    .padding(.trailing, 6)
            }
        }
        .padding(.bottom, tail ? 6 : 0)
    }
}

/// Кнопка чата в углу главного экрана с числом непрочитанных.
struct ChatButton: View {
    let unread: Int
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                Text("Чат")
            }
            .font(.body.weight(.bold))
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(Theme.ink, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
            .overlay(alignment: .topTrailing) {
                if unread > 0 {
                    Text("\(min(unread, 99))")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
                        .background(Theme.care, in: Capsule())
                        .offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(unread > 0 ? "Чат, непрочитанных: \(unread)" : "Чат")
    }
}
