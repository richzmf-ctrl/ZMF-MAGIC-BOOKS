import SwiftUI
import UIKit
import MagicBooksCore

/// Luxury magical-library palette: midnight blue, burgundy, emerald and gold.
enum Theme {
    static let midnight = Color(red: 0.07, green: 0.09, blue: 0.24)
    static let midnightDeep = Color(red: 0.03, green: 0.04, blue: 0.12)
    static let burgundy = Color(red: 0.48, green: 0.12, blue: 0.17)
    static let emerald = Color(red: 0.12, green: 0.37, blue: 0.28)
    static let gold = Color(red: 0.84, green: 0.69, blue: 0.28)
    static let goldLight = Color(red: 0.98, green: 0.88, blue: 0.60)
    static let parchment = Color(red: 0.96, green: 0.91, blue: 0.80)
    static let ink = Color(red: 0.17, green: 0.12, blue: 0.09)

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static var background: some View {
        LinearGradient(colors: [midnight, midnightDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

extension PredictionLayer {
    var color: Color {
        switch self { case .evidenceForecast: return Theme.emerald; case .horoscope: return Theme.gold; case .unwritten: return Theme.burgundy }
    }
    var icon: String {
        switch self { case .evidenceForecast: return "checkmark.seal"; case .horoscope: return "moon.stars"; case .unwritten: return "sparkles" }
    }
}

struct GoldHeading: View {
    let text: String
    var size: CGFloat = 22
    var body: some View {
        Text(text)
            .font(Theme.serif(size, .semibold))
            .foregroundStyle(LinearGradient(colors: [Theme.goldLight, Theme.gold], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.5), radius: 1, x: 0, y: 1)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.gold.opacity(0.35), lineWidth: 0.8))
    }
}

/// Twinkling celestial backdrop (optional effect).
struct CelestialBackdrop: View {
    var enabled: Bool = true
    var body: some View {
        ZStack {
            Theme.background
            if enabled {
                TimelineView(.animation(minimumInterval: 1 / 15)) { tl in
                    Canvas { ctx, size in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        var rng = SystemRandomNumberGeneratorSeeded(seed: 42)
                        for i in 0..<90 {
                            let x = CGFloat(rng.next() % 10_000) / 10_000 * size.width
                            let y = CGFloat(rng.next() % 10_000) / 10_000 * size.height
                            let tw = 0.45 + 0.55 * abs(sin(t * 0.7 + Double(i)))
                            let r: CGFloat = i % 9 == 0 ? 1.8 : 1.0
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(Theme.goldLight.opacity(tw * 0.8)))
                        }
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}

struct SystemRandomNumberGeneratorSeeded: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 11
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    /// Maps free-text hair/eye colours to a swatch for procedural portraits.
    static func fromDescription(_ s: String, fallback: Color) -> Color {
        let t = s.lowercased()
        let table: [(String, Color)] = [
            ("black", Color(red: 0.08, green: 0.07, blue: 0.07)), ("blond", Color(red: 0.93, green: 0.80, blue: 0.48)),
            ("platinum", Color(red: 0.92, green: 0.90, blue: 0.84)), ("auburn", Color(red: 0.55, green: 0.21, blue: 0.12)),
            ("red", Color(red: 0.68, green: 0.24, blue: 0.12)), ("ginger", Color(red: 0.78, green: 0.38, blue: 0.16)),
            ("chestnut", Color(red: 0.45, green: 0.25, blue: 0.13)), ("brown", Color(red: 0.36, green: 0.22, blue: 0.13)),
            ("grey", Color(red: 0.62, green: 0.62, blue: 0.64)), ("gray", Color(red: 0.62, green: 0.62, blue: 0.64)),
            ("silver", Color(red: 0.75, green: 0.76, blue: 0.78)), ("white", Color(red: 0.93, green: 0.93, blue: 0.92)),
            ("blue", Color(red: 0.25, green: 0.45, blue: 0.75)), ("green", Color(red: 0.25, green: 0.55, blue: 0.35)),
            ("hazel", Color(red: 0.55, green: 0.45, blue: 0.22)), ("amber", Color(red: 0.80, green: 0.55, blue: 0.15)),
            ("pink", Color(red: 0.90, green: 0.55, blue: 0.70)), ("purple", Color(red: 0.50, green: 0.30, blue: 0.65)),
        ]
        return table.first { t.contains($0.0) }?.1 ?? fallback
    }
}

enum Haptics {
    static var enabled = true
    static func tap() { guard enabled else { return }; UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func page() { guard enabled else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6) }
    static func success() { guard enabled else { return }; UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
