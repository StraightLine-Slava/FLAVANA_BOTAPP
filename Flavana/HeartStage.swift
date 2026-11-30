import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
}

/// Классическое сердце в единичных координатах рамки.
struct HeartShape: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        path.move(to: p(0.5, 0.92))
        path.addCurve(to: p(0.0, 0.32), control1: p(0.18, 0.72), control2: p(0.0, 0.52))
        path.addCurve(to: p(0.5, 0.18), control1: p(0.0, 0.06), control2: p(0.38, 0.0))
        path.addCurve(to: p(1.0, 0.32), control1: p(0.62, 0.0), control2: p(1.0, 0.06))
        path.addCurve(to: p(0.5, 0.92), control1: p(1.0, 0.52), control2: p(0.82, 0.72))
        path.closeSubpath()
        return path
    }
}

/// Трещины появляются по одной на каждый удар молотка.
struct CracksShape: Shape {
    var count: Int

    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static let lines: [[CGPoint]] = [
        [P(0.50, 0.19), P(0.46, 0.33), P(0.54, 0.42), P(0.47, 0.55), P(0.53, 0.66), P(0.50, 0.82)],
        [P(0.47, 0.55), P(0.36, 0.58), P(0.30, 0.49), P(0.17, 0.50)],
        [P(0.54, 0.42), P(0.66, 0.39), P(0.72, 0.29), P(0.84, 0.31)],
        [P(0.53, 0.66), P(0.63, 0.70), P(0.70, 0.60)],
        [P(0.46, 0.33), P(0.34, 0.30), P(0.25, 0.20)]
    ]

    func path(in r: CGRect) -> Path {
        var path = Path()
        for line in Self.lines.prefix(count) {
            for (i, pt) in line.enumerated() {
                let q = CGPoint(x: r.minX + pt.x * r.width, y: r.minY + pt.y * r.height)
                if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
        }
        return path
    }
}

struct Spark: Identifiable {
    let id = UUID()
    let point: CGPoint
    let born: Double
    let love: Bool
}

private func frac(_ x: Double) -> Double { x - floor(x) }

/// Языки пламени над сердцем. intensity 0…1 — сколько огня осталось.
struct FlameLayer: View {
    let t: Double
    let rect: CGRect
    let intensity: Double

    /// Верхний край сердца в единичных координатах.
    private func topEdge(_ u: Double) -> Double {
        let d = u < 0.5 ? u - 0.25 : u - 0.75
        let inner = u < 0.5 ? d > 0 : d < 0
        return 0.06 + (inner ? 0.13 : 0.27) * pow(abs(d) / 0.25, 2)
    }

    var body: some View {
        Canvas { gc, _ in
            guard intensity > 0.02 else { return }
            gc.addFilter(.blur(radius: 7))
            gc.blendMode = .plusLighter
            for i in 0..<54 {
                let seed = Double(i) * 12.9898
                let r1 = frac(sin(seed) * 43758.5453)
                let r2 = frac(sin(seed * 1.7) * 24634.6345)
                let r3 = frac(sin(seed * 2.3) * 12345.678)
                let life = 1.0 + r2 * 0.9
                let age = frac((t * (0.85 + r3 * 0.4) + r1 * life) / life)
                let u = 0.08 + r1 * 0.84
                let x0 = rect.minX + u * rect.width
                let y0 = rect.minY + topEdge(u) * rect.height + 14
                let rise = age * rect.height * (0.32 + 0.28 * r2) * (0.4 + 0.6 * intensity)
                let x = x0 + sin(t * 3 + seed) * 9 * age + (0.5 - u) * 26 * age
                let y = y0 - rise
                let s = (1 - age) * rect.width * 0.12 * (0.6 + 0.6 * r3) * (0.5 + 0.5 * intensity)
                let color: Color = age < 0.28 ? Color(hex: 0xFFE39A) : (age < 0.6 ? Color(hex: 0xFF8A3D) : Color(hex: 0xE8324F))
                gc.opacity = (1 - age) * 0.9 * intensity
                gc.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y - s * 0.75, width: s, height: s * 1.5)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Искры от удара и маленькие сердечки от нежных нажатий.
struct EffectsLayer: View {
    let t: Double
    let sparks: [Spark]

    var body: some View {
        Canvas { gc, _ in
            for s in sparks {
                let age = t - s.born
                if s.love {
                    guard age < 1.3 else { continue }
                    let k = age / 1.3
                    for j in 0..<3 {
                        let dx = (Double(j) - 1) * 26 * k + sin(age * 6 + Double(j)) * 6
                        let size = 18.0 * (1 - k * 0.4)
                        let rect = CGRect(x: s.point.x + dx - size / 2, y: s.point.y - 130 * k - Double(j) * 10 - size / 2, width: size, height: size)
                        gc.opacity = 1 - k
                        gc.fill(HeartShape().path(in: rect), with: .color(Color(hex: 0xFF7385)))
                    }
                } else {
                    guard age < 0.55 else { continue }
                    let k = age / 0.55
                    gc.opacity = 1 - k
                    for j in 0..<12 {
                        let a = Double(j) / 12 * 2 * .pi + 0.3
                        let r0 = 10 + 50 * k, r1 = r0 + 16 * (1 - k)
                        var line = Path()
                        line.move(to: CGPoint(x: s.point.x + cos(a) * r0, y: s.point.y + sin(a) * r0))
                        line.addLine(to: CGPoint(x: s.point.x + cos(a) * r1, y: s.point.y + sin(a) * r1))
                        gc.stroke(line, with: .color(Color(hex: j % 2 == 0 ? 0xFFE39A : 0xFF8A3D)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct HeartStage: View {
    let me: Person
    /// false — без собственного тёмного фона (сердце стоит на фото)
    var backdrop: Bool = true
    var heartHeight: CGFloat = 330
    /// (отправлено успешно, это был молоток)
    let onSent: (Bool, Bool) -> Void

    enum Mode { case love, hammer }

    @EnvironmentObject private var store: SignalStore
    @State private var mode: Mode = .love
    @State private var count = 0
    @State private var hammerAt: CGPoint?
    @State private var swing: Double = -55
    @State private var shake = 0
    @State private var bump = 0
    @State private var sparks: [Spark] = []
    @State private var sending = false

    private var fire: Double {
        mode == .hammer ? max(0.12, 1 - Double(count) / 5 * 0.88) : 1
    }

    private var label: String {
        switch mode {
        case .love: return "Сердце горит для тебя" + (count > 1 ? " ×\(count)" : "")
        case .hammer: return me.g("Ударила по сердцу", "Ударил по сердцу") + " ×\(count)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { geo in
                let side = min(geo.size.width * 0.66, geo.size.height * 0.7)
                let rect = CGRect(x: (geo.size.width - side) / 2, y: geo.size.height - side - 26, width: side, height: side)
                ZStack {
                    TimelineView(.animation) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        ZStack {
                            FlameLayer(t: t, rect: rect, intensity: fire)
                            heart(t: t, rect: rect)
                            EffectsLayer(t: t, sparks: sparks)
                        }
                    }
                    if mode == .hammer, let p = hammerAt {
                        Image(systemName: "hammer.fill")
                            .font(.system(size: 66, weight: .bold))
                            .foregroundStyle(Color(hex: 0xE9DCE0))
                            .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
                            .rotationEffect(.degrees(swing), anchor: .bottomTrailing)
                            .position(x: p.x + 30, y: p.y - 34)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in tap(at: v.location, heart: rect) })
            }
            .frame(height: heartHeight)

            HStack(spacing: 8) {
                modeButton("Сердце", icon: "heart.fill", value: .love)
                modeButton("Молоток", icon: "hammer.fill", value: .hammer)
            }

            Text(mode == .love
                 ? "Нажимай на сердце, чтобы отправить \(me.other.dative) тепло."
                 : "Обидно? Ударь молотком по сердцу. \(me.other.name) сразу получит сигнал, что тебе больно.")
                .font(.footnote)
                .foregroundStyle(Color(hex: 0xC9AEB6))

            if count > 0 {
                VStack(spacing: 8) {
                    Button(sending ? "Отправляем…" : "Отправить \(me.other.dative): \(label.lowercased())") {
                        Task { await send() }
                    }
                    .buttonStyle(BigButtonStyle(fill: mode == .hammer ? Color(hex: 0xFF5A6E) : Color(hex: 0xFF8A3D),
                                                fg: Color(hex: 0x1A0B10)))
                    .disabled(sending)
                    Button("Сбросить") { reset() }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: 0xC9AEB6))
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(18)
        .background(
            ZStack {
                if backdrop { Color(hex: 0x1A0B10) }
                RadialGradient(colors: [Color(hex: 0xFF5A3D).opacity(0.28 * fire), .clear],
                               center: .init(x: 0.5, y: 0.45), startRadius: 10, endRadius: 260)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
        .environment(\.colorScheme, .dark)
        .animation(.spring(duration: 0.35), value: count > 0)
        .animation(.easeOut(duration: 0.4), value: fire)
    }

    private func heart(t: Double, rect: CGRect) -> some View {
        let beat = 1 + 0.04 * pow(max(0, sin(t * 2 * .pi * 1.15)), 6) * (0.4 + 0.6 * fire)
        return HeartShape()
            .fill(RadialGradient(colors: [Color(hex: 0xFFD27A), Color(hex: 0xFF7A59), Color(hex: 0xD9304A), Color(hex: 0x6E1029)],
                                 center: UnitPoint(x: 0.4, y: 0.36), startRadius: 4, endRadius: rect.width * 0.72))
            .overlay(HeartShape().fill(Color.black.opacity(mode == .hammer ? Double(count) * 0.08 : 0)))
            .overlay(
                CracksShape(count: mode == .hammer ? count : 0)
                    .stroke(Color(hex: 0x2A0710), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            )
            .clipShape(HeartShape())
            .frame(width: rect.width, height: rect.height)
            .shadow(color: Color(hex: 0xFF4D4D).opacity(0.75 * fire), radius: 34)
            .scaleEffect(beat)
            .keyframeAnimator(initialValue: 1.0, trigger: bump) { content, s in
                content.scaleEffect(s)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(1.12, duration: 0.12)
                    SpringKeyframe(1.0, duration: 0.3)
                }
            }
            .keyframeAnimator(initialValue: 0.0, trigger: shake) { content, x in
                content.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-16, duration: 0.04)
                    LinearKeyframe(13, duration: 0.05)
                    LinearKeyframe(-9, duration: 0.05)
                    LinearKeyframe(5, duration: 0.05)
                    LinearKeyframe(0, duration: 0.06)
                }
            }
            .position(x: rect.midX, y: rect.midY)
    }

    private func modeButton(_ title: String, icon: String, value: Mode) -> some View {
        let on = mode == value
        return Button {
            guard mode != value else { return }
            mode = value
            count = 0
            hammerAt = nil
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(on ? Color(hex: 0x1A0B10) : Color(hex: 0xF3E7EB))
                .background(on ? Color(hex: 0xF3E7EB) : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func tap(at loc: CGPoint, heart rect: CGRect) {
        let now = Date().timeIntervalSinceReferenceDate
        sparks.removeAll { now - $0.born > 1.5 }
        let onHeart = HeartShape().path(in: rect).contains(loc)

        switch mode {
        case .love:
            guard onHeart else { return }
            count = min(count + 1, 99)
            bump += 1
            sparks.append(Spark(point: loc, born: now, love: true))
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()

        case .hammer:
            hammerAt = loc
            swing = -55
            withAnimation(.easeIn(duration: 0.11)) { swing = 20 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
                if onHeart {
                    count = min(count + 1, 5)
                    shake += 1
                    sparks.append(Spark(point: loc, born: Date().timeIntervalSinceReferenceDate, love: false))
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
                } else {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                withAnimation(.spring(duration: 0.4)) { swing = -55 }
            }
        }
    }

    private func reset() {
        withAnimation(.spring(duration: 0.5)) {
            count = 0
            hammerAt = nil
        }
    }

    private func send() async {
        sending = true
        let isHammer = mode == .hammer
        let ok = await store.send(NewSignal(sender: me,
                                            kind: isHammer ? "hammer" : "heart",
                                            tone: isHammer ? .care : .warm,
                                            label: label,
                                            said_before: nil, needs: [], body: nil))
        sending = false
        ok ? Haptic.success() : Haptic.error()
        if ok { reset() }
        onSent(ok, isHammer)
    }
}
