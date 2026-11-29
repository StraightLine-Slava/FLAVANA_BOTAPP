import SwiftUI

@main
struct FlavanaApp: App {
    @StateObject private var store = SignalStore()
    @AppStorage("me") private var meRaw = ""
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let me = Person(rawValue: meRaw) {
                    HomeView(me: me)
                } else {
                    RoleView()
                }
            }
            .environmentObject(store)
            .tint(Theme.ink)
            .task { store.start() }
            .onChange(of: phase) { _, newPhase in
                if newPhase == .active { Task { await store.reload() } }
            }
        }
    }
}

struct Wordmark: View {
    var size: CGFloat = 64
    var body: some View {
        (Text("FLAV") + Text("A").foregroundColor(Theme.care) + Text("NA"))
            .font(Theme.display(size))
            .tracking(size * 0.14)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

struct RoleView: View {
    @AppStorage("me") private var meRaw = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                Wordmark(size: 70)
                Text("сигнал раньше обиды").font(Theme.italic(22)).foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: "Кто держит телефон?")
                Button("Я Аня") { meRaw = Person.anya.rawValue }
                    .buttonStyle(BigButtonStyle(fill: Theme.ink, fg: Theme.bg))
                Button("Я Слава") { meRaw = Person.slava.rawValue }
                    .buttonStyle(BigButtonStyle(fill: Theme.sunk, fg: Theme.ink))
                Text("Выбор запомнится на этом телефоне.").font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg.ignoresSafeArea())
    }
}
