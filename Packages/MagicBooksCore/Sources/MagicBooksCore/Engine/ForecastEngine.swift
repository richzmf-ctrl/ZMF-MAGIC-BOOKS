import Foundation

/// A forecast candidate derived from a stored record. The Forecasting Agent may
/// rephrase the text, but the evidence and references always come from here.
public struct ForecastCandidate: Sendable, Hashable {
    public var key: String
    public var category: PredictionCategory
    public var layer: PredictionLayer
    public var method: ForecastMethod
    public var baseText: String
    public var evidence: [EvidenceItem]
    public var assumptions: [String]
    public var uncertainty: String
    public var probability: Double?
    public var probabilityBasis: String?
    public var alternatives: [String]
    public var verificationCriteria: String
    public var weight: Double
    public var relatedPlanID: UUID?
}

/// ZMF Destiny — evidence collection and statistical forecasting (Evidence Research + Forecasting tools).
public enum ForecastEngine {
    /// Minimum observations before a frequency estimate is shown.
    public static let minObservations = 5

    /// Laplace rule of succession: (k + 1) / (n + 2). Defensible for small samples; only shown when n ≥ 5.
    public static func laplace(successes k: Int, trials n: Int) -> Double? {
        guard n >= minObservations else { return nil }
        return Double(k + 1) / Double(n + 2)
    }

    static let fixedHolidays: [(Int, Int, String)] = [
        (12, 24, "Christmas Eve"), (12, 25, "Christmas Day"), (12, 31, "New Year's Eve"), (1, 1, "New Year's Day"),
        (2, 14, "Valentine's Day"), (10, 31, "Halloween"), (3, 17, "St. Patrick's Day"),
    ]

    public static func holiday(on d: DayStamp) -> String? { fixedHolidays.first { $0.0 == d.month && $0.1 == d.day }?.2 }

    public static func season(of d: DayStamp, southernHemisphere: Bool = false) -> String {
        let s: String
        switch d.month { case 12, 1, 2: s = "winter"; case 3, 4, 5: s = "spring"; case 6, 7, 8: s = "summer"; default: s = "autumn" }
        guard southernHemisphere else { return s }
        return ["winter": "summer", "summer": "winter", "spring": "autumn", "autumn": "spring"][s]!
    }

    public static func candidates(for person: Person, on day: DayStamp, state: LibraryState, sky: SkySnapshot, themes: [String]) -> [ForecastCandidate] {
        var out: [ForecastCandidate] = []

        // Historical plan-completion rate for this person (verified, non-test, advance forecasts only).
        let planHistory = state.predictions.filter { $0.personID == person.id && $0.method == .plannedEvent && !$0.isRetrospective && !$0.isTestData }
            .compactMap { $0.status.score }
        let planK = Int(planHistory.filter { $0 >= 1 }.count)
        let planProb = laplace(successes: planK, trials: planHistory.count)

        let plans = (person.upcomingEvents).filter { $0.covers(day) }
        for e in plans {
            let src = e.source == .appleCalendar && !person.consent.allowCalendarEvidence ? nil : e.source
            guard let source = src else { continue }
            let cat: PredictionCategory = e.isTravel ? .travel : PredictionCategory.infer(from: e.title + " " + e.notes)
            out.append(ForecastCandidate(
                key: "plan:\(e.id.uuidString)", category: cat, layer: .evidenceForecast, method: .plannedEvent,
                baseText: "\(person.firstName) is expected to take part in “\(e.title)”\(e.location.isEmpty ? "" : " at \(e.location)") as planned.",
                evidence: [EvidenceItem(source: source, summary: e.title + (e.notes.isEmpty ? "" : " — \(e.notes)"),
                                        reference: e.sourceReference.isEmpty ? "plan:\(e.id.uuidString)" : e.sourceReference)],
                assumptions: ["The plan has not changed since it was recorded."],
                uncertainty: "Plans can be postponed, moved or cancelled.",
                probability: planProb,
                probabilityBasis: planProb.map { _ in "Laplace estimate from \(planHistory.count) previously verified plans for this person" },
                alternatives: ["It goes ahead as planned.", "It is postponed.", "It happens, but with a change of plan or company."],
                verificationCriteria: "“\(e.title)” took place on \(day.longFormatted)\(e.endDate != nil ? " (or within the planned dates)" : "").",
                weight: 3, relatedPlanID: e.id))
        }

        for r in person.routines where r.weekdays.contains(day.weekday) {
            let n = r.observedHappened + r.observedMissed
            let p = laplace(successes: r.observedHappened, trials: n)
            out.append(ForecastCandidate(
                key: "routine:\(r.id.uuidString)", category: PredictionCategory.infer(from: r.title), layer: .evidenceForecast, method: .routineFrequency,
                baseText: "\(person.firstName)'s usual \(day.weekdayName) routine — \(r.title)\(r.timeOfDay.isEmpty ? "" : " (\(r.timeOfDay))") — is likely to happen.",
                evidence: [EvidenceItem(source: .routine, summary: "\(r.title) on \(r.weekdays.count) day(s) a week", reference: "routine:\(r.id.uuidString)")],
                assumptions: ["The routine continues as described."], uncertainty: "Routines vary with holidays, illness and travel.",
                probability: p, probabilityBasis: p.map { _ in "Laplace estimate from \(n) recorded observations (\(r.observedHappened) happened)" },
                alternatives: ["Routine as usual.", "Skipped today.", "Done at a different time or place."],
                verificationCriteria: "\(r.title) happened on \(day.longFormatted).", weight: 1.5, relatedPlanID: nil))
        }

        for a in person.anniversaries where a.month == day.month && a.day == day.day {
            let years = a.sinceYear.map { day.year - $0 }
            out.append(ForecastCandidate(
                key: "anniv:\(a.id.uuidString)", category: .celebrations, layer: .evidenceForecast, method: .anniversary,
                baseText: "The anniversary of \(a.title)\(years.map { " (\($0) years)" } ?? "") falls on this date and may be marked.",
                evidence: [EvidenceItem(source: .anniversary, summary: a.title, reference: "anniversary:\(a.id.uuidString)")],
                assumptions: ["Anniversaries are usually acknowledged."], uncertainty: "Whether it is celebrated is unknown.",
                probability: nil, probabilityBasis: nil, alternatives: ["Celebrated.", "Quietly remembered.", "Passes unnoticed."],
                verificationCriteria: "The anniversary was acknowledged in some way.", weight: 2.5, relatedPlanID: nil))
        }

        // Birthdays of the protagonist and their documented connections.
        var birthdayPeople: [Person] = [person]
        if let me = state.character(forPerson: person.id) {
            for rel in state.relationships(of: me.id) where rel.nature == .documented {
                if let other = state.character(rel.other(than: me.id)), let pid = other.personID, let p = state.person(pid) { birthdayPeople.append(p) }
            }
        }
        for p in birthdayPeople where p.birthDate.month == day.month && p.birthDate.day == day.day {
            out.append(ForecastCandidate(
                key: "birthday:\(p.id.uuidString)", category: .celebrations, layer: .evidenceForecast, method: .anniversary,
                baseText: p.id == person.id ? "It is \(person.firstName)'s birthday; some celebration or message is likely."
                                             : "It is \(p.firstName)'s birthday; \(person.firstName) may send wishes or celebrate.",
                evidence: [EvidenceItem(source: .userEntered, summary: "Date of birth of \(p.firstName)", reference: "person:\(p.id.uuidString)")],
                assumptions: ["Birthdays are usually acknowledged."], uncertainty: "The form of celebration is unknown.",
                probability: nil, probabilityBasis: nil, alternatives: ["A celebration.", "A simple message.", "Celebrated another day."],
                verificationCriteria: "The birthday was acknowledged.", weight: 3, relatedPlanID: nil))
        }

        if let h = holiday(on: day) {
            out.append(ForecastCandidate(
                key: "holiday:\(day.iso)", category: .holidays, layer: .evidenceForecast, method: .seasonal,
                baseText: "\(h) shapes the atmosphere of the day — gatherings, greetings or a change of routine.",
                evidence: [EvidenceItem(source: .seasonal, summary: "\(h) falls on \(day.longFormatted)", reference: "calendar:\(day.iso)")],
                assumptions: ["\(person.firstName) observes or is affected by \(h) (not confirmed)."],
                uncertainty: "Observance differs between people and regions.", probability: nil, probabilityBasis: nil,
                alternatives: ["Celebrates with family.", "Celebrates with friends.", "An ordinary day."],
                verificationCriteria: "\(h) affected \(person.firstName)'s day in some noticeable way.", weight: 1.2, relatedPlanID: nil))
        }

        // Layer Two: one symbolic horoscope entry.
        if let theme = themes.first {
            out.append(ForecastCandidate(
                key: "astro:\(day.iso)", category: theme.lowercased().contains("venus") ? .romance : .personalGrowth,
                layer: .horoscope, method: .astrologicalTheme,
                baseText: "Symbolic theme for the day: \(theme).",
                evidence: [EvidenceItem(source: .astronomy, summary: sky.summaryLine, reference: "sky:\(day.iso)")],
                assumptions: ["Astrology is used as a creative lens."], uncertainty: "Not scientifically validated.",
                probability: nil, probabilityBasis: nil, alternatives: [], verificationCriteria: "Not evaluated for accuracy (symbolic).",
                weight: 1, relatedPlanID: nil))
        }
        return out.sorted { $0.weight > $1.weight }
    }

    /// Source Verification Agent: every reference must resolve to a stored record or calculation.
    public static func referencesResolve(_ c: ForecastCandidate, person: Person, state: LibraryState) -> Bool {
        c.evidence.allSatisfy { ev in
            let ref = ev.reference
            if ref.hasPrefix("plan:") { return person.upcomingEvents.contains { "plan:\($0.id.uuidString)" == ref } }
            if ref.hasPrefix("routine:") { return person.routines.contains { "routine:\($0.id.uuidString)" == ref } }
            if ref.hasPrefix("anniversary:") { return person.anniversaries.contains { "anniversary:\($0.id.uuidString)" == ref } }
            if ref.hasPrefix("person:") { return state.people.contains { "person:\($0.id.uuidString)" == ref } }
            if ref.hasPrefix("sky:") || ref.hasPrefix("calendar:") { return true }
            // External references (calendar identifiers, ICS UIDs) are stored with the plan itself.
            return person.upcomingEvents.contains { $0.sourceReference == ref }
        }
    }
}

/// ZMF Genre — the reader never picks the genre.
public enum GenreEngine {
    public static let defaultFamilyWeights: [Genre.Family: Double] = [
        .romance: 0.50, .drama: 0.15, .adventure: 0.10, .comingOfAge: 0.08, .mystery: 0.05, .comedy: 0.05, .familyFriendship: 0.05, .other: 0.02,
    ]

    public struct Context: Sendable {
        public var day: DayStamp
        public var romanceAllowed: Bool
        public var age: Int
        public var interests: [String]
        public var themes: [String]
        public var hasTravel: Bool
        public var previousPrimary: Genre?
        public var hasSharedEvent: Bool
        public var hasActiveRomanceArc: Bool
        public var familyEvent: Bool
        public var seed: String
        public var baseWeights: [Genre.Family: Double]
        public init(day: DayStamp, romanceAllowed: Bool, age: Int, interests: [String], themes: [String], hasTravel: Bool, previousPrimary: Genre?,
                    hasSharedEvent: Bool, hasActiveRomanceArc: Bool, familyEvent: Bool, seed: String, baseWeights: [Genre.Family: Double] = GenreEngine.defaultFamilyWeights) {
            self.day = day; self.romanceAllowed = romanceAllowed; self.age = age; self.interests = interests; self.themes = themes
            self.hasTravel = hasTravel; self.previousPrimary = previousPrimary; self.hasSharedEvent = hasSharedEvent
            self.hasActiveRomanceArc = hasActiveRomanceArc; self.familyEvent = familyEvent; self.seed = seed; self.baseWeights = baseWeights
        }
    }

    public static func familyWeights(_ c: Context) -> [Genre.Family: Double] {
        var w = c.baseWeights
        let themeText = c.themes.joined(separator: " ").lowercased()
        let interests = c.interests.joined(separator: " ").lowercased()
        if themeText.contains("venus") || themeText.contains("romance") { w[.romance, default: 0] *= 1.15 }
        if themeText.contains("mars") || themeText.contains("adventure") || c.hasTravel { w[.adventure, default: 0] *= 1.6 }
        if themeText.contains("mercury retrograde") { w[.mystery, default: 0] *= 1.4 }
        if c.hasSharedEvent { w[.familyFriendship, default: 0] *= 1.8; w[.drama, default: 0] *= 1.2 }
        if c.familyEvent { w[.familyFriendship, default: 0] *= 2 }
        if c.age < 21 { w[.comingOfAge, default: 0] *= 2 }
        if interests.contains("mystery") || interests.contains("crime") { w[.mystery, default: 0] *= 1.8 }
        if interests.contains("comedy") || interests.contains("improv") { w[.comedy, default: 0] *= 1.8 }
        if interests.contains("music") || interests.contains("fantasy") || interests.contains("sci") { w[.other, default: 0] *= 2.5 }
        if let prev = c.previousPrimary { w[prev.family, default: 0] *= 1.25 } // genre inertia across chapters
        if c.hasActiveRomanceArc { w[.romance, default: 0] *= 1.2 }
        // Romance is never forced: consent and age gate it entirely.
        if !c.romanceAllowed { w[.romance] = 0 }
        let total = w.values.reduce(0, +)
        return total > 0 ? w.mapValues { $0 / total } : defaultFamilyWeights
    }

    static func subgenres(_ f: Genre.Family, _ c: Context) -> [Genre] {
        let season = ForecastEngine.season(of: c.day)
        let holiday = ForecastEngine.holiday(on: c.day) != nil || (c.day.month == 12 && c.day.day >= 15)
        switch f {
        case .romance:
            var g: [Genre] = [.contemporaryRomance, .slowBurnRomance, .romanticComedy, .friendsToLovers]
            if holiday { g.insert(.holidayRomance, at: 0) }
            if season == "winter" { g.append(.winterRomance) }
            if season == "summer" { g.insert(.summerRomance, at: 0) }
            if c.hasTravel { g.insert(.travelRomance, at: 0) }
            if c.themes.joined().lowercased().contains("retrograde") { g.append(.secondChanceRomance) }
            g += [.romanticDrama, .romanticMystery]
            return g
        case .drama: return c.hasSharedEvent ? [.ensembleDrama, .contemporaryFiction, .careerDrama] : [.contemporaryFiction, .careerDrama, .suspense, .ensembleDrama]
        case .adventure: return c.hasTravel ? [.roadTripAdventure, .adventure] : [.adventure, .roadTripAdventure]
        case .comingOfAge: return [.comingOfAge]
        case .mystery: return [.mystery, .suspense]
        case .comedy: return [.comedy, .romanticComedy].filter { c.romanceAllowed || $0 != .romanticComedy }
        case .familyFriendship: return c.familyEvent ? [.familySaga, .friendshipDrama, .sliceOfLife] : [.friendshipDrama, .sliceOfLife, .familySaga]
        case .other:
            let i = c.interests.joined(separator: " ").lowercased()
            var g: [Genre] = [.magicalRealism, .inspirational]
            if i.contains("music") { g.insert(.musicalFiction, at: 0) }
            if i.contains("fantasy") { g.insert(.fantasy, at: 0) }
            if i.contains("sci") { g.insert(.scienceFiction, at: 0) }
            if i.contains("history") { g.insert(.historicalFiction, at: 0) }
            return g
        }
    }

    public static func select(_ c: Context) -> (primary: Genre, secondary: Genre) {
        var rng = SeededRandom(string: c.seed)
        let w = familyWeights(c)
        func pick(excluding: Genre.Family?) -> Genre.Family {
            let pool = w.filter { $0.key != excluding && $0.value > 0 }.sorted { $0.key.rawValue < $1.key.rawValue }
            let total = pool.map(\.value).reduce(0, +)
            var r = rng.unit() * total
            for (k, v) in pool { r -= v; if r <= 0 { return k } }
            return pool.last?.key ?? .drama
        }
        let pf = pick(excluding: nil)
        let sf = pick(excluding: pf)
        let ps = subgenres(pf, c), ss = subgenres(sf, c)
        // Favour the first (most contextual) subgenre, with some variety.
        let pi = rng.unit() < 0.6 ? 0 : Int(rng.unit() * Double(ps.count)) % ps.count
        let si = Int(rng.unit() * Double(ss.count)) % ss.count
        return (ps[pi], ss[si] == ps[pi] ? ss[(si + 1) % ss.count] : ss[si])
    }
}
