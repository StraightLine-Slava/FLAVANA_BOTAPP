import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

enum Theme {
    static let bg       = Color(light: 0xF5EFF1, dark: 0x170E12)
    static let surface  = Color(light: 0xFFFAFB, dark: 0x22161B)
    static let sunk     = Color(light: 0xECE3E6, dark: 0x1B1115)
    static let ink      = Color(light: 0x2B1720, dark: 0xF3E7EB)
    static let muted    = Color(light: 0x7A6169, dark: 0xB29AA2)
    static let line     = Color(light: 0xE2D4D9, dark: 0x3A2830)
    static let warm     = Color(light: 0x4F6FA8, dark: 0x8FA9DE)
    static let warmSoft = Color(light: 0xE3E9F5, dark: 0x25304A)
    static let care     = Color(light: 0xD9475B, dark: 0xFF7385)
    static let careSoft = Color(light: 0xFBE3E6, dark: 0x4A1F27)

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func italic(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif).italic() }

    static func color(_ tone: Tone) -> Color { tone == .care ? care : warm }
    static func soft(_ tone: Tone) -> Color { tone == .care ? careSoft : warmSoft }
}

/// Перенос «таблеток» на новую строку, как слова в тексте.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct Pill: View {
    let text: String
    var on: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .foregroundStyle(on ? Theme.bg : Theme.ink)
                .background(on ? Theme.ink : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(on ? Theme.ink : Theme.line, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(1.6)
            .foregroundStyle(Theme.muted)
    }
}

struct BigButtonStyle: ButtonStyle {
    var fill: Color
    var fg: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(fg)
            .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

enum Haptic {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

enum Telegram {
    static func username(_ p: Person) -> String? {
        let raw = (Config.telegram[p] ?? "")
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "@", with: "")
        return raw.isEmpty || raw.hasPrefix("your_") ? nil : raw
    }

    @MainActor
    static func open(_ p: Person, with openURL: OpenURLAction) {
        guard let u = username(p) else { return }
        if let app = URL(string: "tg://resolve?domain=\(u)"), UIApplication.shared.canOpenURL(app) {
            openURL(app)
        } else if let web = URL(string: "https://t.me/\(u)") {
            openURL(web)
        }
    }
}

extension Date {
    var ago: String {
        let s = max(0, Date().timeIntervalSince(self))
        if s < 60 { return "только что" }
        let m = Int(s / 60)
        if m < 60 { return "\(m) мин назад" }
        let h = m / 60
        if h < 24 { return "\(h) ч назад" }
        return formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
    }
}
