import Foundation

/// RFC 5545 (iCalendar) VEVENT import for imported calendar files.
public enum ICSImporter {
    public static func parse(_ text: String, source: EvidenceSourceKind = .importedCalendar) -> [PlannedEvent] {
        // Unfold continuation lines.
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        var events: [PlannedEvent] = []
        var cur: [String: String]?
        for raw in unfolded.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "BEGIN:VEVENT" { cur = [:]; continue }
            if line == "END:VEVENT" {
                if let c = cur, let start = c["DTSTART"].flatMap(day) {
                    var end = c["DTEND"].flatMap(day)
                    // All-day DTEND is exclusive.
                    if let e = end, c["DTEND_ALLDAY"] == "1" { end = e.adding(days: -1) }
                    if let e = end, e <= start { end = nil }
                    let title = unescape(c["SUMMARY"] ?? "Untitled event")
                    events.append(PlannedEvent(title: title, date: start, endDate: end, location: unescape(c["LOCATION"] ?? ""),
                                               notes: unescape(c["DESCRIPTION"] ?? ""), isTravel: PredictionCategory.infer(from: title) == .travel,
                                               isPublic: c["CLASS"] == "PUBLIC", source: source,
                                               sourceReference: "ics:\(c["UID"] ?? UUID().uuidString)"))
                }
                cur = nil; continue
            }
            guard cur != nil, let colon = line.firstIndex(of: ":") else { continue }
            let keyPart = String(line[..<colon]), value = String(line[line.index(after: colon)...])
            let key = keyPart.split(separator: ";").first.map(String.init) ?? keyPart
            cur?[key] = value
            if key == "DTEND" && keyPart.contains("VALUE=DATE") { cur?["DTEND_ALLDAY"] = "1" }
        }
        return events
    }

    static func day(_ v: String) -> DayStamp? {
        let digits = v.prefix(8)
        guard digits.count == 8, let y = Int(digits.prefix(4)), let m = Int(digits.dropFirst(4).prefix(2)), let d = Int(digits.suffix(2)) else { return nil }
        return DayStamp(year: y, month: m, day: d)
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
    }
}

/// GEDCOM 5.5 family-tree import (individuals, births, families).
public enum GEDCOMImporter {
    public struct Individual: Sendable, Hashable { public var xref: String; public var name: String; public var birth: DayStamp?; public var sex: String? }
    public struct Family: Sendable, Hashable { public var husband: String?; public var wife: String?; public var children: [String] }
    public struct Result: Sendable { public var individuals: [Individual]; public var families: [Family] }

    public static func parse(_ text: String) -> Result {
        var inds: [Individual] = [], fams: [Family] = []
        var curInd: Individual?, curFam: Family?
        var inBirth = false
        func flush() {
            if let i = curInd { inds.append(i) }; if let f = curFam { fams.append(f) }
            curInd = nil; curFam = nil; inBirth = false
        }
        for raw in text.components(separatedBy: .newlines) {
            let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count >= 2, let level = Int(parts[0]) else { continue }
            if level == 0 {
                flush()
                if parts.count == 3 && parts[2] == "INDI" { curInd = Individual(xref: parts[1], name: "", birth: nil, sex: nil) }
                if parts.count == 3 && parts[2] == "FAM" { curFam = Family(husband: nil, wife: nil, children: []) }
                continue
            }
            let tag = parts[1], value = parts.count > 2 ? parts[2] : ""
            if level == 1 { inBirth = tag == "BIRT" }
            if curInd != nil {
                if tag == "NAME" && level == 1 { curInd!.name = value.replacingOccurrences(of: "/", with: "").trimmingCharacters(in: .whitespaces) }
                if tag == "SEX" { curInd!.sex = value }
                if tag == "DATE" && inBirth { curInd!.birth = date(value) }
            }
            if curFam != nil {
                if tag == "HUSB" { curFam!.husband = value }
                if tag == "WIFE" { curFam!.wife = value }
                if tag == "CHIL" { curFam!.children.append(value) }
            }
        }
        flush()
        return Result(individuals: inds, families: fams)
    }

    static let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    /// Only exact dates ("12 MAR 1990") are accepted — partial dates are never completed by guessing.
    static func date(_ s: String) -> DayStamp? {
        let p = s.uppercased().split(separator: " ").map(String.init)
        guard p.count == 3, let d = Int(p[0]), let m = months.firstIndex(of: p[1]), let y = Int(p[2]) else { return nil }
        return DayStamp(year: y, month: m + 1, day: d)
    }

    /// Relationship triples (parentXref, childXref) and spouse pairs.
    public static func links(_ r: Result) -> (parentChild: [(String, String)], partners: [(String, String)], siblings: [(String, String)]) {
        var pc: [(String, String)] = [], sp: [(String, String)] = [], sib: [(String, String)] = []
        for f in r.families {
            for parent in [f.husband, f.wife].compactMap({ $0 }) { for c in f.children { pc.append((parent, c)) } }
            if let h = f.husband, let w = f.wife { sp.append((h, w)) }
            for (i, a) in f.children.enumerated() { for b in f.children.dropFirst(i + 1) { sib.append((a, b)) } }
        }
        return (pc, sp, sib)
    }
}

/// A small built-in gazetteer so birth places can be resolved offline. Users can always enter coordinates directly.
public enum Gazetteer {
    public struct City: Sendable, Hashable { public var name: String; public var country: String; public var point: GeoPoint; public var timeZoneID: String }
    private static let raw: [(String, String, Double, Double, String)] = [
        ("New York", "United States", 40.7128, -74.0060, "America/New_York"), ("Los Angeles", "United States", 34.0522, -118.2437, "America/Los_Angeles"),
        ("Chicago", "United States", 41.8781, -87.6298, "America/Chicago"), ("Houston", "United States", 29.7604, -95.3698, "America/Chicago"),
        ("Phoenix", "United States", 33.4484, -112.0740, "America/Phoenix"), ("Denver", "United States", 39.7392, -104.9903, "America/Denver"),
        ("Seattle", "United States", 47.6062, -122.3321, "America/Los_Angeles"), ("Miami", "United States", 25.7617, -80.1918, "America/New_York"),
        ("Atlanta", "United States", 33.7490, -84.3880, "America/New_York"), ("Boston", "United States", 42.3601, -71.0589, "America/New_York"),
        ("Dallas", "United States", 32.7767, -96.7970, "America/Chicago"), ("San Francisco", "United States", 37.7749, -122.4194, "America/Los_Angeles"),
        ("Minneapolis", "United States", 44.9778, -93.2650, "America/Chicago"), ("Milwaukee", "United States", 43.0389, -87.9065, "America/Chicago"),
        ("Madison", "United States", 43.0731, -89.4012, "America/Chicago"), ("Detroit", "United States", 42.3314, -83.0458, "America/Detroit"),
        ("Toronto", "Canada", 43.6532, -79.3832, "America/Toronto"), ("Vancouver", "Canada", 49.2827, -123.1207, "America/Vancouver"),
        ("Mexico City", "Mexico", 19.4326, -99.1332, "America/Mexico_City"), ("São Paulo", "Brazil", -23.5505, -46.6333, "America/Sao_Paulo"),
        ("Buenos Aires", "Argentina", -34.6037, -58.3816, "America/Argentina/Buenos_Aires"), ("London", "United Kingdom", 51.5074, -0.1278, "Europe/London"),
        ("Dublin", "Ireland", 53.3498, -6.2603, "Europe/Dublin"), ("Paris", "France", 48.8566, 2.3522, "Europe/Paris"),
        ("Berlin", "Germany", 52.5200, 13.4050, "Europe/Berlin"), ("Madrid", "Spain", 40.4168, -3.7038, "Europe/Madrid"),
        ("Rome", "Italy", 41.9028, 12.4964, "Europe/Rome"), ("Amsterdam", "Netherlands", 52.3676, 4.9041, "Europe/Amsterdam"),
        ("Zurich", "Switzerland", 47.3769, 8.5417, "Europe/Zurich"), ("Stockholm", "Sweden", 59.3293, 18.0686, "Europe/Stockholm"),
        ("Moscow", "Russia", 55.7558, 37.6173, "Europe/Moscow"), ("Istanbul", "Türkiye", 41.0082, 28.9784, "Europe/Istanbul"),
        ("Cairo", "Egypt", 30.0444, 31.2357, "Africa/Cairo"), ("Lagos", "Nigeria", 6.5244, 3.3792, "Africa/Lagos"),
        ("Nairobi", "Kenya", -1.2921, 36.8219, "Africa/Nairobi"), ("Johannesburg", "South Africa", -26.2041, 28.0473, "Africa/Johannesburg"),
        ("Dubai", "United Arab Emirates", 25.2048, 55.2708, "Asia/Dubai"), ("Mumbai", "India", 19.0760, 72.8777, "Asia/Kolkata"),
        ("Delhi", "India", 28.7041, 77.1025, "Asia/Kolkata"), ("Bangkok", "Thailand", 13.7563, 100.5018, "Asia/Bangkok"),
        ("Singapore", "Singapore", 1.3521, 103.8198, "Asia/Singapore"), ("Hong Kong", "China", 22.3193, 114.1694, "Asia/Hong_Kong"),
        ("Shanghai", "China", 31.2304, 121.4737, "Asia/Shanghai"), ("Beijing", "China", 39.9042, 116.4074, "Asia/Shanghai"),
        ("Seoul", "South Korea", 37.5665, 126.9780, "Asia/Seoul"), ("Tokyo", "Japan", 35.6762, 139.6503, "Asia/Tokyo"),
        ("Manila", "Philippines", 14.5995, 120.9842, "Asia/Manila"), ("Sydney", "Australia", -33.8688, 151.2093, "Australia/Sydney"),
        ("Melbourne", "Australia", -37.8136, 144.9631, "Australia/Melbourne"), ("Auckland", "New Zealand", -36.8485, 174.7633, "Pacific/Auckland"),
    ]
    public static let cities: [City] = raw.map { City(name: $0.0, country: $0.1, point: GeoPoint(latitude: $0.2, longitude: $0.3), timeZoneID: $0.4) }

    public static func search(_ q: String) -> [City] {
        let t = q.lowercased().trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        return cities.filter { $0.name.lowercased().hasPrefix(t) || $0.country.lowercased().hasPrefix(t) }
    }
}
