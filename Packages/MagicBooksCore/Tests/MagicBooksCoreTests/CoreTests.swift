import XCTest
@testable import MagicBooksCore

final class HashingTests: XCTestCase {
    func testSHA256Vectors() {
        XCTAssertEqual(Hashing.sha256Hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Hashing.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let portable = PortableSHA256.hash(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(portable, "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testCRC32() { XCTAssertEqual(Hashing.crc32(Data("123456789".utf8)), 0xCBF43926) }
}

final class DayStampTests: XCTestCase {
    func testArithmetic() {
        let d = DayStamp("2026-12-15")!
        XCTAssertEqual(d.adding(days: 17).iso, "2027-01-01")
        XCTAssertEqual(d.days(to: DayStamp("2027-01-14")!), 30)
        XCTAssertEqual(d.weekdayName, "Tuesday")
        XCTAssertEqual(d.longFormatted, "December 15, 2026")
    }

    func testVolumeRanges() {
        let c = BookCollection(protagonistPersonID: UUID(), seriesTitle: "T", startDate: DayStamp("2026-12-15")!)
        XCTAssertEqual(c.volumeRange(1).upperBound.iso, "2027-01-13")
        XCTAssertEqual(c.volumeRange(2).lowerBound.iso, "2027-01-14")
        XCTAssertEqual(c.volumeRange(2).upperBound.iso, "2027-02-12")
        XCTAssertEqual(c.volumeRange(3).lowerBound.iso, "2027-02-13")
        XCTAssertEqual(c.volumeRange(3).upperBound.iso, "2027-03-14")
        XCTAssertEqual(c.volumeNumber(for: DayStamp("2027-01-13")!), 1)
        XCTAssertEqual(c.volumeNumber(for: DayStamp("2027-01-14")!), 2)
    }
}

final class AstronomyTests: XCTestCase {
    func testSunMeeusExample25a() {
        // 1992 Oct 13.0 TD → apparent longitude 199.90895°
        XCTAssertEqual(Astronomy.sunLongitude(2448908.5), 199.909, accuracy: 0.02)
    }

    func testMoonMeeusExample47a() {
        // 1992 Apr 12.0 TD → λ 133.162655°, β −3.229126°, Δ 368409.7 km
        let m = Astronomy.moon(2448724.5)
        XCTAssertEqual(m.longitude, 133.1627, accuracy: 0.3)
        XCTAssertEqual(m.latitude, -3.2291, accuracy: 0.2)
        XCTAssertEqual(m.distanceKm, 368409.7, accuracy: 600)
    }

    func testFullMoonJanuary2024() {
        // Full moon 2024-01-25 17:54 UTC
        let start = Astronomy.julianDay(DayStamp("2024-01-20")!.noonUTC)
        let fm = Astronomy.nextPhase(after: start, target: 180)
        let expected = Astronomy.julianDay(DayStamp.calendar(TimeZone(identifier: "UTC")!).date(from: DateComponents(year: 2024, month: 1, day: 25, hour: 17, minute: 54))!)
        XCTAssertEqual(fm, expected, accuracy: 0.25)
    }

    func testPlanetSignsAndRetrograde() {
        let jul2024 = Astronomy.julianDay(DayStamp("2024-07-01")!.noonUTC)
        XCTAssertEqual(ZodiacSign(longitude: Astronomy.longitude(.jupiter, jul2024)), .gemini)
        XCTAssertEqual(ZodiacSign(longitude: Astronomy.longitude(.saturn, jul2024)), .pisces)
        XCTAssertTrue(Astronomy.isRetrograde(.mercury, Astronomy.julianDay(DayStamp("2024-04-10")!.noonUTC)))
        XCTAssertFalse(Astronomy.isRetrograde(.mercury, Astronomy.julianDay(DayStamp("2024-03-15")!.noonUTC)))
    }

    func testEclipses() {
        let a = Astronomy.julianDay(DayStamp("2024-04-01")!.noonUTC)
        let solar = Astronomy.eclipses(from: a, to: a + 14).filter { $0.kind == .solar }
        XCTAssertEqual(solar.count, 1)
        XCTAssertEqual(DayStamp(date: solar[0].date, timeZone: TimeZone(identifier: "UTC")!).iso, "2024-04-08")
        let b = Astronomy.julianDay(DayStamp("2025-03-10")!.noonUTC)
        XCTAssertEqual(Astronomy.eclipses(from: b, to: b + 8).filter { $0.kind == .lunar }.count, 1)
        // A full moon outside eclipse season is not flagged.
        let c = Astronomy.julianDay(DayStamp("2024-06-18")!.noonUTC)
        XCTAssertTrue(Astronomy.eclipses(from: c, to: c + 5).isEmpty)
    }

    func testChineseZodiac() {
        XCTAssertEqual(ChineseZodiac.lunarNewYear(2026).iso, "2026-02-17")
        XCTAssertEqual(ChineseZodiac.lunarNewYear(2024).iso, "2024-02-10")
        XCTAssertEqual(ChineseZodiac.lunarNewYear(2025).iso, "2025-01-29")
        XCTAssertEqual(ChineseZodiac.sign(for: DayStamp("2026-12-15")!).description, "Fire Horse")
        XCTAssertEqual(ChineseZodiac.sign(for: DayStamp("2000-01-15")!).description, "Earth Rabbit")
    }

    func testNumerology() {
        XCTAssertEqual(Numerology.lifePath(DayStamp("1990-03-12")!), 7)
        XCTAssertEqual(Numerology.lifePath(DayStamp("1989-11-29")!), 4)
        XCTAssertEqual(Numerology.expression("ABC"), 6)
        XCTAssertTrue((1...9).contains(Numerology.personalDay(DayStamp("1990-03-12")!, on: DayStamp("2026-12-15")!)))
    }

    func testNatalChartNeverInventsBirthTime() {
        var p = Fixtures.person("Test Person", born: "1995-07-04")
        let chart = ChartCalculator.natal(for: p)
        XCTAssertNil(chart.ascendant)
        XCTAssertFalse(chart.availability.risingAvailable)
        XCTAssertEqual(chart.sunSign, .cancer)
        p.birthTime = BirthTime(hour: 14, minute: 30)
        p.birthTimeZoneID = "America/Chicago"
        p.birthLocation = GeoPoint(latitude: 43.0731, longitude: -89.4012)
        let timed = ChartCalculator.natal(for: p)
        XCTAssertNotNil(timed.ascendant)
        XCTAssertTrue(timed.availability.housesAvailable)
        XCTAssertTrue(timed.positions.allSatisfy { ($0.house ?? 0) >= 1 && ($0.house ?? 0) <= 12 })
        XCTAssertTrue(timed.availability.moonSignCertain)
    }

    func testDailySnapshotAndReadings() {
        let p = Fixtures.person("Test Person", born: "1995-06-21")
        let sky = HoroscopeEngine.snapshot(for: DayStamp("2026-12-15")!, natal: ChartCalculator.natal(for: p), birth: p.birthDate)
        XCTAssertEqual(sky.positions.first { $0.body == .sun }?.sign, .sagittarius)
        XCTAssertFalse(HoroscopeEngine.storyThemes(sky, natal: nil).isEmpty)
        for scope in HoroscopeScope.allCases {
            XCTAssertFalse(HoroscopeEngine.reading(scope, start: DayStamp("2026-12-15")!, person: p).headline.isEmpty)
        }
    }
}

final class ArchiveTests: XCTestCase {
    func testChainDetectsTampering() {
        var chain: [ArchiveRecord] = []
        for i in 0..<3 { _ = DestinyArchive.append(.predictionCreated, subject: UUID(), payload: "p\(i)", expectedDate: nil, model: "m", at: Date(), to: &chain) }
        guard case .intact(let n, _) = DestinyArchive.verify(chain) else { return XCTFail() }
        XCTAssertEqual(n, 3)
        var tampered = chain
        tampered[1].payload = "edited"
        XCTAssertEqual(DestinyArchive.verify(tampered), .broken(atSequence: 1, reason: "Payload was modified"))
        var redacted = chain
        redacted[1].payload = "[redacted]"; redacted[1].redacted = true
        if case .broken = DestinyArchive.verify(redacted) { XCTFail("Redaction must not break the chain") }
        var reordered = chain
        reordered.swapAt(0, 1)
        if case .intact = DestinyArchive.verify(reordered) { XCTFail("Reordering must be detected") }
    }
}

final class EngineUnitTests: XCTestCase {
    func testGenreRespectsConsentAndWeights() {
        let ctx = GenreEngine.Context(day: DayStamp("2026-12-15")!, romanceAllowed: false, age: 30, interests: [], themes: [], hasTravel: false,
                                      previousPrimary: nil, hasSharedEvent: false, hasActiveRomanceArc: false, familyEvent: false, seed: "x")
        let w = GenreEngine.familyWeights(ctx)
        XCTAssertEqual(w[.romance] ?? 0, 0)
        XCTAssertEqual(w.values.reduce(0, +), 1, accuracy: 1e-9)
        for i in 0..<50 {
            var c = ctx; c.seed = "s\(i)"
            let g = GenreEngine.select(c)
            XCTAssertNotEqual(g.primary.family, .romance)
            XCTAssertNotEqual(g.primary, g.secondary)
        }
        var on = ctx; on.romanceAllowed = true
        let picks = (0..<400).map { i -> Genre in on.seed = "r\(i)"; return GenreEngine.select(on).primary }
        let share = Double(picks.filter { $0.family == .romance }.count) / 400
        XCTAssertGreaterThan(share, 0.35, "Romance should dominate by default")
        XCTAssertEqual(GenreEngine.select(on).primary, GenreEngine.select(on).primary, "Deterministic per seed")
        XCTAssertGreaterThanOrEqual(Genre.allCases.count, 30)
        XCTAssertGreaterThanOrEqual(PredictionCategory.allCases.count, 30)
        XCTAssertEqual(DestinyAgent.allCases.count, 20)
    }

    func testJSONExtraction() {
        struct R: Decodable { var title: String }
        XCTAssertEqual(JSONExtraction.decode(R.self, from: "Here you go:\n```json\n{\"title\": \"A {braced} \\\"name\\\"\",}\n```")?.title, "A {braced} \"name\"")
        XCTAssertNil(JSONExtraction.decode(R.self, from: "no json here"))
    }

    func testTruncatedAndLooseOutlineReplies() {
        // Cut off by the token limit mid-string: the complete leading beats survive.
        let cut = #"{"beats": ["Avery wakes early", "A letter arrives", "The café at noon", "A walk in the sno"#
        let o = JSONExtraction.decode(OutlineReply.self, from: cut)
        XCTAssertEqual(o?.beats, ["Avery wakes early", "A letter arrives", "The café at noon"])
        // Beats as objects, scenarios as bare strings.
        let loose = #"{"beats": [{"beat": "One"}, {"description": "Two"}], "fictionalScenarios": ["A stranger smiles"], "alternativeOutcomes": ["Rain"]}"#
        let l = JSONExtraction.decode(OutlineReply.self, from: loose)
        XCTAssertEqual(l?.beats, ["One", "Two"])
        XCTAssertEqual(l?.fictionalScenarios?.first?.text, "A stranger smiles")
        XCTAssertEqual(l?.alternativeOutcomes, ["Rain"])
    }

    func testLaplaceNeedsEnoughData() {
        XCTAssertNil(ForecastEngine.laplace(successes: 3, trials: 4))
        XCTAssertEqual(ForecastEngine.laplace(successes: 8, trials: 10)!, 0.75, accuracy: 1e-9)
    }

    func testImporters() {
        let ics = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        UID:abc-123\r
        DTSTART;VALUE=DATE:20261217\r
        DTEND;VALUE=DATE:20261219\r
        SUMMARY:Winter festival\\, downtown\r
        LOCATION:Town square\r
        CLASS:PUBLIC\r
        END:VEVENT\r
        END:VCALENDAR
        """
        let ev = ICSImporter.parse(ics)
        XCTAssertEqual(ev.count, 1)
        XCTAssertEqual(ev[0].title, "Winter festival, downtown")
        XCTAssertEqual(ev[0].date.iso, "2026-12-17")
        XCTAssertEqual(ev[0].endDate?.iso, "2026-12-18")
        XCTAssertTrue(ev[0].isPublic)

        let ged = """
        0 @I1@ INDI
        1 NAME Ada /Example/
        1 BIRT
        2 DATE 12 MAR 1960
        0 @I2@ INDI
        1 NAME Ben /Example/
        1 BIRT
        2 DATE ABT 1990
        0 @F1@ FAM
        1 HUSB @I1@
        1 CHIL @I2@
        0 TRLR
        """
        let r = GEDCOMImporter.parse(ged)
        XCTAssertEqual(r.individuals.count, 2)
        XCTAssertEqual(r.individuals[0].birth?.iso, "1960-03-12")
        XCTAssertNil(r.individuals[1].birth, "Approximate dates are not converted into invented exact dates")
        XCTAssertEqual(GEDCOMImporter.links(r).parentChild.first?.1, "@I2@")
    }
}
