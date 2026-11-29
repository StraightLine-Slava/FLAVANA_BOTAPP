import Foundation
import Supabase

enum Connection { case connecting, live, offline }

/// Общая лента. Три пути, чтобы ничего не терялось:
/// 1) realtime-подписка на изменения таблиц, 2) опрос каждые 20 с,
/// 3) перезагрузка при каждом открытии приложения.
/// Уведомления в фоне шлёт Telegram-бот из базы (см. supabase/schema.sql).
@MainActor
final class SignalStore: ObservableObject {
    @Published private(set) var signals: [Signal] = []
    @Published private(set) var connection: Connection = .connecting

    private let client = SupabaseClient(supabaseURL: Config.supabaseURL,
                                        supabaseKey: Config.supabaseAnonKey)
    private var listenTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    func start() {
        guard Config.isConfigured, listenTask == nil else { return }
        listenTask = Task { await listen() }
        pollTask = Task {
            while !Task.isCancelled {
                await reload()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    private func listen() async {
        let channel = client.channel("flavana")
        let signalChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "signals")
        let replyChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "replies")
        await channel.subscribe()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in signalChanges { await self.reload() } }
            group.addTask { for await _ in replyChanges { await self.reload() } }
        }
    }

    func reload() async {
        guard Config.isConfigured else { connection = .offline; return }
        do {
            let rows: [Signal] = try await client
                .from("signals")
                .select("*, replies(*)")
                .order("created_at", ascending: false)
                .limit(60)
                .execute()
                .value
            signals = rows
            connection = .live
        } catch {
            connection = .offline
        }
    }

    @discardableResult
    func send(_ signal: NewSignal) async -> Bool {
        do {
            try await client.from("signals").insert(signal).execute()
            await reload()
            return true
        } catch {
            connection = .offline
            return false
        }
    }

    @discardableResult
    func reply(to id: UUID, from me: Person, text: String) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        do {
            try await client.from("replies").insert(NewReply(signal_id: id, sender: me, body: body)).execute()
            await reload()
            return true
        } catch {
            connection = .offline
            return false
        }
    }

    /// Последний тревожный сигнал от второго человека, на который ты ещё не ответил (за сутки).
    func pendingCare(for me: Person) -> Signal? {
        guard let last = signals.first(where: { $0.sender == me.other }),
              last.tone == .care,
              Date().timeIntervalSince(last.createdAt) < 86_400,
              !(last.replies ?? []).contains(where: { $0.sender == me })
        else { return nil }
        return last
    }
}
