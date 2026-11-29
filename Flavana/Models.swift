import Foundation

enum Person: String, Codable, CaseIterable, Hashable, Sendable {
    case slava, anya

    var name: String { self == .slava ? "Слава" : "Аня" }
    /// кому: Славе / Ане
    var dative: String { self == .slava ? "Славе" : "Ане" }
    /// от кого: Славы / Ани
    var genitive: String { self == .slava ? "Славы" : "Ани" }
    var other: Person { self == .slava ? .anya : .slava }
    var isFemale: Bool { self == .anya }

    /// Женская или мужская форма слова в зависимости от того, кто держит телефон.
    func g(_ female: String, _ male: String) -> String { isFemale ? female : male }
}

enum Tone: String, Codable, Sendable { case warm, care }

struct Reply: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let signalId: UUID
    let sender: Person
    let body: String

    enum CodingKeys: String, CodingKey {
        case id, sender, body
        case createdAt = "created_at"
        case signalId = "signal_id"
    }
}

struct Signal: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let sender: Person
    let kind: String
    let tone: Tone
    let label: String
    let saidBefore: Bool?
    let needs: [String]?
    let body: String?
    let replies: [Reply]?

    enum CodingKeys: String, CodingKey {
        case id, sender, kind, tone, label, needs, body, replies
        case createdAt = "created_at"
        case saidBefore = "said_before"
    }

    var sortedReplies: [Reply] { (replies ?? []).sorted { $0.createdAt < $1.createdAt } }
    var isQuestion: Bool { kind == "question" }
}

struct NewSignal: Encodable, Sendable {
    let sender: Person
    let kind: String
    let tone: Tone
    let label: String
    let said_before: Bool?
    let needs: [String]
    let body: String?
}

struct NewReply: Encodable, Sendable {
    let signal_id: UUID
    let sender: Person
    let body: String
}

struct SignalKind: Identifiable, Hashable {
    let id: String
    let tone: Tone
    let icon: String
    let female: String
    let male: String
    let subFemale: String
    let subMale: String

    func label(for p: Person) -> String { p.g(female, male) }
    func sub(for p: Person) -> String { p.g(subFemale, subMale) }

    static let all: [SignalKind] = [
        .init(id: "miss", tone: .warm, icon: "heart.fill",
              female: "Я соскучилась", male: "Я соскучился",
              subFemale: "просто хочу, чтобы ты знал", subMale: "просто хочу, чтобы ты знала"),
        .init(id: "hug", tone: .warm, icon: "figure.2.arms.open",
              female: "Хочу обнять", male: "Хочу обнять",
              subFemale: "скорее бы увидеться", subMale: "скорее бы увидеться"),
        .init(id: "dislike", tone: .care, icon: "exclamationmark.bubble.fill",
              female: "Мне что-то не нравится", male: "Мне что-то не нравится",
              subFemale: "говорю, пока не обиделась", subMale: "говорю, пока не обиделся"),
        .init(id: "wait", tone: .care, icon: "clock.fill",
              female: "Мне тяжело ждать", male: "Мне тяжело ждать",
              subFemale: "скажи, сколько ещё", subMale: "скажи, сколько ещё"),
        .init(id: "talk", tone: .care, icon: "bubble.left.and.bubble.right.fill",
              female: "Нужно поговорить", male: "Нужно поговорить",
              subFemale: "спокойно, без ссоры", subMale: "спокойно, без ссоры"),
        .init(id: "ok", tone: .warm, icon: "sun.max.fill",
              female: "Всё хорошо, люблю", male: "Всё хорошо, люблю",
              subFemale: "просто так", subMale: "просто так")
    ]

    static func needs(for p: Person) -> [String] {
        p == .anya
            ? ["Чтобы он позвонил", "Чтобы приехал быстрее", "Честно сказал, когда освободится", "Просто внимание", "Немного побыть одной"]
            : ["Чтобы она позвонила", "Чтобы сказала, что не так", "Немного терпения", "Просто внимание", "Немного побыть одному"]
    }

    static let quickReplies = ["Вижу, звоню", "Уже еду", "Буду через 20 минут", "Прости, давай поговорим", "Люблю тебя"]
    static let questionReplies = ["Да", "Нет", "Позвоню и расскажу"]
}
