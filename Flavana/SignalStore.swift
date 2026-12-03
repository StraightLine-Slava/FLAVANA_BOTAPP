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
    @Published private(set) var traits: [Trait] = []
    @Published private(set) var couple: Couple?
    @Published private(set) var messages: [Message] = []

    private let bucket = "flavana"

    var photoURL: URL? {
        guard let path = couple?.photo_path, !path.isEmpty else { return nil }
        return try? client.storage.from(bucket).getPublicURL(path: path)
    }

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
        let traitChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "traits")
        let coupleChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "couple")
        let messageChanges = channel.postgresChange(AnyAction.self, schema: "public", table: "messages")
        await channel.subscribe()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in signalChanges { await self.reload() } }
            group.addTask { for await _ in replyChanges { await self.reload() } }
            group.addTask { for await _ in traitChanges { await self.reloadProfiles() } }
            group.addTask { for await _ in coupleChanges { await self.reloadProfiles() } }
            group.addTask { for await _ in messageChanges { await self.reloadMessages() } }
        }
    }

    func reload() async {
        guard Config.isConfigured else { connection = .offline; return }
        do {
            let rows: [Signal] = try await client
                .from("signals")
                .select("*, replies(*)")
                .order("created_at", ascending: false)
                .limit(200)
                .execute()
                .value
            signals = rows
            connection = .live
        } catch {
            connection = .offline
        }
        await reloadProfiles()
        await reloadMessages()
    }

    // MARK: чат

    func reloadMessages() async {
        guard Config.isConfigured else { return }
        if let rows: [Message] = try? await client.from("messages").select()
            .order("created_at", ascending: false).limit(300).execute().value {
            let sorted = Array(rows.reversed())
            if sorted != messages { messages = sorted }
        }
    }

    @discardableResult
    func sendMessage(_ message: NewMessage) async -> Bool {
        do {
            try await client.from("messages").insert(message).execute()
            await reloadMessages()
            return true
        } catch { return false }
    }

    func unread(for me: Person) -> Int {
        messages.filter { $0.sender == me.other && $0.readAt == nil }.count
    }

    func markRead(for me: Person) async {
        guard unread(for: me) > 0 else { return }
        _ = try? await client.from("messages")
            .update(["read_at": ISO8601DateFormatter().string(from: Date())])
            .eq("sender", value: me.other.rawValue)
            .is("read_at", value: nil)
            .execute()
        await reloadMessages()
    }

    // MARK: уведомления

    func saveDevice(token: String, role: Person, environment: String) async {
        guard Config.isConfigured else { return }
        struct Device: Encodable { let token: String; let role: Person; let env: String }
        _ = try? await client.from("devices")
            .upsert(Device(token: token, role: role, env: environment), onConflict: "token")
            .execute()
    }

    /// Статусы и общее фото. Ошибки здесь не ломают ленту (например, если 002_profiles.sql ещё не запущен).
    func reloadProfiles() async {
        guard Config.isConfigured else { return }
        if let rows: [Trait] = try? await client.from("traits").select()
            .order("created_at", ascending: false).limit(100).execute().value {
            traits = rows
        }
        if let rows: [Couple] = try? await client.from("couple").select()
            .eq("id", value: 1).limit(1).execute().value, let first = rows.first, first != couple {
            couple = first
        }
    }

    @discardableResult
    func addTrait(_ trait: NewTrait) async -> Bool {
        guard !trait.text.isEmpty else { return false }
        do {
            try await client.from("traits").insert(trait).execute()
            await reloadProfiles()
            return true
        } catch { return false }
    }

    func deleteTrait(_ id: UUID) async {
        traits.removeAll { $0.id == id }
        _ = try? await client.from("traits").delete().eq("id", value: id.uuidString).execute()
        await reloadProfiles()
    }

    @discardableResult
    func uploadPhoto(_ raw: Data) async -> Bool {
        guard let data = ImageResize.jpeg(raw) else { return false }
        let path = "couple-\(Int(Date().timeIntervalSince1970)).jpg"
        do {
            _ = try await client.storage.from(bucket)
                .upload(path, data: data, options: FileOptions(contentType: "image/jpeg", upsert: false))
            try await client.from("couple")
                .upsert(CoupleRow(photo_path: path, slava_left: couple?.slava_left ?? true))
                .execute()
            await reloadProfiles()
            return true
        } catch { return false }
    }

    var sinceDate: Date? {
        guard let s = couple?.since else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        return f.date(from: String(s.prefix(10)))
    }

    func setSince(_ date: Date) async {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        let value = f.string(from: date)
        couple?.since = value
        _ = try? await client.from("couple").update(["since": value]).eq("id", value: 1).execute()
        await reloadProfiles()
    }

    func setSlavaLeft(_ value: Bool) async {
        couple = Couple(photo_path: couple?.photo_path, slava_left: value, since: couple?.since)
        _ = try? await client.from("couple")
            .upsert(CoupleRow(photo_path: couple?.photo_path, slava_left: value)).execute()
        await reloadProfiles()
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
