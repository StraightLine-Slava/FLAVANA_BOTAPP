import SwiftUI
import UIKit
import Vision
import CoreImage
import CoreMotion

// Кинематографичный язык сцены по мотивам сайта и меню Grand Theft Auto VI:
// · вход через маску-окно, которая разрастается на весь экран (у них «VI», у нас сердце);
// · закатный градиент в заголовках (розовый → персик → жёлтый);
// · слои глубины: персонаж отдельно от фона и двигается с другой скоростью
//   при свайпе и при наклоне телефона (на сайте — от движения мыши);
// · персонаж «въезжает» в кадр снизу-справа с лёгким масштабом.
// Графику и шрифты Rockstar не используем — только движение и приёмы, на ваших артах.

enum Sunset {
    static let pink = Color(hex: 0xFF5E9C)
    static let peach = Color(hex: 0xFF9A6B)
    static let gold = Color(hex: 0xFFD27A)
    static let night = Color(hex: 0x120914)

    static var gradient: LinearGradient {
        LinearGradient(colors: [pink, peach, gold], startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

/// Крупный сжатый заголовок с закатным градиентом.
struct GradientTitle: View {
    let text: String
    var size: CGFloat = 76

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .black).width(.compressed))
            .tracking(1)
            .foregroundStyle(Sunset.gradient)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .shadow(color: Sunset.pink.opacity(0.35), radius: 18)
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }
}

// MARK: - Наклон телефона

@MainActor
final class Tilt: ObservableObject {
    static let shared = Tilt()
    @Published private(set) var x: CGFloat = 0   // −1…1, влево/вправо
    @Published private(set) var y: CGFloat = 0   // −1…1, к себе/от себя

    private let manager = CMMotionManager()
    private var users = 0

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable, !UIAccessibility.isReduceMotionEnabled else { return }
        manager.deviceMotionUpdateInterval = 1 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            // сглаживание, чтобы картинка «плыла», а не дрожала
            let tx = CGFloat(max(-1, min(1, g.x * 2.2)))
            let ty = CGFloat(max(-1, min(1, (g.y + 0.6) * 2.2)))
            self.x += (tx - self.x) * 0.12
            self.y += (ty - self.y) * 0.12
        }
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates(); x = 0; y = 0 }
    }
}

// MARK: - Вырезание персонажа из фона (Vision, на устройстве)

actor Cutouts {
    static let shared = Cutouts()
    private var cache: [String: UIImage] = [:]
    private var failed: Set<String> = []

    func cutout(named name: String) async -> UIImage? {
        if let hit = cache[name] { return hit }
        if failed.contains(name) { return nil }
        guard let image = UIImage(named: name), let cg = image.cgImage else { failed.insert(name); return nil }
        let result = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
            do {
                try handler.perform([request])
                guard let observation = request.results?.first else { return nil }
                let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances,
                                                                 from: handler, croppedToInstancesExtent: false)
                let ci = CIImage(cvPixelBuffer: buffer)
                guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
                return UIImage(cgImage: out, scale: image.scale, orientation: .up)
            } catch {
                return nil
            }
        }.value
        if let result { cache[name] = result } else { failed.insert(name) }
        return result
    }
}

/// Портрет в два слоя: фон и персонаж. Слои по-разному реагируют на свайп и наклон.
struct DepthPortrait: View {
    let name: String
    var dim: Double = 0

    @ObservedObject private var tilt = Tilt.shared
    @State private var cutout: UIImage?
    @State private var entered = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                layer(Image(name))
                    .blur(radius: cutout == nil ? 0 : 1.5)
                    .overlay(Color.black.opacity(dim + (cutout == nil ? 0 : 0.12)))
                    .scaleEffect(1.06)
                    .offset(x: tilt.x * 14, y: tilt.y * 8)
                    .visualEffect { content, proxy in
                        content.offset(x: -proxy.frame(in: .scrollView).minX * 0.45)
                    }

                if let cutout {
                    layer(Image(uiImage: cutout))
                        .scaleEffect(1.06)
                        .shadow(color: .black.opacity(0.55), radius: 22, x: 0, y: 10)
                        .offset(x: -tilt.x * 5, y: -tilt.y * 3)
                        .offset(x: entered ? 0 : size.width * 0.18, y: entered ? 0 : size.height * 0.08)
                        .scaleEffect(entered ? 1 : 1.08, anchor: .bottomTrailing)
                        .opacity(entered ? 1 : 0)
                        .visualEffect { content, proxy in
                            content.offset(x: -proxy.frame(in: .scrollView).minX * 0.36)
                        }
                        .overlay(Color.black.opacity(dim * 0.6))
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .task(id: name) {
            entered = false
            if let image = await Cutouts.shared.cutout(named: name) {
                cutout = image
                withAnimation(.spring(duration: 0.9, bounce: 0.18)) { entered = true }
            }
        }
        .onAppear { Tilt.shared.start() }
        .onDisappear { Tilt.shared.stop() }
    }

    private func layer(_ image: Image) -> some View {
        image.resizable().scaledToFill()
    }
}

// MARK: - Вход: окно-сердце разрастается на весь экран

struct HeartReveal: View {
    let onDone: () -> Void
    @State private var scale: CGFloat = 1
    @State private var rotation: Double = -10
    @State private var beat = false
    @State private var fade = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * 0.36
            ZStack {
                // Тёмная заставка с вырезом-сердцем: сквозь вырез видно приложение.
                Sunset.night
                    .overlay(Sunset.gradient.opacity(0.18))
                    .mask {
                        Rectangle()
                            .overlay {
                                HeartShape()
                                    .frame(width: side, height: side)
                                    .scaleEffect(scale * (beat ? 1.06 : 1))
                                    .rotationEffect(.degrees(rotation))
                                    .offset(y: -geo.size.height * 0.04)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    }
                HeartShape()
                    .stroke(Sunset.gradient, lineWidth: 3)
                    .frame(width: side, height: side)
                    .scaleEffect(scale * (beat ? 1.06 : 1))
                    .rotationEffect(.degrees(rotation))
                    .offset(y: -geo.size.height * 0.04)
                    .opacity(scale > 2 ? 0 : 1)
                GradientTitle(text: "FLAVANA", size: 44)
                    .offset(y: side * 0.62)
                    .opacity(scale > 1.4 ? 0 : 1)
            }
            .ignoresSafeArea()
        }
        .opacity(fade ? 0 : 1)
        .allowsHitTesting(!fade)
        .task {
            withAnimation(.easeInOut(duration: 0.35).repeatCount(2, autoreverses: true)) { beat = true }
            try? await Task.sleep(nanoseconds: 800_000_000)
            beat = false
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.timingCurve(0.7, 0, 0.2, 1, duration: 1.2)) {
                scale = 16
                rotation = 0
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            withAnimation(.easeOut(duration: 0.3)) { fade = true }
            try? await Task.sleep(nanoseconds: 300_000_000)
            onDone()
        }
    }
}
