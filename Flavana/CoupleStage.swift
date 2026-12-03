import SwiftUI
import PhotosUI
import UIKit

// MARK: - Models

struct Trait: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let person: Person
    let author: Person
    let emoji: String
    let text: String

    enum CodingKeys: String, CodingKey {
        case id, person, author, emoji, text
        case createdAt = "created_at"
    }
}

struct NewTrait: Encodable, Sendable {
    let person: Person
    let author: Person
    let emoji: String
    let text: String
}

struct Couple: Codable, Sendable, Equatable {
    var photo_path: String?
    var slava_left: Bool
    var since: String?
}

struct CoupleRow: Encodable, Sendable {
    var id: Int = 1
    var photo_path: String?
    var slava_left: Bool
}

enum TraitPresets {
    static func list(for p: Person) -> [(String, String)] {
        [("😔", p.g("Расстроена из-за ", "Расстроен из-за ")),
         ("🍜", "Хочу кушать"),
         ("✈️", "Хочу поехать в "),
         ("🥱", p.g("Устала", "Устал")),
         ("🤗", "Хочу обнимашек"),
         ("🥰", "Скучаю"),
         ("🎬", "Хочу в кино"),
         ("🌙", "Нужно время для себя"),
         ("😊", p.g("Счастлива", "Счастлив")),
         ("💪", "Иду в зал")]
    }
    static let emojis = ["😔", "🍜", "✈️", "🥱", "🤗", "🥰", "😊", "😤", "🎬", "🌙", "💪", "☕️", "🛍️", "🎮", "📚", "🙏"]
}

// MARK: - Photo

/// Общее фото. focus: -1 — приблизить к левому человеку, 0 — целиком, 1 — к правому.
struct CouplePhoto: View {
    let url: URL?
    let focus: CGFloat
    /// Картинка из приложения, если своё фото ещё не загружено.
    var fallback: String? = nil

    var body: some View {
        GeometryReader { geo in
            let zoom: CGFloat = focus == 0 ? 1.0 : 1.32
            let anchor: UnitPoint = focus < 0 ? UnitPoint(x: 0.12, y: 0.3) : (focus > 0 ? UnitPoint(x: 0.88, y: 0.3) : .center)
            let align: Alignment = focus < 0 ? .leading : (focus > 0 ? .trailing : .center)
            ZStack {
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.4))) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            fallbackView
                        }
                    }
                } else {
                    fallbackView
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: align)
            .scaleEffect(zoom, anchor: anchor)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    @ViewBuilder
    private var fallbackView: some View {
        if let fallback, UIImage(named: fallback) != nil {
            Image(fallback).resizable().scaledToFill()
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            Color(hex: 0x1A0B10)
            RadialGradient(colors: [Color(hex: 0x4F2A3A), Color(hex: 0x1A0B10)],
                           center: .init(x: 0.5, y: 0.35), startRadius: 10, endRadius: 320)
        }
    }
}

// MARK: - Stage

struct CoupleStage: View {
    let me: Person
    let onSent: (Bool, Bool) -> Void

    @EnvironmentObject private var store: SignalStore
    @State private var page: Int? = 1
    @State private var showPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var uploading = false
    @State private var addingFor: Person?
    @State private var flipped = false
    @State private var settingSince = false

    private let height: CGFloat = 600

    private var left: Person { (store.couple?.slava_left ?? true) ? .slava : .anya }
    private var right: Person { left.other }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ProfilePage(person: left, side: -1, me: me) { addingFor = left }
                    .containerRelativeFrame(.horizontal)
                    .id(0)
                usPage
                    .containerRelativeFrame(.horizontal)
                    .id(1)
                ProfilePage(person: right, side: 1, me: me) { addingFor = right }
                    .containerRelativeFrame(.horizontal)
                    .id(2)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .frame(height: height)
        .background(Color(hex: 0x1A0B10))
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(alignment: .top) { tabs }
        .environment(\.colorScheme, .dark)
        .sheet(item: $addingFor) { person in
            AddTraitSheet(person: person, me: me)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(28)
        }
        .sheet(isPresented: $settingSince) {
            SinceSheet().presentationDetents([.large]).presentationCornerRadius(28)
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                uploading = true
                if let data = try? await item.loadTransferable(type: Data.self) {
                    _ = await store.uploadPhoto(data)
                }
                uploading = false
                pickerItem = nil
            }
        }
    }

    // GTA-подобная навигация сверху: Слава · Мы · Аня
    private var tabs: some View {
        HStack(spacing: 22) {
            tab(left.name, 0)
            tab("Мы", 1)
            tab(right.name, 2)
        }
        .padding(.top, 16)
    }

    private func tab(_ title: String, _ index: Int) -> some View {
        let on = (page ?? 1) == index
        return Button {
            withAnimation(.spring(duration: 0.55, bounce: 0.15)) { page = index }
        } label: {
            VStack(spacing: 5) {
                Text(title.uppercased())
                    .font(.caption.weight(.heavy))
                    .tracking(2)
                    .foregroundStyle(on ? Color.white : Color.white.opacity(0.5))
                Capsule()
                    .fill(on ? Color(hex: 0xFF7385) : .clear)
                    .frame(width: 18, height: 3)
            }
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.5), radius: 6)
    }

    private var usPage: some View {
        ZStack(alignment: .bottom) {
            CouplePhoto(url: store.photoURL, focus: 0, fallback: "default-us")
                .overlay(Color.black.opacity(flipped ? 0.45 : 0.15))
                .visualEffect { content, proxy in
                    content.offset(x: -proxy.frame(in: .scrollView).minX * 0.45)
                }
            LinearGradient(colors: [.clear, Color(hex: 0x1A0B10).opacity(0.7), Color(hex: 0x1A0B10)],
                           startPoint: .init(x: 0.5, y: 0.25), endPoint: .init(x: 0.5, y: 0.82))

            ZStack(alignment: .bottom) {
                HeartStage(me: me, backdrop: false, heartHeight: 280, onSent: onSent)
                    .opacity(flipped ? 0 : 1)
                    .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                    .allowsHitTesting(!flipped)
                RelationsBoard(stats: Stats.relation(signals: store.signals, messages: store.messages, since: store.sinceDate)) {
                    settingSince = true
                }
                .padding(14)
                .opacity(flipped ? 1 : 0)
                .rotation3DEffect(.degrees(flipped ? 0 : -180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .allowsHitTesting(flipped)
            }
            .visualEffect { content, proxy in
                let x = proxy.frame(in: .scrollView).minX
                return content
                    .scaleEffect(1 - min(abs(x) / 1600, 0.2))
                    .opacity(1 - min(abs(x) / 340, 1))
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                withAnimation(.spring(duration: 0.7, bounce: 0.2)) { flipped.toggle() }
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            } label: {
                Image(systemName: flipped ? "heart.fill" : "chart.bar.fill")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel(flipped ? "Показать сердце" : "Таблица отношений")
            .padding(14)
            .padding(.top, 40)
        }
        .overlay(alignment: .topTrailing) {
            Menu {
                Button { showPicker = true } label: { Label("Своё общее фото", systemImage: "photo") }
                Button {
                    Task { await store.setSlavaLeft(!(store.couple?.slava_left ?? true)) }
                } label: { Label("Поменять нас местами", systemImage: "arrow.left.arrow.right") }
                Button { settingSince = true } label: { Label("Дата, когда мы вместе", systemImage: "calendar") }
            } label: {
                Group {
                    if uploading { ProgressView().tint(.white) } else { Image(systemName: "camera.fill") }
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.black.opacity(0.35), in: Circle())
            }
            .padding(14)
            .padding(.top, 40)
        }
    }
}

// MARK: - Profile page

struct ProfilePage: View {
    let person: Person
    let side: CGFloat
    let me: Person
    let onAdd: () -> Void

    @EnvironmentObject private var store: SignalStore

    private var accent: Color { person == .anya ? Color(hex: 0xFF7385) : Color(hex: 0x8FA9DE) }
    private var traits: [Trait] { Array(store.traits.filter { $0.person == person }.prefix(6)) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CouplePhoto(url: nil, focus: 0, fallback: "default-\(person.rawValue)")
                .visualEffect { content, proxy in
                    content.offset(x: -proxy.frame(in: .scrollView).minX * 0.45)
                }
            LinearGradient(colors: [.clear, .clear, Color(hex: 0x1A0B10).opacity(0.85), Color(hex: 0x1A0B10)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [accent.opacity(0.28), .clear], startPoint: side < 0 ? .bottomLeading : .bottomTrailing, endPoint: .center)
                .blendMode(.plusLighter)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(person == me ? "ЭТО ТЫ" : (person == .anya ? "ОНА" : "ОН"))
                        .font(.caption2.weight(.heavy)).tracking(3)
                        .foregroundStyle(accent)
                    Text(person.name.uppercased())
                        .font(Theme.display(64))
                        .tracking(6)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black.opacity(0.4), radius: 12)
                }
                .visualEffect { content, proxy in
                    let x = proxy.frame(in: .scrollView).minX - 22
                    return content
                        .offset(x: x * 0.6)
                        .opacity(1 - min(abs(x) / 260, 1))
                }

                let st = Stats.person(person, signals: store.signals)
                VStack(spacing: 10) {
                    StatRow(label: "Нежность", value: st.tenderness, text: "\(st.tendernessCount) за неделю", color: accent)
                    StatRow(label: "Отзывчивость", value: st.responsiveness, text: "\(Int((st.responsiveness * 100).rounded()))%")
                    StatRow(label: "Скорость ответа", value: st.speed, text: st.speedText)
                }
                .padding(.bottom, 4)

                if traits.isEmpty {
                    Text(person == me ? "Расскажи, как ты сейчас." : "\(person.name) пока ничего не \(person.g("добавила", "добавил")).")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(traits) { trait in TraitChip(trait: trait, me: me) }
                    }
                }

                Button(action: onAdd) {
                    Label(person == me ? "Как ты сейчас?" : "Добавить на страницу \(person.genitive)", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .foregroundStyle(Color(hex: 0x1A0B10))
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(22)
            .padding(.bottom, 6)
        }
        .clipped()
    }
}

struct TraitChip: View {
    let trait: Trait
    let me: Person
    @EnvironmentObject private var store: SignalStore

    var body: some View {
        HStack(spacing: 7) {
            Text(trait.emoji)
            VStack(alignment: .leading, spacing: 1) {
                Text(trait.text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(trait.author == trait.person ? trait.createdAt.ago : "от \(trait.author.genitive) · \(trait.createdAt.ago)")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14)))
        .contextMenu {
            Button(role: .destructive) {
                Task { await store.deleteTrait(trait.id) }
            } label: { Label("Убрать", systemImage: "trash") }
        }
    }
}

// MARK: - Add sheet

extension Person: Identifiable { var id: String { rawValue } }

struct AddTraitSheet: View {
    let person: Person
    let me: Person
    @EnvironmentObject private var store: SignalStore
    @Environment(\.dismiss) private var dismiss
    @State private var emoji = "🥰"
    @State private var text = ""
    @State private var sending = false
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: person == me ? "Твоя страница" : "Страница \(person.genitive)")
                    Text(person == me ? "Как ты сейчас?" : "Что сейчас у \(person.genitive)?")
                        .font(Theme.display(30)).foregroundStyle(Theme.ink)
                }

                FlowLayout(spacing: 8) {
                    ForEach(Array(TraitPresets.list(for: person).enumerated()), id: \.offset) { _, preset in
                        Pill(text: "\(preset.0) \(preset.1.trimmingCharacters(in: .whitespaces))",
                             on: text == preset.1 && emoji == preset.0) {
                            emoji = preset.0
                            text = preset.1
                            if preset.1.hasSuffix(" ") { focused = true }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Эмодзи").font(.headline).foregroundStyle(Theme.ink)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                        ForEach(TraitPresets.emojis, id: \.self) { e in
                            Button { emoji = e } label: {
                                Text(e).font(.title3)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(emoji == e ? Theme.ink.opacity(0.12) : Theme.sunk,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Text(emoji).font(.title2)
                    TextField("Например: хочу поехать в Вик", text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focused)
                }
                .padding(14)
                .background(Theme.sunk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if failed {
                    Text("Не получилось сохранить. Проверь связь.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.care)
                }

                Button(sending ? "Сохраняем…" : "Добавить") {
                    Task {
                        sending = true
                        let ok = await store.addTrait(NewTrait(person: person, author: me, emoji: emoji,
                                                               text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
                        sending = false
                        if ok { Haptic.success(); dismiss() } else { Haptic.error(); failed = true }
                    }
                }
                .buttonStyle(BigButtonStyle(fill: Theme.ink, fg: Theme.bg))
                .disabled(sending || text.trimmingCharacters(in: .whitespaces).isEmpty)

                Text(person == me ? "\(me.other.name) сразу получит сообщение в Telegram." : "Долгое нажатие на статус, чтобы убрать его.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(22)
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

// MARK: - Image helper

enum ImageResize {
    static func jpeg(_ data: Data, maxSide: CGFloat = 1600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.82)
    }
}
