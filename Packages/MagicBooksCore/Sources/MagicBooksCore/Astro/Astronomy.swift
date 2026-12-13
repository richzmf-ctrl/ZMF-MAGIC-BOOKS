import Foundation

/// Positional astronomy for ZMF Astra.
///
/// Algorithms (public domain):
/// * Sun and Moon: J. Meeus, *Astronomical Algorithms* (2nd ed.), ch. 25 & 47 (truncated series).
/// * Planets: E. M. Standish, "Keplerian Elements for Approximate Positions of the Major Planets"
///   (JPL Solar System Dynamics), table 1, valid 1800–2050 AD.
/// Typical accuracy: Sun ~0.01°, Moon ~0.3°, planets better than ~1° — ample for zodiac signs and aspects.
public enum Astronomy {
    public static let deg = Double.pi / 180

    @inline(__always) public static func norm360(_ x: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    @inline(__always) static func sind(_ x: Double) -> Double { sin(x * deg) }
    @inline(__always) static func cosd(_ x: Double) -> Double { cos(x * deg) }

    public static func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }
    public static func date(fromJulianDay jd: Double) -> Date { Date(timeIntervalSince1970: (jd - 2440587.5) * 86400) }
    public static func centuries(_ jd: Double) -> Double { (jd - 2451545.0) / 36525 }

    public static func obliquity(_ jd: Double) -> Double {
        let t = centuries(jd)
        return 23.439291 - 0.0130042 * t - 1.64e-7 * t * t + 5.04e-7 * t * t * t
    }

    // MARK: Sun

    /// Apparent geocentric ecliptic longitude of the Sun (degrees, of date).
    public static func sunLongitude(_ jd: Double) -> Double {
        let t = centuries(jd)
        let l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        let m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t
        let c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sind(m)
            + (0.019993 - 0.000101 * t) * sind(2 * m) + 0.000289 * sind(3 * m)
        let omega = 125.04 - 1934.136 * t
        return norm360(l0 + c - 0.00569 - 0.00478 * sind(omega))
    }

    // MARK: Moon (Meeus ch. 47, principal terms)

    public struct MoonPosition: Sendable { public var longitude: Double; public var latitude: Double; public var distanceKm: Double }

    public static func moon(_ jd: Double) -> MoonPosition {
        let t = centuries(jd)
        let lp = norm360(218.3164477 + 481267.88123421 * t - 0.0015786 * t * t)
        let d = norm360(297.8501921 + 445267.1114034 * t - 0.0018819 * t * t)
        let m = norm360(357.5291092 + 35999.0502909 * t - 0.0001536 * t * t)
        let mp = norm360(134.9633964 + 477198.8675055 * t + 0.0087414 * t * t)
        let f = norm360(93.2720950 + 483202.0175233 * t - 0.0036539 * t * t)
        let e = 1 - 0.002516 * t - 0.0000074 * t * t

        // (D, M, M', F, Σl coefficient [1e-6 deg], Σr coefficient [1e-3 km])
        let lr: [(Double, Double, Double, Double, Double, Double)] = [
            (0, 0, 1, 0, 6288774, -20905355), (2, 0, -1, 0, 1274027, -3699111), (2, 0, 0, 0, 658314, -2955968),
            (0, 0, 2, 0, 213618, -569925), (0, 1, 0, 0, -185116, 48888), (0, 0, 0, 2, -114332, -3149),
            (2, 0, -2, 0, 58793, 246158), (2, -1, -1, 0, 57066, -152138), (2, 0, 1, 0, 53322, -170733),
            (2, -1, 0, 0, 45758, -204586), (0, 1, -1, 0, -40923, -129620), (1, 0, 0, 0, -34720, 108743),
            (0, 1, 1, 0, -30383, 104755), (2, 0, 0, -2, 15327, 10321), (0, 0, 1, 2, -12528, 0),
            (0, 0, 1, -2, 10980, 79661), (4, 0, -1, 0, 10675, -34782), (0, 0, 3, 0, 10034, -23210),
            (4, 0, -2, 0, 8548, -21636), (2, 1, -1, 0, -7888, 24208), (2, 1, 0, 0, -6766, 30824),
            (1, 0, -1, 0, -5163, -8379), (1, 1, 0, 0, 4987, -16675), (2, -1, 1, 0, 4036, -12831),
            (2, 0, 2, 0, 3994, -10445), (4, 0, 0, 0, 3861, -11650), (2, 0, -3, 0, 3665, 14403),
            (0, 1, -2, 0, -2689, -7003), (2, 0, -1, 2, -2602, 0), (2, -1, -2, 0, 2390, 10056),
            (1, 0, 1, 0, -2348, 6322), (2, -2, 0, 0, 2236, -9884),
        ]
        let bTerms: [(Double, Double, Double, Double, Double)] = [
            (0, 0, 0, 1, 5128122), (0, 0, 1, 1, 280602), (0, 0, 1, -1, 277693), (2, 0, 0, -1, 173237),
            (2, 0, -1, 1, 55413), (2, 0, -1, -1, 46271), (2, 0, 0, 1, 32573), (0, 0, 2, 1, 17198),
            (2, 0, 1, -1, 9266), (0, 0, 2, -1, 8822), (2, -1, 0, -1, 8216), (2, 0, -2, -1, 4324),
            (2, 0, 1, 1, 4200), (2, 1, 0, -1, -3359), (2, -1, -1, 1, 2463), (2, -1, 0, 1, 2211),
            (2, -1, -1, -1, 2065), (0, 1, -1, -1, -1870), (4, 0, -1, -1, 1828), (0, 1, 0, 1, -1794),
        ]
        var sl = 0.0, sr = 0.0, sb = 0.0
        for (cd, cm, cmp, cf, l, r) in lr {
            let arg = cd * d + cm * m + cmp * mp + cf * f
            let ef = abs(cm) == 1 ? e : (abs(cm) == 2 ? e * e : 1)
            sl += l * ef * sind(arg)
            sr += r * ef * cosd(arg)
        }
        for (cd, cm, cmp, cf, b) in bTerms {
            let arg = cd * d + cm * m + cmp * mp + cf * f
            let ef = abs(cm) == 1 ? e : (abs(cm) == 2 ? e * e : 1)
            sb += b * ef * sind(arg)
        }
        let a1 = 119.75 + 131.849 * t, a2 = 53.09 + 479264.290 * t, a3 = 313.45 + 481266.484 * t
        sl += 3958 * sind(a1) + 1962 * sind(lp - f) + 318 * sind(a2)
        sb += -2235 * sind(lp) + 382 * sind(a3) + 175 * sind(a1 - f) + 175 * sind(a1 + f) + 127 * sind(lp - mp) - 115 * sind(lp + mp)
        return MoonPosition(longitude: norm360(lp + sl / 1e6), latitude: sb / 1e6, distanceKm: 385000.56 + sr / 1000)
    }

    /// Mean longitude of the Moon's ascending node (North Node).
    public static func meanLunarNode(_ jd: Double) -> Double {
        let t = centuries(jd)
        return norm360(125.0445479 - 1934.1362891 * t + 0.0020754 * t * t)
    }

    // MARK: Planets (Standish 1800–2050)

    struct Elements { let a, e, i, l, peri, node: Double; let da, de, di, dl, dperi, dnode: Double }

    static let elements: [Body: Elements] = [
        .mercury: Elements(a: 0.38709927, e: 0.20563593, i: 7.00497902, l: 252.25032350, peri: 77.45779628, node: 48.33076593,
                           da: 0.00000037, de: 0.00001906, di: -0.00594749, dl: 149472.67411175, dperi: 0.16047689, dnode: -0.12534081),
        .venus: Elements(a: 0.72333566, e: 0.00677672, i: 3.39467605, l: 181.97909950, peri: 131.60246718, node: 76.67984255,
                         da: 0.00000390, de: -0.00004107, di: -0.00078890, dl: 58517.81538729, dperi: 0.00268329, dnode: -0.27769418),
        .earth: Elements(a: 1.00000261, e: 0.01671123, i: -0.00001531, l: 100.46457166, peri: 102.93768193, node: 0,
                         da: 0.00000562, de: -0.00004392, di: -0.01294668, dl: 35999.37244981, dperi: 0.32327364, dnode: 0),
        .mars: Elements(a: 1.52371034, e: 0.09339410, i: 1.84969142, l: -4.55343205, peri: -23.94362959, node: 49.55953891,
                        da: 0.00001847, de: 0.00007882, di: -0.00813131, dl: 19140.30268499, dperi: 0.44441088, dnode: -0.29257343),
        .jupiter: Elements(a: 5.20288700, e: 0.04838624, i: 1.30439695, l: 34.39644051, peri: 14.72847983, node: 100.47390909,
                           da: -0.00011607, de: -0.00013253, di: -0.00183714, dl: 3034.74612775, dperi: 0.21252668, dnode: 0.20469106),
        .saturn: Elements(a: 9.53667594, e: 0.05386179, i: 2.48599187, l: 49.95424423, peri: 92.59887831, node: 113.66242448,
                          da: -0.00125060, de: -0.00050991, di: 0.00193609, dl: 1222.49362201, dperi: -0.41897216, dnode: -0.28867794),
        .uranus: Elements(a: 19.18916464, e: 0.04725744, i: 0.77263783, l: 313.23810451, peri: 170.95427630, node: 74.01692503,
                          da: -0.00196176, de: -0.00004397, di: -0.00242939, dl: 428.48202785, dperi: 0.40805281, dnode: 0.04240589),
        .neptune: Elements(a: 30.06992276, e: 0.00859048, i: 1.77004347, l: -55.12002969, peri: 44.96476227, node: 131.78422574,
                           da: 0.00026291, de: 0.00005105, di: 0.00035372, dl: 218.45945325, dperi: -0.32241464, dnode: -0.00508664),
        .pluto: Elements(a: 39.48211675, e: 0.24882730, i: 17.14001206, l: 238.92903833, peri: 224.06891629, node: 110.30393684,
                         da: -0.00031596, de: 0.00005170, di: 0.00004818, dl: 145.20780515, dperi: -0.04062942, dnode: -0.01183482),
    ]

    static func heliocentric(_ body: Body, _ jd: Double) -> (x: Double, y: Double, z: Double) {
        let el = elements[body]!
        let t = centuries(jd)
        let a = el.a + el.da * t, e = el.e + el.de * t, i = el.i + el.di * t
        let l = el.l + el.dl * t, peri = el.peri + el.dperi * t, node = el.node + el.dnode * t
        let w = peri - node
        var m = norm360(l - peri); if m > 180 { m -= 360 }
        // Solve Kepler's equation (degrees form, Standish).
        let eStar = e / deg
        var ecc = m + eStar * sind(m)
        for _ in 0..<12 {
            let dm = m - (ecc - eStar * sind(ecc))
            let de = dm / (1 - e * cosd(ecc))
            ecc += de
            if abs(de) < 1e-7 { break }
        }
        let xp = a * (cosd(ecc) - e)
        let yp = a * sqrt(1 - e * e) * sind(ecc)
        let cw = cosd(w), sw = sind(w), cn = cosd(node), sn = sind(node), ci = cosd(i), si = sind(i)
        let x = (cw * cn - sw * sn * ci) * xp + (-sw * cn - cw * sn * ci) * yp
        let y = (cw * sn + sw * cn * ci) * xp + (-sw * sn + cw * cn * ci) * yp
        let z = (sw * si) * xp + (cw * si) * yp
        return (x, y, z)
    }

    /// Geocentric ecliptic longitude (degrees, equinox of date) for any body.
    public static func longitude(_ body: Body, _ jd: Double) -> Double {
        switch body {
        case .sun: return sunLongitude(jd)
        case .moon: return moon(jd).longitude
        case .northNode: return meanLunarNode(jd)
        case .earth: return norm360(sunLongitude(jd) + 180)
        default:
            let p = heliocentric(body, jd), e = heliocentric(.earth, jd)
            let lon = atan2(p.y - e.y, p.x - e.x) / deg
            // J2000 → equinox of date: general precession ≈ 1.39697° per century.
            return norm360(lon + 1.396971 * centuries(jd))
        }
    }

    /// Retrograde when the geocentric longitude is decreasing.
    public static func isRetrograde(_ body: Body, _ jd: Double) -> Bool {
        guard body.canRetrograde else { return false }
        var d = longitude(body, jd + 0.5) - longitude(body, jd - 0.5)
        if d > 180 { d -= 360 }; if d < -180 { d += 360 }
        return d < 0
    }

    // MARK: Time & houses

    public static func greenwichSiderealDegrees(_ jd: Double) -> Double {
        let t = centuries(jd)
        return norm360(280.46061837 + 360.98564736629 * (jd - 2451545) + 0.000387933 * t * t - t * t * t / 38710000)
    }

    public static func ascendant(jd: Double, location: GeoPoint) -> Double {
        let ramc = norm360(greenwichSiderealDegrees(jd) + location.longitude)
        let eps = obliquity(jd)
        let y = cosd(ramc)
        let x = -(sind(ramc) * cosd(eps) + tan(location.latitude * deg) * sind(eps))
        return norm360(atan2(y, x) / deg)
    }

    public static func midheaven(jd: Double, location: GeoPoint) -> Double {
        let ramc = norm360(greenwichSiderealDegrees(jd) + location.longitude)
        return norm360(atan2(sind(ramc), cosd(ramc) * cosd(obliquity(jd))) / deg)
    }

    // MARK: Lunar phases & eclipses

    /// Moon–Sun elongation in degrees (0 = new, 180 = full).
    public static func elongation(_ jd: Double) -> Double { norm360(moon(jd).longitude - sunLongitude(jd)) }

    public static func illumination(_ jd: Double) -> Double { (1 - cosd(elongation(jd))) / 2 }

    /// Finds the next instant after `jd` when elongation equals `target` (0 new, 90 first quarter, 180 full, 270 last quarter).
    public static func nextPhase(after jd: Double, target: Double) -> Double {
        func diff(_ j: Double) -> Double { var d = elongation(j) - target; d = norm360(d); return d > 180 ? d - 360 : d }
        var a = jd, step = 0.5
        var da = diff(a)
        while true {
            let b = a + step, db = diff(b)
            if da < 0 && db >= 0 && (db - da) < 90 {
                var lo = a, hi = b
                for _ in 0..<40 { let mid = (lo + hi) / 2; if diff(mid) < 0 { lo = mid } else { hi = mid } }
                return (lo + hi) / 2
            }
            a = b; da = db
            if a - jd > 40 { step = 1 }
            if a - jd > 400 { return jd }
        }
    }

    public enum EclipseKind: String, Codable, Sendable { case solar = "Solar eclipse", lunar = "Lunar eclipse" }

    public struct EclipseCandidate: Codable, Hashable, Sendable {
        public var kind: EclipseKind
        public var julianDay: Double
        public var moonLatitude: Double
        public var date: Date { Astronomy.date(fromJulianDay: julianDay) }
    }

    /// Eclipse seasons: a syzygy with the Moon close to the ecliptic.
    /// Approximate — based on lunar latitude limits (solar |β| < 1.42°, lunar |β| < 1.0°); visibility is not computed.
    public static func eclipses(from start: Double, to end: Double) -> [EclipseCandidate] {
        var out: [EclipseCandidate] = []
        var j = start
        while j < end {
            let nm = nextPhase(after: j, target: 0)
            let fm = nextPhase(after: j, target: 180)
            let first = min(nm, fm)
            if first > end || first <= j { break }
            let beta = moon(first).latitude
            if first == nm, abs(beta) < 1.42 { out.append(.init(kind: .solar, julianDay: first, moonLatitude: beta)) }
            if first == fm, abs(beta) < 1.0 { out.append(.init(kind: .lunar, julianDay: first, moonLatitude: beta)) }
            j = first + 1
        }
        return out
    }

    /// The instant the Sun reaches a given apparent longitude, searching forward from `jd`.
    public static func solarLongitudeCrossing(_ target: Double, after jd: Double) -> Double {
        func diff(_ j: Double) -> Double { var d = norm360(sunLongitude(j) - target); if d > 180 { d -= 360 }; return d }
        var a = jd
        while diff(a) >= 0 || diff(a + 1) < 0 { a += 1; if a - jd > 400 { break } }
        var lo = a, hi = a + 1
        for _ in 0..<40 { let m = (lo + hi) / 2; if diff(m) < 0 { lo = m } else { hi = m } }
        return (lo + hi) / 2
    }
}

public enum Body: String, Codable, CaseIterable, Sendable {
    case sun = "Sun", moon = "Moon", mercury = "Mercury", venus = "Venus", earth = "Earth", mars = "Mars"
    case jupiter = "Jupiter", saturn = "Saturn", uranus = "Uranus", neptune = "Neptune", pluto = "Pluto", northNode = "North Node"

    public static let chartBodies: [Body] = [.sun, .moon, .mercury, .venus, .mars, .jupiter, .saturn, .uranus, .neptune, .pluto, .northNode]
    public var canRetrograde: Bool { ![.sun, .moon, .earth, .northNode].contains(self) }

    public var glyph: String {
        switch self {
        case .sun: return "☉"; case .moon: return "☽"; case .mercury: return "☿"; case .venus: return "♀"; case .earth: return "⊕"
        case .mars: return "♂"; case .jupiter: return "♃"; case .saturn: return "♄"; case .uranus: return "♅"
        case .neptune: return "♆"; case .pluto: return "♇"; case .northNode: return "☊"
        }
    }
}
