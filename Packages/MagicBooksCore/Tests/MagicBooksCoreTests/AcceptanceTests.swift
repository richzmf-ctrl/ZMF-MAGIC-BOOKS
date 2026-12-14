import XCTest
@testable import MagicBooksCore

/// Mandatory acceptance scenario (spec §31) with synthetic profiles and a controlled test clock.
/// Uses the scripted test double for determinism; genuine on-device inference is covered by
/// MagicBooksLlamaTests (real GGUF model) and on the device itself.
final class AcceptanceTests: XCTestCase {
    func makeEngine(clock: TestClock, model: LanguageModel) async -> (DestinyEngine, UUID, UUID, UUID, UUID) {
        let engine = DestinyEngine(store: InMemoryStore(), clock: clock)
        await engine.setTestMode(true)
        var avery = Fixtures.person("Avery Synthwood", born: "1998-04-03")
        avery.upcomingEvents = [PlannedEvent(title: "Winter concert rehearsal", date: DayStamp("2026-12-15")!, location: "Community hall")]
        avery.routines = [Routine(title: "Morning run", weekdays: [1, 2, 3, 4, 5, 6, 7], timeOfDay: "7am")]
        let blake = Fixtures.person("Blake Testerly", born: "1997-09-30")
        // 1–3: two consenting synthetic people, best friends, two collections.
        let ca = await engine.register(avery)
        let cb = await engine.register(blake)
        _ = await engine.relate(avery.id, blake.id, as: .bestFriend)
        await engine.setModel(model)
        return (engine, avery.id, blake.id, ca.id, cb.id)
    }

    func testFullLivingDestinyCycle() async throws {
        let clock = Fixtures.clock("2026-12-13")
        let model = ScriptedTestModel()
        let (engine, averyID, _, colA, colB) = await makeEngine(clock: clock, model: model)

        // 19: seven-day Future Vault from Dec 13 → chapters for Dec 15…Dec 20.
        let jobs = await engine.planVault()
        XCTAssertEqual(jobs.count, 12)
        let ran = await engine.runQueue()
        XCTAssertEqual(ran, 12)

        let state = await engine.state
        let a = state.chapters(in: colA), b = state.chapters(in: colB)
        XCTAssertEqual(a.map(\.storyDate.iso), ["2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"])
        XCTAssertEqual(a.map(\.number), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(b.count, 6)

        for ch in a + b {
            // 10: one to five predictions; 11: genres; 12: narrative.
            XCTAssertTrue((1...5).contains(ch.predictionIDs.count), "chapter \(ch.number) has \(ch.predictionIDs.count) predictions")
            XCTAssertNotEqual(ch.primaryGenre, ch.secondaryGenre)
            XCTAssertGreaterThan(ch.wordCount, 300)
            XCTAssertFalse(ch.isRetrospective, "Generated before the story date")
            XCTAssertFalse(ch.horoscopeThemes.isEmpty)
            // 20: never backdated — every prediction was created at the (test) generation time, before its date.
            for pid in ch.predictionIDs {
                let p = try XCTUnwrap(state.prediction(pid))
                XCTAssertLessThan(p.createdAt, ch.storyDate.startDate(in: TimeZone(identifier: "UTC")!))
                XCTAssertTrue(p.isTestData)
                XCTAssertTrue(DestinyArchive.originalMatches(p, in: state.archive))
            }
        }
        // Layers are all represented and fiction is labelled.
        let preds = state.predictions
        XCTAssertTrue(preds.contains { $0.layer == .evidenceForecast && $0.method == .plannedEvent })
        XCTAssertTrue(preds.contains { $0.layer == .horoscope })
        XCTAssertTrue(preds.filter { $0.layer == .unwritten }.allSatisfy { $0.status == .fictional })
        XCTAssertTrue(preds.filter { $0.layer == .evidenceForecast }.allSatisfy { !$0.evidence.isEmpty })

        // 13: continuity — chapter 2's writing prompt contains chapter 1's memory.
        let writingPrompts = model.prompts.filter { $0.0 == .novelWriting }.map(\.1)
        XCTAssertTrue(writingPrompts.contains { $0.contains("Chapter 2,") && $0.contains("SUMMARY-MARKER") })
        XCTAssertFalse(state.collection(colA)!.storySoFar.isEmpty)

        // 14–15: one shared event on Dec 17, told from both perspectives with identical facts.
        let shared = state.sharedEvents.filter { $0.date == DayStamp("2026-12-17")! }
        XCTAssertEqual(shared.count, 1)
        let ev = shared[0]
        let aCh = try XCTUnwrap(state.chapter(collectionID: colA, date: ev.date))
        let bCh = try XCTUnwrap(state.chapter(collectionID: colB, date: ev.date))
        XCTAssertTrue(aCh.sharedEventIDs.contains(ev.id) && bCh.sharedEventIDs.contains(ev.id))
        XCTAssertTrue(aCh.narrative.contains(ev.title) && bCh.narrative.contains(ev.title))
        XCTAssertFalse(state.ripples.isEmpty)

        // 16–17: persistent fictional character created in chapter 2 and kept identical.
        let fictional = state.characters.filter(\.isFictional)
        XCTAssertGreaterThanOrEqual(fictional.count, 2)
        let juniper = try XCTUnwrap(fictional.first { $0.introducedIn?.collectionID == colA })
        XCTAssertEqual(juniper.introducedIn?.storyDate.iso, "2026-12-16")
        let laterChapters = a.filter { $0.storyDate > DayStamp("2026-12-16")! }
        XCTAssertTrue(laterChapters.allSatisfy { $0.characterIDs.contains(juniper.id) })
        XCTAssertGreaterThanOrEqual(juniper.appearances.count, 5)
        XCTAssertEqual(state.character(juniper.id)?.appearance.hairColor, "chestnut curls")
        XCTAssertTrue(state.relationships.contains { $0.involves(juniper.id) && $0.nature == .fictional })

        // Archive integrity.
        guard case .intact = await engine.archiveVerification() else { return XCTFail("archive broken") }

        // 21: Reality Anchor — after the date passes, verify the rehearsal forecast.
        clock.set(DayStamp("2026-12-16")!.startDate(in: TimeZone(identifier: "UTC")!).addingTimeInterval(10 * 3600))
        let awaiting = await engine.predictionsAwaitingVerification()
        let rehearsal = try XCTUnwrap(awaiting.first { $0.method == .plannedEvent && $0.personID == averyID })
        let originalText = rehearsal.text
        await engine.verify(predictionID: rehearsal.id, status: .confirmed, whatHappened: "Rehearsal happened, ran late.")
        await engine.revise(predictionID: rehearsal.id, newText: "Rehearsal moved to 7pm", reason: "user note")
        let after = await engine.state
        XCTAssertEqual(after.prediction(rehearsal.id)?.text, originalText, "Original prediction is never rewritten")
        XCTAssertEqual(after.prediction(rehearsal.id)?.status, .confirmed)
        XCTAssertEqual(after.confirmedEvents.count, 1)
        XCTAssertTrue(DestinyArchive.originalMatches(after.prediction(rehearsal.id)!, in: after.archive))
        let report = await engine.accuracy(includeTestData: true)
        XCTAssertEqual(report.overall.evaluated, 1)
        XCTAssertEqual(report.overall.accuracy, 1)
        XCTAssertGreaterThan(report.excludedFictional, 0)
        let realOnly = await engine.accuracy(includeTestData: false)
        XCTAssertEqual(realOnly.overall.evaluated, 0, "Test data never pollutes real accuracy")

        // 18 & 24: editions and exports.
        let book = try XCTUnwrap(BookDocument.build(state: after, collectionID: colA, volumeNumber: 1))
        XCTAssertEqual(book.title, "Winter Lanterns")
        let epub = BookExporter.epub(book)
        let names = ZipWriter.entryNames(in: epub)
        XCTAssertEqual(names.first, "mimetype")
        XCTAssertTrue(names.contains("OEBPS/content.opf") && names.contains("OEBPS/nav.xhtml") && names.contains("OEBPS/ch6.xhtml"))
        XCTAssertTrue(ZipWriter.entryNames(in: BookExporter.docx(book)).contains("word/document.xml"))
        XCTAssertTrue(BookExporter.markdown(book).contains("Prediction appendix"))
        let confirmed = try XCTUnwrap(BookDocument.build(state: after, collectionID: colA, edition: .confirmedHistory))
        XCTAssertEqual(confirmed.chapters.count, 1)
        let json = try BookExporter.jsonArchive(after)
        XCTAssertNoThrow(try JSONFileStore.decoder.decode(LibraryState.self, from: json))

        // 18: alternative futures never touch the main timeline.
        let alt = try await engine.generateAlternative(chapterID: aCh.id, branchIndex: 0)
        let s2 = await engine.state
        XCTAssertNotEqual(alt.timelineID, TimelineID.main)
        XCTAssertEqual(s2.chapters(in: colA).count, 6)
        XCTAssertEqual(s2.chapter(collectionID: colA, date: aCh.storyDate)?.id, aCh.id)
    }

    func testInterruptedGenerationRecovery() async throws {
        let clock = Fixtures.clock("2026-12-13")
        let model = ScriptedTestModel()
        model.failOnWritingCall = 2 // die after the first section of the first chapter
        let (engine, _, _, colA, _) = await makeEngine(clock: clock, model: model)
        await engine.mutate { $0.settings.vaultBufferDays = 1 } // Dec 13 + 1 → no chapters yet…
        await engine.mutate { $0.settings.vaultBufferDays = 3 } // …Dec 15 & 16
        _ = await engine.planVault()
        _ = await engine.runQueue(maxJobs: 1)
        var s = await engine.state
        let interrupted = try XCTUnwrap(s.jobs.first { $0.state == .interrupted })
        XCTAssertEqual(interrupted.checkpoint.writtenSections.count, 1)
        let predCount = s.predictions.count
        XCTAssertGreaterThan(predCount, 0)

        // Simulate a crash mid-stage, then relaunch recovery.
        await engine.mutate { st in if let i = st.jobs.firstIndex(where: { $0.id == interrupted.id }) { st.jobs[i].state = .writing } }
        let recovered = await engine.recoverInterruptedJobs()
        XCTAssertEqual(recovered, 1)
        _ = await engine.runQueue()
        s = await engine.state
        XCTAssertTrue(s.jobs.allSatisfy { $0.state == .completed })
        XCTAssertEqual(s.chapters(in: colA).count, 2)
        // Predictions were preserved, not duplicated, on resume.
        let firstChapter = try XCTUnwrap(s.chapter(collectionID: colA, date: DayStamp("2026-12-15")!))
        XCTAssertEqual(Set(firstChapter.predictionIDs), Set(interrupted.checkpoint.predictionIDs))
        guard case .intact = await engine.archiveVerification() else { return XCTFail() }
    }

    func testNewVolumeAfterThirtyChaptersAndRetrospectiveMarking() async throws {
        let clock = Fixtures.clock("2026-12-13")
        let (engine, _, _, colA, _) = await makeEngine(clock: clock, model: ScriptedTestModel())
        await engine.mutate { $0.settings.chapterLength = .quick; $0.settings.vaultBufferDays = 30 }
        _ = await engine.planVault()
        _ = await engine.runQueue()
        // Jump forward: Jan 14 is chapter 31. Generated late, so retrospective.
        clock.set(DayStamp("2027-01-15")!.startDate(in: TimeZone(identifier: "UTC")!))
        await engine.mutate { $0.settings.vaultBufferDays = 1 }
        _ = await engine.planVault()
        _ = await engine.runQueue()
        let s = await engine.state
        let chapters = s.chapters(in: colA)
        XCTAssertEqual(chapters.count, 33) // Dec 15 … Jan 16
        let v = s.volumes.filter { $0.collectionID == colA }.sorted { $0.number < $1.number }
        XCTAssertEqual(v.map(\.number), [1, 2])
        XCTAssertEqual(v[1].startDate.iso, "2027-01-14")
        XCTAssertNotNil(v[0].completedAt)
        let jan14 = try XCTUnwrap(s.chapter(collectionID: colA, date: DayStamp("2027-01-14")!))
        XCTAssertEqual(jan14.number, 31)
        XCTAssertEqual(jan14.volumeNumber, 2)
        XCTAssertTrue(jan14.isRetrospective)
        XCTAssertTrue(jan14.predictionIDs.compactMap { s.prediction($0) }.allSatisfy(\.isRetrospective))
        XCTAssertFalse(try XCTUnwrap(s.chapter(collectionID: colA, date: DayStamp("2027-01-16")!)).isRetrospective)
        // Characters survive across volumes.
        XCTAssertTrue(jan14.characterIDs.contains { s.character($0)?.isFictional == true })
    }

    func testNoModelMeansWaitingNotFakeText() async {
        let engine = DestinyEngine(store: InMemoryStore(), clock: Fixtures.clock("2026-12-13"))
        await engine.register(Fixtures.person("Casey Nomodel", born: "1990-01-01"))
        _ = await engine.planVault()
        let ran = await engine.runQueue()
        XCTAssertEqual(ran, 0)
        let s = await engine.state
        XCTAssertTrue(s.chapters.isEmpty)
        XCTAssertTrue(s.jobs.allSatisfy { $0.state == .waitingForModel })
    }

    /// The book keeps writing when a small model cannot produce JSON: plain-line outline, default titles, fiction labelled.
    func testChapterStillWrittenWhenStructuredOutputFails() async throws {
        let engine = DestinyEngine(store: InMemoryStore(), clock: Fixtures.clock("2026-12-13"))
        let col = await engine.register(Fixtures.person("Morgan Plainline", born: "1993-08-08"))
        let model = ScriptedTestModel()
        model.brokenStructuredOutput = true
        await engine.setModel(model)
        await engine.mutate { $0.settings.vaultBufferDays = 2 }
        _ = await engine.planVault()
        let ran = await engine.runQueue(maxJobs: 1)
        XCTAssertEqual(ran, 1)
        let s = await engine.state
        let ch = try XCTUnwrap(s.chapter(collectionID: col.id, date: DayStamp("2026-12-15")!))
        XCTAssertTrue(ch.title.hasPrefix("Chapter"), "Falls back to a plain chapter title")
        XCTAssertTrue((1...5).contains(ch.predictionIDs.count))
        XCTAssertGreaterThan(ch.wordCount, 100)
        let writing = model.prompts.filter { $0.0 == .novelWriting }.map(\.1)
        XCTAssertTrue(writing.first?.contains("A letter with a wax seal arrives") ?? false, "Plain-line beats reach the writer")
        XCTAssertTrue(writing.first?.contains("Once upon a time") ?? false, "Storybook style opens chapter one with a fairy-tale opening")
        XCTAssertTrue(writing.first?.contains("the Kingdom of") ?? false)
    }

    func testBusyModelPausesWithoutFailingAndRefusalRetriesGently() async throws {
        let engine = DestinyEngine(store: InMemoryStore(), clock: Fixtures.clock("2026-12-13"))
        let col = await engine.register(Fixtures.person("Quinn Patience", born: "1988-02-02"))
        let model = ScriptedTestModel()
        model.busyOnce = true
        model.refuseFirstProse = true
        await engine.setModel(model)
        await engine.mutate { $0.settings.vaultBufferDays = 2 }
        _ = await engine.planVault()
        _ = await engine.runQueue(maxJobs: 1)
        var s = await engine.state
        let job = try XCTUnwrap(s.jobs.first { $0.storyDate == DayStamp("2026-12-15")! })
        XCTAssertEqual(job.state, .interrupted, "Busy is temporary, not a failure")
        XCTAssertEqual(job.attempts, 0)
        _ = await engine.runQueue(maxJobs: 1)
        s = await engine.state
        XCTAssertNotNil(s.chapter(collectionID: col.id, date: DayStamp("2026-12-15")!), "Refused prose is retried with a gentler prompt")
        XCTAssertTrue(s.jobs.first { $0.storyDate == DayStamp("2026-12-15")! }!.log.contains { $0.contains("gentler") })
    }

    func testOldSettingsStillDecodeAndBeginToday() async throws {
        let old = #"{"vaultBufferDays": 3, "chapterLength": "Quick (300–500 words)", "readerTheme": "no-such-theme"}"#
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.vaultBufferDays, 3)
        XCTAssertEqual(decoded.chapterLength, .quick)
        XCTAssertEqual(decoded.storyStyle, .storybook)
        XCTAssertEqual(decoded.readerTheme, AppSettings().readerTheme)

        let engine = DestinyEngine(store: InMemoryStore(), clock: Fixtures.clock("2026-12-01"))
        let col = await engine.register(Fixtures.person("Rowan Early", born: "1995-03-03"))
        await engine.beginToday(collectionID: col.id)
        let start = await engine.state.collection(col.id)?.startDate
        XCTAssertEqual(start, DayStamp("2026-12-01"))
    }

    func testConsentAndAgeGateRomance() async {
        let clock = Fixtures.clock("2026-12-13")
        let engine = DestinyEngine(store: InMemoryStore(), clock: clock)
        var teen = Fixtures.person("Riley Youngtest", born: "2012-05-05", romance: true)
        teen.consent.consentConfirmed = true
        XCTAssertFalse(teen.romanceAllowed(on: DayStamp("2026-12-15")!))
        let unconsented = Fixtures.person("Pat Noconsent", born: "1990-01-01")
        var p = unconsented; p.consent.consentConfirmed = false
        await engine.register(p)
        await engine.setModel(ScriptedTestModel())
        let planned = await engine.planVault()
        XCTAssertTrue(planned.isEmpty, "No books without confirmed consent")
    }

    func testPersistenceRoundTrip() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zmf-\(UUID().uuidString).json")
        let store = JSONFileStore(url: url)
        let clock = Fixtures.clock("2026-12-13")
        do {
            let engine = DestinyEngine(store: store, clock: clock)
            await engine.register(Fixtures.person("Morgan Persist", born: "1991-02-02"))
            await engine.setModel(ScriptedTestModel())
            await engine.mutate { $0.settings.vaultBufferDays = 2 }
            _ = await engine.planVault()
            _ = await engine.runQueue()
        }
        let reopened = DestinyEngine(store: store, clock: clock)
        let s = await reopened.state
        XCTAssertEqual(s.chapters.count, 1)
        guard case .intact = DestinyArchive.verify(s.archive) else { return XCTFail() }
        try? FileManager.default.removeItem(at: url)
    }
}
