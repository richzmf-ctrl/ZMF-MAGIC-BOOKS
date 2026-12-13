import Foundation

/// Sky facts for one story date plus symbolic themes derived from them.
/// Astrology steers storytelling themes only — never factual forecast confidence.
public struct SkySnapshot: Codable, Hashable, Sendable {
    public var date: DayStamp
    public var positions: [BodyPosition]
    public var moonPhaseName: String
    public var illumination: Double
    public var retrogrades: [Body]
    public var ingresses: [String]
    public var eclipses: [Astronomy.EclipseCandidate]
    public var transitAspects: [Aspect]
    public var personalDay: Int?

    public var summaryLine: String {
        var s = "\(moonPhaseName) (\(Int(illumination * 100))% lit); Sun in \(positions.first { $0.body == .sun }!.sign.name), Moon in \(positions.first { $0.body == .moon }!.sign.name)"
        if !retrogrades.isEmpty { s += "; retrograde: \(retrogrades.map(\.rawValue).joined(separator: ", "))" }
        if !eclipses.isEmpty { s += "; " + eclipses.map { "\($0.kind.rawValue) season" }.joined(separator: ", ") }
        return s
    }
}

public enum HoroscopeScope: String, CaseIterable, Codable, Sendable { case daily = "Daily", weekly = "Weekly", monthly = "Monthly", annual = "Annual" }

public struct HoroscopeReading: Codable, Hashable, Sendable {
    public var scope: HoroscopeScope
    public var start: DayStamp
    public var headline: String
    public var themes: [String]
    public var details: [String]
    public var basis: [String]
    public static let disclaimer = "Horoscope interpretations are symbolic and creative. They are not scientifically validated predictions."
}

public enum HoroscopeEngine {
    public static func phaseName(_ elong: Double) -> String {
        switch elong {
        case ..<10, 350...: return "New Moon"
        case ..<80: return "Waxing Crescent"
        case ..<100: return "First Quarter"
        case ..<170: return "Waxing Gibbous"
        case ..<190: return "Full Moon"
        case ..<260: return "Waning Gibbous"
        case ..<280: return "Last Quarter"
        default: return "Waning Crescent"
        }
    }

    public static func snapshot(for day: DayStamp, natal: NatalChart?, birth: DayStamp?) -> SkySnapshot {
        let jd = Astronomy.julianDay(day.noonUTC)
        let pos = ChartCalculator.positions(at: jd)
        let yesterday = ChartCalculator.positions(at: jd - 1)
        var ingresses: [String] = []
        for (a, b) in zip(yesterday, pos) where a.sign != b.sign && a.body != .northNode {
            ingresses.append("\(b.body.rawValue) enters \(b.sign.name)")
        }
        let ecl = Astronomy.eclipses(from: jd - 3, to: jd + 3)
        let aspects = natal.map { Aspect.find(pos.filter { $0.body != .moon }, $0.positions, sameChart: false).prefix(6).map { $0 } } ?? []
        return SkySnapshot(date: day, positions: pos, moonPhaseName: phaseName(Astronomy.elongation(jd)), illumination: Astronomy.illumination(jd),
                           retrogrades: pos.filter(\.isRetrograde).map(\.body), ingresses: ingresses, eclipses: ecl,
                           transitAspects: aspects, personalDay: birth.map { Numerology.personalDay($0, on: day) })
    }

    static let planetThemes: [Body: String] = [
        .sun: "identity and visibility", .moon: "feelings and home", .mercury: "messages and conversations",
        .venus: "love, beauty and affection", .mars: "drive, courage and desire", .jupiter: "luck, growth and generosity",
        .saturn: "commitment and responsibility", .uranus: "surprises and sudden change", .neptune: "dreams and intuition",
        .pluto: "deep transformation", .northNode: "destiny threads",
    ]

    /// Three to five short creative themes for a chapter.
    public static func storyThemes(_ sky: SkySnapshot, natal: NatalChart?) -> [String] {
        var t: [String] = []
        let moon = sky.positions.first { $0.body == .moon }!
        t.append("\(sky.moonPhaseName) in \(moon.sign.name): \(moon.sign.keywords.joined(separator: ", "))")
        if let a = sky.transitAspects.first {
            t.append("Transiting \(a.a.rawValue) \(a.kind.rawValue.lowercased()) natal \(a.b.rawValue): \(a.kind.tone) around \(planetThemes[a.a] ?? "")")
        }
        if let venus = sky.positions.first(where: { $0.body == .venus }) {
            t.append("Venus in \(venus.sign.name)\(venus.isRetrograde ? " (retrograde: old flames, second looks)" : ""): \(venus.sign.keywords.first ?? "")")
        }
        if sky.retrogrades.contains(.mercury) { t.append("Mercury retrograde: crossed wires, reunions, re-reading old messages") }
        for e in sky.eclipses { t.append("\(e.kind.rawValue) season: endings that clear space for beginnings") }
        for i in sky.ingresses.prefix(1) { t.append("\(i): a change of atmosphere") }
        if let pd = sky.personalDay { t.append("Personal day \(pd): \(Numerology.meaning(pd))") }
        if let n = natal, sky.transitAspects.isEmpty { t.append("Sun sign \(n.sunSign.name): \(n.sunSign.keywords.joined(separator: ", "))") }
        return Array(t.prefix(5))
    }

    public static func reading(_ scope: HoroscopeScope, start: DayStamp, person: Person) -> HoroscopeReading {
        let natal = ChartCalculator.natal(for: person)
        let span: Int
        switch scope { case .daily: span = 1; case .weekly: span = 7; case .monthly: span = 30; case .annual: span = 365 }
        let samples = scope == .daily ? [0] : stride(from: 0, to: span, by: max(1, span / (scope == .annual ? 12 : 7))).map { $0 }
        var themes: [String: Int] = [:]
        var details: [String] = []
        var basis: [String] = []
        for off in samples {
            let d = start.adding(days: off)
            let sky = snapshot(for: d, natal: natal, birth: person.birthDate)
            for th in storyThemes(sky, natal: natal) { themes[th, default: 0] += 1 }
            if scope != .daily { details.append("\(d.longFormatted): \(sky.summaryLine)") }
            else { basis.append(sky.summaryLine); basis += sky.transitAspects.prefix(3).map { "Transit: \($0.description)" } }
        }
        let jd0 = Astronomy.julianDay(start.noonUTC)
        for e in Astronomy.eclipses(from: jd0, to: jd0 + Double(span)) {
            details.append("\(e.kind.rawValue) near \(DayStamp(date: e.date, timeZone: TimeZone(identifier: "UTC")!).longFormatted) (approximate)")
        }
        if scope == .annual {
            details.append("Personal year \(Numerology.personalYear(person.birthDate, in: start.year)): \(Numerology.meaning(Numerology.personalYear(person.birthDate, in: start.year)))")
        }
        let ranked = themes.sorted { $0.value > $1.value }.map(\.key)
        let sun = natal.sunSign
        let headline = "\(scope.rawValue) reading for \(sun.name) \(sun.glyph): \(ranked.first ?? sun.keywords.joined(separator: ", "))"
        basis.append(contentsOf: natal.availability.notes)
        return HoroscopeReading(scope: scope, start: start, headline: headline, themes: Array(ranked.prefix(5)), details: details, basis: basis)
    }

    /// Symbolic synastry. Purely creative — never a statement about real feelings.
    public struct Compatibility: Hashable, Sendable {
        public var harmonious: [Aspect]
        public var challenging: [Aspect]
        public var elementNote: String
        public var summary: String
        public static let disclaimer = "Symbolic compatibility is a storytelling device. It says nothing about how real people feel."
    }

    public static func compatibility(_ a: Person, _ b: Person) -> Compatibility {
        let ca = ChartCalculator.natal(for: a), cb = ChartCalculator.natal(for: b)
        let asp = Aspect.find(ca.positions, cb.positions, sameChart: false)
        let good = asp.filter { [.trine, .sextile, .conjunction].contains($0.kind) }
        let hard = asp.filter { [.square, .opposition].contains($0.kind) }
        let ea = ca.sunSign.element, eb = cb.sunSign.element
        let pairs: Set<String> = ["Fire-Air", "Air-Fire", "Earth-Water", "Water-Earth"]
        let note = ea == eb ? "Shared \(ea) suns: instant familiarity." : (pairs.contains("\(ea)-\(eb)") ? "\(ea) and \(eb) feed each other." : "\(ea) and \(eb) learn each other's language slowly.")
        return Compatibility(harmonious: Array(good.prefix(6)), challenging: Array(hard.prefix(6)), elementNote: note,
                             summary: "\(good.count) flowing and \(hard.count) tense contacts — rich material for \(good.count >= hard.count ? "warmth and banter" : "sparks and growth").")
    }
}
