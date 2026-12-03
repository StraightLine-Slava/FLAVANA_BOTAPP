import SwiftUI

@main
struct FlavanaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = SignalStore()
    @StateObject private var push = PushCenter.shared
    @AppStorage("me") private var meRaw = ""
    @Environment(\.scenePhase) private var phase
    @State private var showIntro = true

    var body: some Scene {
        WindowGroup {
            Group {
                if let me = Person(rawValue: meRaw) {
                    HomeView(me: me)
                        .overlay {
                            if showIntro && !UIAccessibility.isReduceMotionEnabled {
                                HeartReveal { showIntro = false }
                            }
                        }
                } else {
                    RoleView()
                }
            }
            .environmentObject(store)
            .tint(Theme.ink)
            .task { store.start() }
            .onChange(of: phase) { _, newPhase in
                if newPhase == .active {
                    push.clearBadge()
                    Task { await store.reload() }
                }
            }
            .task(id: "\(meRaw)|\(push.token ?? "")") {
                guard let me = Person(rawValue: meRaw) else { return }
                if push.token == nil { await push.requestAuthorization() }
                if let token = push.token {
                    await store.saveDevice(token: token, role: me, environment: push.environment)
                }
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
