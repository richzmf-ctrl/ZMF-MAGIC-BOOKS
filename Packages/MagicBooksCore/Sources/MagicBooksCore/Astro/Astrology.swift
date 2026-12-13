import Foundation

public enum ZodiacSign: Int, Codable, CaseIterable, Sendable {
    case aries, taurus, gemini, cancer, leo, virgo, libra, scorpio, sagittarius, capricorn, aquarius, pisces

    public init(longitude: Double) { self = ZodiacSign(rawValue: Int(Astronomy.norm360(longitude) / 30) % 12)! }

    public var name: String { ["Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius", "Capricorn", "Aquarius", "Pisces"][rawValue] }
    public var glyph: String { ["♈︎", "♉︎", "♊︎", "♋︎", "♌︎", "♍︎", "♎︎", "♏︎", "♐︎", "♑︎", "♒︎", "♓︎"][rawValue] }
    public var element: String { ["Fire", "Earth", "Air", "Water"][rawValue % 4] }
    public var modality: String { ["Cardinal", "Fixed", "Mutable"][rawValue % 3] }

    /// Symbolic keywords (traditional interpretation, not prediction).
    public var keywords: [String] {
        [["courage", "first steps", "impulse"], ["comfort", "patience", "sensual pleasures"], ["conversation", "curiosity", "quick connections"],
         ["home", "family", "tender loyalty"], ["romance", "self-expression", "celebration"], ["craft", "care", "useful routines"],
         ["partnership", "charm", "balance"], ["intensity", "secrets", "transformation"], ["adventure", "travel", "big ideas"],
         ["ambition", "structure", "long-term goals"], ["friendship", "community", "unconventional ideas"], ["dreams", "empathy", "imagination"]][rawValue]
    }
}

public struct BodyPosition: Codable, Hashable, Sendable {
    public var body: Body
    public var longitude: Double
    public var isRetrograde: Bool
    public var house: Int?
    public var sign: ZodiacSign { ZodiacSign(longitude: longitude) }
    public var degreeInSign: Double { longitude.truncatingRemainder(dividingBy: 30) }
    public var formatted: String {
        let d = Int(degreeInSign), m = Int((degreeInSign - Double(d)) * 60)
        return "\(body.glyph) \(body.rawValue) \(d)°\(String(format: "%02d", m))′ \(sign.name)\(isRetrograde ? " ℞" : "")"
    }
}

public enum AspectKind: String, Codable, CaseIterable, Sendable {
    case conjunction = "Conjunction", sextile = "Sextile", square = "Square", trine = "Trine", opposition = "Opposition"
    public var angle: Double { [0, 60, 90, 120, 180][AspectKind.allCases.firstIndex(of: self)!] }
    public var orb: Double { [8, 4, 6, 6, 8][AspectKind.allCases.firstIndex(of: self)!] }
    public var tone: String {
        switch self {
        case .conjunction: return "fusion and emphasis"
        case .sextile: return "gentle opportunity"
        case .square: return "productive friction"
        case .trine: return "easy flow"
        case .opposition: return "mirror and negotiation"
        }
    }
}

public struct Aspect: Codable, Hashable, Sendable {
    public var a: Body
    public var b: Body
    public var kind: AspectKind
    public var orb: Double
    public var description: String { "\(a.rawValue) \(kind.rawValue.lowercased()) \(b.rawValue) (orb \(String(format: "%.1f", orb))°)" }

    public static func find(_ p: [BodyPosition], _ q: [BodyPosition], sameChart: Bool) -> [Aspect] {
        var out: [Aspect] = []
        for (i, x) in p.enumerated() {
            for (j, y) in q.enumerated() {
                if sameChart && j <= i { continue }
                if x.body == .northNode || y.body == .northNode { continue }
                var sep = abs(x.longitude - y.longitude); if sep > 180 { sep = 360 - sep }
                for k in AspectKind.allCases where abs(sep - k.angle) <= k.orb {
                    out.append(Aspect(a: x.body, b: y.body, kind: k, orb: abs(sep - k.angle)))
                }
            }
        }
        return out.sorted { $0.orb < $1.orb }
    }
}

public enum HouseSystem: String, Codable, CaseIterable, Sendable { case wholeSign = "Whole Sign", equal = "Equal" }

/// What could and could not be calculated — never fabricated.
public struct ChartAvailability: Codable, Hashable, Sendable {
    public var moonSignCertain: Bool
    public var moonSignAlternatives: [ZodiacSign]
    public var risingAvailable: Bool
    public var housesAvailable: Bool
    public var notes: [String]
}

public struct NatalChart: Codable, Hashable, Sendable {
    public var positions: [BodyPosition]
    public var ascendant: Double?
    public var midheaven: Double?
    public var houseCusps: [Double]?
    public var houseSystem: HouseSystem
    public var aspects: [Aspect]
    public var availability: ChartAvailability
    public var julianDay: Double

    public var sunSign: ZodiacSign { positions.first { $0.body == .sun }!.sign }
    public var moonSign: ZodiacSign? { availability.moonSignCertain ? positions.first { $0.body == .moon }?.sign : nil }
    public var risingSign: ZodiacSign? { ascendant.map { ZodiacSign(longitude: $0) } }
    public func position(_ b: Body) -> BodyPosition? { positions.first { $0.body == b } }

    public var elementBalance: [String: Int] {
        positions.filter { $0.body != .northNode }.reduce(into: [:]) { $0[$1.sign.element, default: 0] += 1 }
    }
}

public enum ChartCalculator {
    public static func positions(at jd: Double) -> [BodyPosition] {
        Body.chartBodies.map { BodyPosition(body: $0, longitude: Astronomy.longitude($0, jd), isRetrograde: Astronomy.isRetrograde($0, jd), house: nil) }
    }

    /// Builds a natal chart using only the data supplied.
    public static func natal(for person: Person, houseSystem: HouseSystem = .wholeSign) -> NatalChart {
        var notes: [String] = []
        let jd: Double
        var precise = false
        if let bt = person.birthTime, let tzID = person.birthTimeZoneID, let tz = TimeZone(identifier: tzID) {
            let cal = DayStamp.calendar(tz)
            let d = cal.date(from: DateComponents(year: person.birthDate.year, month: person.birthDate.month, day: person.birthDate.day,
                                                  hour: bt.hour, minute: bt.minute))!
            jd = Astronomy.julianDay(d)
            precise = true
        } else {
            jd = Astronomy.julianDay(person.birthDate.noonUTC)
            notes.append(person.birthTime == nil ? "Birth time unknown: positions use noon UTC; fast-moving points may be imprecise."
                                                 : "Birth time zone unknown: positions use noon UTC.")
        }
        var pos = positions(at: jd)

        // Moon moves ~13°/day: check whether the sign is certain across the whole birth day.
        var moonCertain = true
        var alternatives: [ZodiacSign] = []
        if !precise {
            let early = ZodiacSign(longitude: Astronomy.moon(jd - 0.5 - 14.0 / 24).longitude) // covers UTC+14
            let late = ZodiacSign(longitude: Astronomy.moon(jd + 0.5 + 12.0 / 24).longitude)  // covers UTC−12
            if early != late {
                moonCertain = false
                alternatives = Array(Set([early, late, ZodiacSign(longitude: Astronomy.moon(jd).longitude)])).sorted { $0.rawValue < $1.rawValue }
                notes.append("Moon sign uncertain without birth time: \(alternatives.map(\.name).joined(separator: " or ")).")
            }
        }

        var asc: Double?, mc: Double?, cusps: [Double]?
        if precise, let loc = person.birthLocation {
            asc = Astronomy.ascendant(jd: jd, location: loc)
            mc = Astronomy.midheaven(jd: jd, location: loc)
            switch houseSystem {
            case .wholeSign:
                let start = Double(Int(asc! / 30) * 30)
                cusps = (0..<12).map { Astronomy.norm360(start + Double($0) * 30) }
            case .equal:
                cusps = (0..<12).map { Astronomy.norm360(asc! + Double($0) * 30) }
            }
            for i in pos.indices { pos[i].house = house(of: pos[i].longitude, cusps: cusps!) }
        } else {
            if !precise { notes.append("Rising sign and houses unavailable: birth time and time zone are required.") }
            else { notes.append("Rising sign and houses unavailable: birth coordinates are required.") }
        }

        let avail = ChartAvailability(moonSignCertain: moonCertain, moonSignAlternatives: alternatives,
                                      risingAvailable: asc != nil, housesAvailable: cusps != nil, notes: notes)
        return NatalChart(positions: pos, ascendant: asc, midheaven: mc, houseCusps: cusps, houseSystem: houseSystem,
                          aspects: Aspect.find(pos, pos, sameChart: true), availability: avail, julianDay: jd)
    }

    static func house(of lon: Double, cusps: [Double]) -> Int {
        for i in 0..<12 {
            let a = cusps[i], b = cusps[(i + 1) % 12]
            let span = Astronomy.norm360(b - a), off = Astronomy.norm360(lon - a)
            if off < span { return i + 1 }
        }
        return 1
    }
}

// MARK: Chinese zodiac & numerology

public enum ChineseZodiac {
    public static let animals = ["Rat", "Ox", "Tiger", "Rabbit", "Dragon", "Snake", "Horse", "Goat", "Monkey", "Rooster", "Dog", "Pig"]
    public static let elements = ["Wood", "Fire", "Earth", "Metal", "Water"]

    /// Lunar New Year ≈ the second new moon after the December solstice (China Standard Time, UTC+8).
    public static func lunarNewYear(_ gregorianYear: Int) -> DayStamp {
        let prevDec = DayStamp(year: gregorianYear - 1, month: 12, day: 1).noonUTC
        let solstice = Astronomy.solarLongitudeCrossing(270, after: Astronomy.julianDay(prevDec))
        let nm1 = Astronomy.nextPhase(after: solstice, target: 0)
        let nm2 = Astronomy.nextPhase(after: nm1 + 1, target: 0)
        return DayStamp(date: Astronomy.date(fromJulianDay: nm2), timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
    }

    public struct Sign: Hashable, Sendable { public var animal: String; public var element: String; public var cycleYear: Int
        public var description: String { "\(element) \(animal)" } }

    public static func sign(for birth: DayStamp) -> Sign {
        var y = birth.year
        if birth < lunarNewYear(birth.year) { y -= 1 }
        let animal = animals[((y - 4) % 12 + 12) % 12]
        let element = elements[(((y - 4) % 10 + 10) % 10) / 2]
        return Sign(animal: animal, element: element, cycleYear: y)
    }
}

public enum Numerology {
    static func reduce(_ n: Int, keepMasters: Bool = true) -> Int {
        var v = n
        while v > 9 && !(keepMasters && [11, 22, 33].contains(v)) {
            v = String(v).compactMap { $0.wholeNumberValue }.reduce(0, +)
        }
        return v
    }

    /// Life Path: reduce month, day and year separately, then sum.
    public static func lifePath(_ d: DayStamp) -> Int { reduce(reduce(d.month) + reduce(d.day) + reduce(d.year)) }
    public static func personalYear(_ birth: DayStamp, in year: Int) -> Int { reduce(reduce(birth.month) + reduce(birth.day) + reduce(year), keepMasters: false) }
    public static func personalDay(_ birth: DayStamp, on day: DayStamp) -> Int {
        reduce(personalYear(birth, in: day.year) + reduce(day.month) + reduce(day.day), keepMasters: false)
    }
    /// Pythagorean expression number from the full name.
    public static func expression(_ name: String) -> Int {
        let total = name.uppercased().unicodeScalars.compactMap { s -> Int? in
            guard s.value >= 65 && s.value <= 90 else { return nil }
            return Int((s.value - 65) % 9) + 1
        }.reduce(0, +)
        return reduce(total)
    }

    public static func meaning(_ n: Int) -> String {
        switch n {
        case 1: return "beginnings and independence"; case 2: return "partnership and diplomacy"; case 3: return "creativity and joy"
        case 4: return "foundations and steady work"; case 5: return "change and adventure"; case 6: return "home, care and responsibility"
        case 7: return "reflection and discovery"; case 8: return "ambition and achievement"; case 9: return "completion and generosity"
        case 11: return "intuition and inspiration (master number)"; case 22: return "master builder (master number)"
        case 33: return "master teacher (master number)"; default: return "unfolding"
        }
    }
}
