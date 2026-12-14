import Foundation

public enum EngineEvent: Sendable {
    case chapterPublished(chapterID: UUID, personName: String, title: String, storyDate: DayStamp)
    case volumeCompleted(collectionID: UUID, volumeNumber: Int, title: String)
    case vaultLow(collectionID: UUID, personName: String, daysReady: Int)
    case upcomingNotGenerated(collectionID: UUID, personName: String, storyDate: DayStamp)
    case jobChanged(jobID: UUID, state: JobState, note: String)
    case tokens(jobID: UUID, text: String)
    /// The storyteller starts a new part of a chapter (the live storybook turns to a fresh passage).
    case sectionStarted(jobID: UUID, index: Int, count: Int)
    case verificationReady(count: Int)
    case jobFailed(jobID: UUID, error: String)
}

public enum EngineError: Error, LocalizedError, Sendable {
    case noModel, missingRecord(String), consentRequired(String), structuredOutputFailed(DestinyAgent)
    public var errorDescription: String? {
        switch self {
        case .noModel: return "No local AI model is installed or loaded."
        case .missingRecord(let s): return "Missing record: \(s)"
        case .consentRequired(let s): return "Consent has not been confirmed for \(s)."
        case .structuredOutputFailed(let a): return "\(a.rawValue) could not produce a valid structured reply."
        }
    }
}

/// J.A.R.V.I.S. Destiny Intelligence — the Chief Destiny Coordinator.
/// Owns the library, the persistent queue and the 22-step production cycle.
public actor DestinyEngine {
    public private(set) var state: LibraryState
    private let store: LibraryStore
    public let clock: DestinyClock
    private var model: LanguageModel?
    private var onChange: (@Sendable (LibraryState) -> Void)?
    private var onEvent: (@Sendable (EngineEvent) -> Void)?
    private var shouldPause: (@Sendable () -> Bool)?
    public private(set) var isRunning = false
    private var cancelRequested = false
    /// Marks everything produced as test data (synthetic acceptance runs).
    public var testMode = false

    public init(store: LibraryStore, clock: DestinyClock = SystemClock()) {
        self.store = store
        self.clock = clock
        self.state = ((try? store.load()) ?? nil) ?? LibraryState()
    }

    // MARK: wiring

    public func setModel(_ m: LanguageModel?) { model = m; if m != nil { releaseWaitingJobs() } }
    public var hasModel: Bool { model != nil }
    public var modelName: String { model?.displayName ?? "none" }
    public func setObservers(onChange: (@Sendable (LibraryState) -> Void)?, onEvent: (@Sendable (EngineEvent) -> Void)?) {
        self.onChange = onChange; self.onEvent = onEvent
    }
    public func setPauseCondition(_ f: (@Sendable () -> Bool)?) { shouldPause = f }
    public func setTestMode(_ on: Bool) { testMode = on }
    public func requestCancel() { cancelRequested = true }

    public func mutate(_ f: (inout LibraryState) -> Void) {
        f(&state)
        persist()
    }

    private func persist() {
        try? store.save(state)
        onChange?(state)
    }

    private func emit(_ e: EngineEvent) { onEvent?(e) }

    // MARK: people & relationships

    @discardableResult
    public func register(_ person: Person, seriesTitle: String? = nil, startDate: DayStamp? = nil) -> BookCollection {
        var p = person
        p.updatedAt = clock.now()
        state.upsert(p)
        var ch = state.character(forPerson: p.id) ?? CharacterRecord(kind: .registeredPerson, personID: p.id, name: p.fullName)
        Self.mirror(p, into: &ch)
        state.upsert(ch)
        let col: BookCollection
        if let existing = state.collections(forPerson: p.id).first {
            col = existing
        } else {
            col = BookCollection(protagonistPersonID: p.id, seriesTitle: seriesTitle ?? "The Chronicles of \(p.firstName)",
                                 startDate: startDate ?? state.settings.defaultStoryStart)
            state.collections.append(col)
        }
        persist()
        return col
    }

    static func mirror(_ p: Person, into ch: inout CharacterRecord) {
        ch.name = p.fullName
        ch.appearance = p.appearance
        ch.personality = p.personality
        ch.interests = p.interests
        ch.career = p.career
        ch.education = p.education
        ch.hobbies = p.hobbies
        ch.narrativeRole = "Protagonist of their own series"
        ch.approximateAge = p.age(on: DayStamp(date: Date()))
    }

    /// Updates a profile without touching any previously written books.
    public func updatePerson(_ p: Person) {
        var np = p
        np.updatedAt = clock.now()
        state.upsert(np)
        if var ch = state.character(forPerson: p.id) { Self.mirror(np, into: &ch); state.upsert(ch) }
        persist()
    }

    /// Deletes a profile and everything generated for it. Archive payloads are redacted; the hash chain stays verifiable.
    public func deletePerson(_ id: UUID) {
        let colIDs = Set(state.collections(forPerson: id).map(\.id))
        let charID = state.character(forPerson: id)?.id
        let predIDs = Set(state.predictions.filter { $0.personID == id }.map(\.id))
        let chapterIDs = Set(state.chapters.filter { colIDs.contains($0.collectionID) }.map(\.id))
        state.people.removeAll { $0.id == id }
        state.characters.removeAll { $0.personID == id }
        if let c = charID {
            state.relationships.removeAll { $0.involves(c) }
            for i in state.sharedEvents.indices { state.sharedEvents[i].attendeeCharacterIDs.removeAll { $0 == c } }
        }
        state.collections.removeAll { colIDs.contains($0.id) }
        state.volumes.removeAll { colIDs.contains($0.collectionID) }
        state.chapters.removeAll { colIDs.contains($0.collectionID) }
        state.jobs.removeAll { colIDs.contains($0.collectionID) }
        state.arcs.removeAll { colIDs.contains($0.collectionID) }
        state.predictions.removeAll { $0.personID == id }
        state.confirmedEvents.removeAll { $0.personID == id }
        state.bookmarks.removeAll { chapterIDs.contains($0.chapterID) }
        for i in state.archive.indices where predIDs.contains(state.archive[i].subjectID) || chapterIDs.contains(state.archive[i].subjectID) {
            state.archive[i].payload = "[redacted after profile deletion]"
            state.archive[i].redacted = true
        }
        persist()
    }

    public func deleteCollection(_ id: UUID) {
        let chapterIDs = Set(state.chapters.filter { $0.collectionID == id }.map(\.id))
        state.collections.removeAll { $0.id == id }
        state.chapters.removeAll { $0.collectionID == id }
        state.volumes.removeAll { $0.collectionID == id }
        state.jobs.removeAll { $0.collectionID == id }
        state.arcs.removeAll { $0.collectionID == id }
        state.bookmarks.removeAll { chapterIDs.contains($0.chapterID) }
        persist()
    }

    @discardableResult
    public func relate(_ a: UUID, _ b: UUID, as type: RelationType, nature: RelationNature = .documented, note: String = "") -> Relationship? {
        guard let ca = state.character(forPerson: a) ?? state.character(a), let cb = state.character(forPerson: b) ?? state.character(b) else { return nil }
        if let existing = state.relationships.first(where: { $0.involves(ca.id) && $0.involves(cb.id) && $0.type == type }) { return existing }
        let r = Relationship(from: ca.id, to: cb.id, type: type, nature: nature, since: nil, note: note)
        state.relationships.append(r)
        persist()
        return r
    }

    public func setPaused(_ collectionID: UUID, _ paused: Bool) {
        mutate { s in if let i = s.collections.firstIndex(where: { $0.id == collectionID }) { s.collections[i].isPaused = paused } }
    }

    // MARK: Future Vault

    public struct VaultStatus: Sendable, Hashable {
        public var collectionID: UUID
        public var personName: String
        public var daysReady: Int
        public var nextMissing: DayStamp?
        public var pendingJobs: Int
    }

    func today(for person: Person) -> DayStamp { DayStamp(date: clock.now(), timeZone: person.timeZone) }

    public func vaultStatus() -> [VaultStatus] {
        state.collections.compactMap { c in
            guard let p = state.person(c.protagonistPersonID) else { return nil }
            var d = max(today(for: p), c.startDate)
            var n = 0
            while state.chapter(collectionID: c.id, date: d) != nil { n += 1; d = d.adding(days: 1) }
            return VaultStatus(collectionID: c.id, personName: p.fullName, daysReady: n, nextMissing: d,
                               pendingJobs: state.jobs.filter { $0.collectionID == c.id && !$0.state.isTerminal }.count)
        }
    }

    /// Step 1 of the cycle for every active person: find each date that needs a chapter, up to the vault horizon.
    @discardableResult
    public func planVault(maxNewPerCollection: Int = 60) -> [GenerationJob] {
        var created: [GenerationJob] = []
        let now = clock.now()
        for c in state.collections where !c.isPaused {
            guard let p = state.person(c.protagonistPersonID), p.consent.consentConfirmed else { continue }
            let horizon = today(for: p).adding(days: state.settings.vaultBufferDays)
            var d = c.startDate
            var made = 0
            while d <= horizon && made < maxNewPerCollection {
                let hasChapter = state.chapter(collectionID: c.id, date: d) != nil
                let hasJob = state.jobs.contains { $0.collectionID == c.id && $0.storyDate == d && $0.state != .completed }
                if !hasChapter && !hasJob {
                    let target = d.adding(days: -1).startDate(in: p.timeZone).addingTimeInterval(Double(state.settings.generationHour) * 3600)
                    var job = GenerationJob(collectionID: c.id, storyDate: d, createdAt: now, targetStart: target)
                    job.state = model == nil ? .waitingForModel : .scheduled
                    job.log.append("\(now.iso8601) scheduled by Future Vault")
                    state.jobs.append(job)
                    created.append(job)
                    made += 1
                }
                d = d.adding(days: 1)
            }
        }
        // Drop completed job records older than 60 days to keep the queue lean.
        state.jobs.removeAll { $0.state == .completed && now.timeIntervalSince($0.updatedAt) > 60 * 86400 }
        persist()
        for v in vaultStatus() where v.daysReady < min(2, state.settings.vaultBufferDays) {
            emit(.vaultLow(collectionID: v.collectionID, personName: v.personName, daysReady: v.daysReady))
        }
        for j in state.jobs where !j.state.isTerminal && j.targetStart < now {
            if let c = state.collection(j.collectionID), let p = state.person(c.protagonistPersonID), j.storyDate >= today(for: p) {
                emit(.upcomingNotGenerated(collectionID: c.id, personName: p.fullName, storyDate: j.storyDate))
            }
        }
        return created
    }

    /// Crash/termination recovery: jobs caught mid-stage resume from their checkpoint.
    @discardableResult
    public func recoverInterruptedJobs() -> Int {
        var n = 0
        for i in state.jobs.indices where state.jobs[i].state.isActive {
            state.jobs[i].log.append("\(clock.now().iso8601) recovered after interruption at stage \(state.jobs[i].state.rawValue)")
            state.jobs[i].state = .interrupted
            n += 1
        }
        if n > 0 { persist() }
        return n
    }

    private func releaseWaitingJobs() {
        var changed = false
        for i in state.jobs.indices where state.jobs[i].state == .waitingForModel { state.jobs[i].state = .scheduled; changed = true }
        if changed { persist() }
    }

    public func retry(jobID: UUID) {
        mutate { s in if let i = s.jobs.firstIndex(where: { $0.id == jobID }) { s.jobs[i].state = .scheduled; s.jobs[i].lastError = nil } }
    }

    var runnableJobs: [GenerationJob] {
        state.jobs.filter { [.scheduled, .interrupted, .waitingForModel].contains($0.state) }
            .filter { j in !(state.collection(j.collectionID)?.isPaused ?? true) }
            .sorted { ($0.storyDate, $0.createdAt) < ($1.storyDate, $1.createdAt) }
    }

    /// Runs the queue sequentially (one model, one job at a time) to bound memory use.
    @discardableResult
    public func runQueue(maxJobs: Int = .max, until deadline: Date? = nil) async -> Int {
        guard !isRunning else { return 0 }
        isRunning = true
        cancelRequested = false
        defer { isRunning = false }
        var done = 0
        while done < maxJobs, let job = runnableJobs.first {
            if cancelRequested || Task.isCancelled { break }
            if let dl = deadline, clock.now() >= dl { break }
            if shouldPause?() == true { break }
            guard model != nil else {
                mutate { s in for i in s.jobs.indices where [.scheduled, .interrupted].contains(s.jobs[i].state) { s.jobs[i].state = .waitingForModel } }
                break
            }
            do {
                try await planSharedEventsIfNeeded(for: job.storyDate)
                try await run(job.id)
                done += 1
            } catch {
                let cancelled = Self.isCancellation(error)
                if Self.isTransient(error) {
                    setJob(job.id) { j in
                        j.state = .interrupted
                        j.lastError = error.localizedDescription
                        j.log.append("\(self.clock.now().iso8601) paused: \(error.localizedDescription)")
                    }
                    break
                }
                setJob(job.id) { j in
                    j.attempts += 1
                    j.lastError = error.localizedDescription
                    j.state = cancelled ? .interrupted : (j.attempts >= 3 ? .failed : .interrupted)
                    j.log.append("\(self.clock.now().iso8601) \(cancelled ? "cancelled" : "error"): \(error.localizedDescription)")
                }
                if !cancelled { emit(.jobFailed(jobID: job.id, error: error.localizedDescription)) }
                if cancelled { break }
            }
        }
        let awaiting = predictionsAwaitingVerification().count
        if awaiting > 0 { emit(.verificationReady(count: awaiting)) }
        return done
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let e = error as? LanguageModelError, case .cancelled = e { return true }
        return false
    }

    private func setJob(_ id: UUID, _ f: (inout GenerationJob) -> Void) {
        guard let i = state.jobs.firstIndex(where: { $0.id == id }) else { return }
        f(&state.jobs[i])
        state.jobs[i].updatedAt = clock.now()
        persist()
        emit(.jobChanged(jobID: id, state: state.jobs[i].state, note: state.jobs[i].log.last ?? ""))
    }

    private func advance(_ id: UUID, to s: JobState, _ note: String) {
        setJob(id) { j in j.state = s; j.log.append("\(self.clock.now().iso8601) \(s.rawValue): \(note)") }
    }

    // MARK: model helpers

    private func ask(_ agent: DestinyAgent, _ prompt: String, maxTokens: Int, temperature: Double = 0.8, json: Bool = false, jobID: UUID? = nil,
                     system: String? = nil) async throws -> String {
        guard let m = model else { throw EngineError.noModel }
        let req = GenerationRequest(agent: agent, system: system ?? agent.systemPrompt, prompt: prompt, maxTokens: maxTokens, temperature: temperature, expectsJSON: json)
        let handler = onEvent
        // Only story prose is streamed to the live storybook; planning JSON stays behind the scenes.
        let streams = !json && [.novelWriting, .dialogue, .alternativeFuture].contains(agent)
        let out = try await m.generate(req) { tok in if streams, let id = jobID { handler?(.tokens(jobID: id, text: tok)) } }
        try Task.checkCancellation()
        return TextTools.cleanModelOutput(out)
    }

    private func askJSON<T: Decodable>(_ type: T.Type, _ agent: DestinyAgent, _ prompt: String, maxTokens: Int, jobID: UUID?) async throws -> T? {
        for attempt in 0..<2 {
            let text = try await ask(agent, attempt == 0 ? prompt : prompt + "\nIMPORTANT: reply with one valid JSON object and nothing else.",
                                     maxTokens: maxTokens, temperature: attempt == 0 ? 0.7 : 0.3, json: true, jobID: jobID)
            if let v = JSONExtraction.decode(T.self, from: text) { return v }
            if let id = jobID {
                let snippet = String(text.prefix(240)).replacingOccurrences(of: "\n", with: " ")
                setJob(id) { j in j.log.append("\(self.clock.now().iso8601) note: \(agent.rawValue) reply \(attempt + 1) was not usable JSON: \(snippet)") }
            }
        }
        return nil
    }

    /// Runs an optional pipeline step. A failure is noted in the job log and the chapter carries on;
    /// cancellation and temporary "busy" errors still propagate so the job can pause and resume.
    private func soft<T>(_ what: String, jobID: UUID?, _ body: () async throws -> T?) async throws -> T? {
        do { return try await body() } catch {
            if Self.isCancellation(error) || Self.isTransient(error) { throw error }
            if let id = jobID { setJob(id) { j in j.log.append("\(self.clock.now().iso8601) note: \(what) skipped — \(error.localizedDescription)") } }
            return nil
        }
    }

    static func isTransient(_ error: Error) -> Bool {
        (error as? LanguageModelError)?.isTransient ?? false
    }

    /// Failed chapters get a fresh set of attempts (e.g. after the user installs a model or taps Generate).
    @discardableResult
    public func retryFailedJobs(olderThan seconds: TimeInterval = 0) -> Int {
        var n = 0
        let now = clock.now()
        for i in state.jobs.indices where state.jobs[i].state == .failed && now.timeIntervalSince(state.jobs[i].updatedAt) >= seconds {
            state.jobs[i].state = model == nil ? .waitingForModel : .scheduled
            state.jobs[i].attempts = 0
            state.jobs[i].log.append("\(now.iso8601) retrying with fresh attempts")
            n += 1
        }
        if n > 0 { persist() }
        return n
    }

    /// Lets a series begin today instead of its configured start date, as long as nothing has been written yet.
    public func beginToday(collectionID: UUID) {
        guard let i = state.collections.firstIndex(where: { $0.id == collectionID }),
              let p = state.person(state.collections[i].protagonistPersonID),
              state.chapters(in: collectionID).isEmpty else { return }
        state.collections[i].startDate = today(for: p)
        state.jobs.removeAll { $0.collectionID == collectionID && !$0.state.isActive }
        persist()
    }

    // MARK: DestinySync — shared events are planned before any perspective is written

    func planSharedEventsIfNeeded(for day: DayStamp) async throws {
        guard !state.syncedDates.contains(day) else { return }
        let active = state.collections.filter { !$0.isPaused && $0.startDate <= day }
        let protagonists: [(BookCollection, Person, CharacterRecord)] = active.compactMap { c in
            guard let p = state.person(c.protagonistPersonID), p.consent.consentConfirmed, p.consent.allowCrossoverAppearances,
                  let ch = state.character(forPerson: p.id) else { return nil }
            return (c, p, ch)
        }
        var used = Set<UUID>()
        for i in protagonists.indices {
            for j in protagonists.indices where j > i {
                let (ca, pa, cha) = protagonists[i], (cb, pb, chb) = protagonists[j]
                if used.contains(cha.id) || used.contains(chb.id) { continue }
                if state.sharedEvents.contains(where: { $0.date == day && $0.attendeeCharacterIDs.contains(cha.id) && $0.attendeeCharacterIDs.contains(chb.id) }) { continue }
                let rel = state.relationships.first { $0.involves(cha.id) && $0.involves(chb.id) && $0.nature == .documented }
                let commonPlan = pa.upcomingEvents.first { e in e.covers(day) && pb.upcomingEvents.contains { $0.covers(day) && ($0.title.lowercased() == e.title.lowercased() || (!e.sourceReference.isEmpty && $0.sourceReference == e.sourceReference)) } }
                var reason: String?
                if let rel {
                    let firstCommon = max(ca.startDate, cb.startDate)
                    var rng = SeededRandom(string: "sync|\(day.iso)|\(cha.id)|\(chb.id)")
                    if commonPlan != nil { reason = rel.type.rawValue.lowercased() }
                    else if firstCommon.days(to: day) == 2 || (firstCommon.days(to: day) > 2 && rng.unit() < 0.22) { reason = rel.type.rawValue.lowercased() }
                } else if let plan = commonPlan, plan.isPublic {
                    reason = "have not met; both plan to attend the same public event (hypothetical encounter only)"
                }
                guard let why = reason else { continue }

                // Ripple: a fictional character from either book may join.
                var attendees = [cha, chb]
                if let arc = state.arcs.first(where: { ($0.collectionID == ca.id || $0.collectionID == cb.id) && $0.isActive && $0.kind != .romance }),
                   let guest = arc.characterIDs.compactMap({ state.character($0) }).first(where: { $0.isFictional }) {
                    attendees.append(guest)
                }
                guard let reply = try await askJSON(SharedEventReply.self, .sharedUniverse,
                                                    Prompts.sharedEvent(day: day, attendees: attendees, relation: why, basedOn: commonPlan, season: ForecastEngine.season(of: day)),
                                                    maxTokens: 320, jobID: nil) else { continue }
                var ev = SharedEvent(date: day, title: reply.title, location: reply.location, attendeeCharacterIDs: attendees.map(\.id),
                                     premise: reply.premise, outcome: reply.outcome, dialogueBeats: Array((reply.beats ?? []).prefix(3)), createdAt: clock.now())
                ev.basedOnRealPlanID = commonPlan?.id
                state.sharedEvents.append(ev)
                used.insert(cha.id); used.insert(chb.id)
                if attendees.count > 2, let guest = attendees.last {
                    let origin = state.arcs.first { $0.characterIDs.contains(guest.id) }?.collectionID ?? ca.id
                    let affected = [ca.id, cb.id].filter { $0 != origin }
                    state.ripples.append(RippleLink(date: day, originCollectionID: origin, affectedCollectionIDs: affected, characterID: guest.id,
                                                    sharedEventID: ev.id, note: "\(guest.name) crosses into another book at “\(ev.title)”."))
                }
                state.ripples.append(RippleLink(date: day, originCollectionID: ca.id, affectedCollectionIDs: [cb.id], sharedEventID: ev.id,
                                                note: "Shared scene “\(ev.title)” appears in both books."))
            }
        }
        state.syncedDates.append(day)
        persist()
    }

    // MARK: the production cycle

    func run(_ jobID: UUID) async throws {
        guard let job = state.jobs.first(where: { $0.id == jobID }) else { throw EngineError.missingRecord("job") }
        guard let col = state.collection(job.collectionID) else { throw EngineError.missingRecord("collection") }
        guard let person = state.person(col.protagonistPersonID), let me = state.character(forPerson: person.id) else { throw EngineError.missingRecord("person") }
        guard person.consent.consentConfirmed else { throw EngineError.consentRequired(person.fullName) }
        let day = job.storyDate
        let now = clock.now()
        let retrospective = now >= day.startDate(in: person.timeZone)
        let modelName = model?.displayName ?? "none"
        let chapterNumber = col.chapterNumber(for: day)
        var cp = job.checkpoint
        let storybookContext: Prompts.StorybookContext? = state.settings.storyStyle == .storybook
            ? Prompts.StorybookContext(realm: Storybook.realm(for: col.id),
                                       heroTitle: "\(person.firstName) \(Storybook.epithet(for: ChartCalculator.natal(for: person).sunSign))")
            : nil

        // 2–6: profile, previous chapters, relationships, confirmed history, sources.
        advance(jobID, to: .researching, "loading memory for \(person.fullName), \(day.iso)")
        let previous = state.chapters(in: col.id).filter { $0.storyDate < day }
        let lastChapter = previous.last
        let natal = ChartCalculator.natal(for: person)
        // 7: astronomy & horoscope themes.
        let sky = HoroscopeEngine.snapshot(for: day, natal: natal, birth: person.birthDate)
        let themes = cp.horoscopeThemes.isEmpty ? HoroscopeEngine.storyThemes(sky, natal: natal) : cp.horoscopeThemes
        cp.horoscopeThemes = themes

        // 8–10: plans, forecasts, alternatives.
        advance(jobID, to: .forecasting, "\(themes.count) themes; gathering evidence")
        let allCandidates = ForecastEngine.candidates(for: person, on: day, state: state, sky: sky, themes: themes)
        let verified = allCandidates.filter { ForecastEngine.referencesResolve($0, person: person, state: state) }
        let factual = Array(verified.filter { $0.layer == .evidenceForecast }.prefix(3))
        let astro = Array(verified.filter { $0.layer == .horoscope }.prefix(1))

        // 11: genre.
        let romanceOK = person.romanceAllowed(on: day)
        let mySharedEvents = state.sharedEvents.filter { $0.date == day && $0.timelineID == TimelineID.main && $0.attendeeCharacterIDs.contains(me.id) }
        let activeRomance = state.arcs.first { $0.collectionID == col.id && $0.kind == .romance && $0.isActive }
        let genres: (Genre, Genre)
        if cp.genres.count == 2 { genres = (cp.genres[0], cp.genres[1]) } else {
            let ctx = GenreEngine.Context(day: day, romanceAllowed: romanceOK, age: person.age(on: day), interests: person.interests + person.hobbies,
                                          themes: themes, hasTravel: person.upcomingEvents.contains { $0.covers(day) && $0.isTravel },
                                          previousPrimary: lastChapter?.primaryGenre, hasSharedEvent: !mySharedEvents.isEmpty,
                                          hasActiveRomanceArc: activeRomance != nil,
                                          familyEvent: factual.contains { $0.category == .familyGatherings || $0.category == .family },
                                          seed: "\(col.id)|\(day.iso)",
                                          baseWeights: Dictionary(uniqueKeysWithValues: state.settings.genreWeights.compactMap { k, v in Genre.Family(rawValue: k).map { ($0, v) } }))
            genres = GenreEngine.select(ctx)
            cp.genres = [genres.0, genres.1]
        }

        advance(jobID, to: .planning, "genre \(genres.0.rawValue) / \(genres.1.rawValue)")
        // 12–13: cast & new fictional characters (Romance / Friendship / Character Creation agents).
        let arcDirectives = try await developArcs(col: col, person: person, me: me, day: day, chapterNumber: chapterNumber, romanceOK: romanceOK, jobID: jobID)
        var cast: [CharacterRecord] = [state.character(me.id) ?? me]
        let documented = state.relationships(of: me.id).filter { $0.nature == .documented }
            .sorted { ($0.type == .bestFriend ? 0 : 1) < ($1.type == .bestFriend ? 0 : 1) }
        for r in documented.prefix(3) { if let c = state.character(r.other(than: me.id)) { cast.append(c) } }
        for arc in state.arcs where arc.collectionID == col.id && arc.isActive {
            for cid in arc.characterIDs where !cast.contains(where: { $0.id == cid }) { if let c = state.character(cid) { cast.append(c) } }
        }
        // 14: shared events (already planned by DestinySync).
        for ev in mySharedEvents { for cid in ev.attendeeCharacterIDs where !cast.contains(where: { $0.id == cid }) { if let c = state.character(cid) { cast.append(c) } } }
        let shared = mySharedEvents.first

        // 9 + 15: phrase forecasts and outline (Forecasting + Outline agents).
        var outlineBeats = cp.outlineBeats
        var fiction: [OutlineReply.FictionalScenario] = []
        var alternatives: [String] = []
        if cp.predictionIDs.isEmpty {
            var phrased: [String: String] = [:]
            if !factual.isEmpty, let reply = try await soft("forecast phrasing", jobID: jobID, {
                try await askJSON(PhrasedForecasts.self, .forecasting, Prompts.phraseForecasts(person: person, day: day, items: factual), maxTokens: 300, jobID: jobID)
            }) {
                for it in reply.items where !it.text.isEmpty { phrased[it.key] = it.text }
            }
            let wantFiction = max(1, min(2, 5 - factual.count - astro.count))
            let outlinePrompt = Prompts.outline(person: person, day: day, chapterNumber: chapterNumber, genres: genres, themes: themes,
                                                storySoFar: col.storySoFar, previous: lastChapter?.summary ?? "", cast: cast, forecasts: factual,
                                                shared: shared, arcs: arcDirectives, retrospective: retrospective, wantFiction: wantFiction,
                                                storybook: storybookContext)
            let outline = try await soft("structured outline", jobID: jobID) {
                try await askJSON(OutlineReply.self, .chapterOutline, outlinePrompt, maxTokens: 700, jobID: jobID)
            }
            if let outline, !outline.beats.isEmpty {
                outlineBeats = Array(outline.beats.prefix(6))
                fiction = Array((outline.fictionalScenarios ?? []).filter { !$0.text.isEmpty }.prefix(wantFiction))
                alternatives = Array((outline.alternativeOutcomes ?? []).prefix(3))
            } else {
                // Small models sometimes cannot hold a JSON shape: ask the same model for plain lines instead.
                let plain = try await soft("plain outline", jobID: jobID) { () async throws -> String? in
                    try await ask(.chapterOutline, Prompts.plainOutline(person: person, day: day, chapterNumber: chapterNumber, genres: genres,
                                                                        storySoFar: col.storySoFar, cast: cast, forecasts: factual, shared: shared),
                                  maxTokens: 260, temperature: 0.7, jobID: jobID)
                }
                outlineBeats = Prompts.parseLines(plain ?? "").prefix(6).map { $0 }
                if outlineBeats.isEmpty {
                    // Last resort: the day's recorded anchors become the beats. The prose is still written by the model.
                    outlineBeats = Prompts.anchorBeats(person: person, forecasts: factual, shared: shared, arcs: arcDirectives, themes: themes)
                    setJob(jobID) { j in j.log.append("\(self.clock.now().iso8601) note: outline built from the day's anchors") }
                }
            }

            // Register 1–5 predictions and timestamp them now (19). Never backdated.
            var preds: [Prediction] = []
            for c in factual + astro {
                var p = Prediction(personID: person.id, createdAt: now, expectedDate: day, category: c.category, text: phrased[c.key] ?? c.baseText,
                                   layer: c.layer, method: c.method, evidence: c.evidence, assumptions: c.assumptions, uncertainty: c.uncertainty,
                                   probability: c.probability, probabilityBasis: c.probabilityBasis, alternatives: c.alternatives,
                                   verificationCriteria: c.verificationCriteria, isRetrospective: retrospective, isTestData: testMode || person.isSynthetic, modelName: modelName)
                if let plan = c.relatedPlanID, let e = person.upcomingEvents.first(where: { $0.id == plan }), let end = e.endDate { p.rangeStart = e.date; p.rangeEnd = end }
                preds.append(p)
            }
            for f in fiction where preds.count < 5 {
                preds.append(Prediction(personID: person.id, createdAt: now, expectedDate: day, category: PredictionCategory(rawValue: f.category ?? "") ?? PredictionCategory.infer(from: f.text),
                                        text: f.text, layer: .unwritten, method: .narrativeInvention, evidence: [], assumptions: ["Invented for the novel."],
                                        uncertainty: "Fictional scenario.", alternatives: alternatives, verificationCriteria: "Not evaluated (fiction).",
                                        isRetrospective: retrospective, isTestData: testMode || person.isSynthetic, modelName: modelName))
            }
            if preds.isEmpty, let beat = outlineBeats.first {
                // Every chapter carries at least one labelled scenario; with no evidence it is openly fiction.
                preds.append(Prediction(personID: person.id, createdAt: now, expectedDate: day, category: PredictionCategory.infer(from: beat),
                                        text: beat, layer: .unwritten, method: .narrativeInvention, evidence: [], assumptions: ["Invented for the novel."],
                                        uncertainty: "Fictional scenario.", alternatives: alternatives, verificationCriteria: "Not evaluated (fiction).",
                                        isRetrospective: retrospective, isTestData: testMode || person.isSynthetic, modelName: modelName))
            }
            if preds.isEmpty { throw EngineError.structuredOutputFailed(.forecasting) }
            for p in preds {
                state.upsert(p)
                _ = DestinyArchive.append(.predictionCreated, subject: p.id, payload: p.canonicalContent, expectedDate: p.expectedDate, model: modelName, at: now, to: &state.archive)
            }
            cp.predictionIDs = preds.map(\.id)
            cp.outlineBeats = outlineBeats
            cp.characterIDs = cast.map(\.id)
            cp.sharedEventIDs = mySharedEvents.map(\.id)
            cp.alternativeTimelineIDs = alternatives.indices.map { TimelineID.alternative(job.id, ["B", "C", "D"][$0]) }
            cp.alternativeOutcomes = alternatives
            setJob(jobID) { $0.checkpoint = cp }
        } else {
            alternatives = cp.alternativeOutcomes
        }
        let predictions = cp.predictionIDs.compactMap { state.prediction($0) }

        // 16: write in sections with a persistent running summary.
        advance(jobID, to: .writing, "\(predictions.count) predictions; \(cast.count) characters")
        let length = state.settings.chapterLength
        let sections = length.sectionCount
        let beatsPer = max(1, Int((Double(outlineBeats.count) / Double(sections)).rounded(.up)))
        let weave = predictions.map { "[\($0.layer.shortName)] \($0.text)" }
        let writer = state.settings.storyStyle.writerPrompt
        while cp.writtenSections.count < sections {
            let i = cp.writtenSections.count
            let beats = Array(outlineBeats.dropFirst(i * beatsPer).prefix(beatsPer))
            let sectionBeats = beats.isEmpty ? Array(outlineBeats.suffix(1)) : beats
            let prompt = Prompts.section(person: person, day: day, chapterNumber: chapterNumber, sectionIndex: i, sectionCount: sections,
                                         words: length.wordsPerSection, genres: genres, storySoFar: col.storySoFar, previous: lastChapter?.summary ?? "",
                                         cast: cast, beats: sectionBeats, weave: weave, shared: shared, themes: themes,
                                         soFarInChapter: cp.runningSummary, romanceAllowed: romanceOK, storybook: storybookContext)
            let budget = Int(Double(length.wordsPerSection) * 1.6) + 64
            emit(.sectionStarted(jobID: jobID, index: i, count: sections))
            var text = ""
            do {
                text = try await ask(.novelWriting, prompt, maxTokens: budget, temperature: 0.85, jobID: jobID, system: writer)
            } catch {
                if Self.isCancellation(error) || Self.isTransient(error) { throw error }
                setJob(jobID) { j in j.log.append("\(self.clock.now().iso8601) note: part \(i + 1) retried with a gentler, shorter prompt — \(error.localizedDescription)") }
            }
            if TextTools.wordCount(text) <= 20 {
                emit(.sectionStarted(jobID: jobID, index: i, count: sections))
                let gentle = Prompts.gentleSection(person: person, day: day, chapterNumber: chapterNumber, sectionIndex: i, words: length.wordsPerSection,
                                                   beats: sectionBeats, soFarInChapter: cp.runningSummary, storybook: storybookContext)
                text = try await ask(.novelWriting, gentle, maxTokens: budget, temperature: 0.8, jobID: jobID, system: writer)
            }
            guard TextTools.wordCount(text) > 20 else { throw LanguageModelError.generationFailed("part \(i + 1) came back empty") }
            cp.writtenSections.append(text)
            cp.runningSummary = TextTools.truncate(cp.writtenSections.joined(separator: " ").components(separatedBy: "\n").last ?? "", maxWords: 60)
            setJob(jobID) { $0.checkpoint = cp; $0.log.append("\(self.clock.now().iso8601) section \(i + 1)/\(sections) written") }
        }
        let narrative = cp.writtenSections.joined(separator: "\n\n")

        // 17: editing & continuity.
        advance(jobID, to: .editing, "\(TextTools.wordCount(narrative)) words")
        let editor = try await soft("chapter title and summary", jobID: jobID) {
            try await askJSON(EditorReply.self, .editing, Prompts.editor(chapterNumber: chapterNumber, narrative: narrative), maxTokens: 260, jobID: jobID)
        }
        var notes: [String] = []
        for c in cast where !narrative.contains(c.name.split(separator: " ").first.map(String.init) ?? c.name) {
            notes.append("\(c.name) is listed in the cast but not named in the prose.")
        }
        if let ev = shared, !narrative.lowercased().contains(ev.location.lowercased()) && !narrative.lowercased().contains(ev.title.lowercased()) {
            notes.append("Shared scene “\(ev.title)” is not explicitly named.")
        }
        let words = TextTools.wordCount(narrative)
        if words < length.wordRange.lowerBound * 7 / 10 { notes.append("Chapter is shorter than the \(length.rawValue) target (\(words) words).") }
        for phrase in ["will definitely", "is destined to marry", "secretly loves", "guaranteed to"] where narrative.lowercased().contains(phrase) {
            notes.append("Contains certainty language (“\(phrase)”); the chapter remains labelled fiction.")
        }

        // 18: source validation.
        advance(jobID, to: .validating, notes.isEmpty ? "continuity clean" : "\(notes.count) continuity notes")
        for p in predictions where p.layer == .evidenceForecast {
            if p.evidence.isEmpty { notes.append("Evidence missing for a Layer One forecast.") }
        }

        // 20–21: publish.
        advance(jobID, to: .publishing, "archiving")
        let volNo = col.volumeNumber(for: day)
        try await ensureVolume(col: col, person: person, number: volNo, genre: genres.0, jobID: jobID)
        let appendix = predictions.map { p in
            var s = "• [\(p.layer.shortName) · \(p.category.rawValue)] \(p.text)"
            for e in p.evidence { s += "\n   Source: \(e.source.rawValue) — \(e.summary) (ref \(e.reference))" }
            if let pr = p.probability, let basis = p.probabilityBasis { s += "\n   Estimate: \(Int(pr * 100))% — \(basis)" }
            s += "\n   Verify: \(p.verificationCriteria)"
            return s
        }.joined(separator: "\n")
        var chapter = Chapter(collectionID: col.id, volumeNumber: volNo, number: chapterNumber, storyDate: day,
                              title: editor?.title.ifEmpty("Chapter \(chapterNumber)") ?? "Chapter \(chapterNumber)", generatedAt: now,
                              isRetrospective: retrospective, primaryGenre: genres.0, secondaryGenre: genres.1, characterIDs: cast.map(\.id),
                              horoscopeThemes: themes, predictionIDs: predictions.map(\.id), narrative: narrative, sharedEventIDs: cp.sharedEventIDs,
                              alternativeTimelineIDs: cp.alternativeTimelineIDs, endingHook: editor?.hook ?? "", evidenceAppendix: appendix,
                              summary: editor?.summary ?? TextTools.truncate(narrative, maxWords: 70), continuityNotes: notes,
                              engine: model?.engineKind ?? .testDouble, modelName: modelName)
        chapter.alternativeOutcomes = alternatives
        chapter.contentHash = Hashing.sha256Hex([chapter.title, chapter.storyDate.iso, chapter.narrative, chapter.predictionIDs.map(\.uuidString).joined()].joined(separator: "|"))
        state.chapters.append(chapter)
        for pid in chapter.predictionIDs { if let i = state.predictions.firstIndex(where: { $0.id == pid }) { state.predictions[i].chapterID = chapter.id } }
        _ = DestinyArchive.append(.chapterPublished, subject: chapter.id, payload: chapter.contentHash, expectedDate: day, model: modelName, at: clock.now(), to: &state.archive)
        let ref = ChapterRef(chapterID: chapter.id, collectionID: col.id, storyDate: day)
        for cid in chapter.characterIDs {
            if let i = state.characters.firstIndex(where: { $0.id == cid }) {
                state.characters[i].appearances.append(ref)
                if state.characters[i].isFictional && state.characters[i].introducedIn == nil { state.characters[i].introducedIn = ref }
            }
        }

        // Long-term memory.
        let condensed = try await soft("story-so-far update", jobID: jobID) { () async throws -> String? in
            try await ask(.editing, Prompts.condense(storySoFar: col.storySoFar, newSummary: chapter.summary), maxTokens: 200, temperature: 0.3, jobID: jobID)
        }
        let synopsis = (condensed?.isEmpty == false) ? condensed! : [col.storySoFar, chapter.summary].filter { !$0.isEmpty }.joined(separator: " ")
        if let i = state.collections.firstIndex(where: { $0.id == col.id }) { state.collections[i].storySoFar = TextTools.truncate(synopsis, maxWords: 140) }

        // Volume completion.
        if day == col.volumeRange(volNo).upperBound, let vi = state.volumes.firstIndex(where: { $0.collectionID == col.id && $0.number == volNo }) {
            state.volumes[vi].completedAt = clock.now()
            emit(.volumeCompleted(collectionID: col.id, volumeNumber: volNo, title: state.volumes[vi].title))
        }

        // 22: prepare next cycle.
        setJob(jobID) { j in j.state = .completed; j.resultChapterID = chapter.id; j.checkpoint = cp; j.log.append("\(self.clock.now().iso8601) published “\(chapter.title)”") }
        emit(.chapterPublished(chapterID: chapter.id, personName: person.fullName, title: chapter.title, storyDate: day))
    }

    /// ZMF Cupid & Friendship agents: slow, consent-aware arcs.
    static let romanceStages = ["a first glimpse", "an unexpected introduction", "easy banter", "growing curiosity", "a moment of tension",
                                "an invitation", "a first date", "a deepening connection", "a meaningful milestone"]
    static let friendshipStages = ["a chance meeting", "a shared joke", "a small favour", "a real conversation", "an adventure together", "trusted friendship"]

    func developArcs(col: BookCollection, person: Person, me: CharacterRecord, day: DayStamp, chapterNumber: Int, romanceOK: Bool, jobID: UUID) async throws -> [String] {
        var directives: [String] = []
        // Documented friendships with registered people.
        for r in state.relationships(of: me.id) where r.nature == .documented && (r.type == .bestFriend || r.type == .friend) {
            if let other = state.character(r.other(than: me.id)) { directives.append("\(r.type.rawValue) \(other.name): keep their established bond consistent") }
        }
        // Introduce one fictional character on chapter 2, then at most every 10 chapters, capped at 4 active arcs.
        let arcs = state.arcs.filter { $0.collectionID == col.id && $0.isActive }
        let lastIntro = arcs.map(\.startedOn).max()
        let due = chapterNumber == 2 || (chapterNumber > 2 && (lastIntro.map { $0.days(to: day) >= 10 } ?? true))
        if due && arcs.count < 4 && !state.arcs.contains(where: { $0.collectionID == col.id && $0.startedOn == day }) {
            let wantsRomance = romanceOK && !arcs.contains { $0.kind == .romance }
            let role = wantsRomance ? "a potential slow-burn romantic interest (adult)" : "a new friend or ally"
            let avoid = state.characters.map(\.name)
            if let reply = try await soft("new character", jobID: jobID, {
                try await askJSON(CharacterReply.self, .characterCreation,
                                  Prompts.character(protagonist: person, day: day, role: role, avoidNames: avoid, setting: person.currentRegion),
                                  maxTokens: 380, jobID: jobID)
            }),
               !reply.name.trimmingCharacters(in: .whitespaces).isEmpty, !avoid.contains(reply.name) {
                var c = CharacterRecord(kind: .unwrittenFuture, name: reply.name)
                c.approximateAge = reply.age.map { wantsRomance ? max(18, $0) : $0 }
                if let a = c.approximateAge { c.fictionalBirthDate = DayStamp(year: day.year - a, month: Int.random(in: 1...12), day: Int.random(in: 1...28)) }
                c.appearance = Appearance(height: reply.height ?? "", hairColor: reply.hair ?? "", eyeColor: reply.eyes ?? "", physicalFeatures: "", clothingStyle: reply.clothing ?? "")
                c.facialFeatures = reply.face ?? ""
                c.personality = reply.personality ?? ""; c.interests = reply.interests ?? []; c.career = reply.career ?? ""
                c.education = reply.education ?? ""; c.hobbies = reply.hobbies ?? []; c.background = reply.background ?? ""
                c.narrativeRole = reply.role ?? role; c.meetingCircumstances = reply.meeting ?? ""; c.developmentArc = reply.arc ?? ""
                c.createdAt = clock.now()
                state.characters.append(c)
                let kind: ArcKind = wantsRomance ? .romance : .friendship
                state.arcs.append(StoryArc(collectionID: col.id, kind: kind, characterIDs: [c.id], startedOn: day))
                state.relationships.append(Relationship(from: me.id, to: c.id, type: wantsRomance ? .fictionalRomanticInterest : .fictionalFriend, nature: .fictional, since: day,
                                                        note: "Exists only in the novels."))
                persist()
            }
        }
        // Advance arcs slowly: at most one stage every 3 story days.
        for i in state.arcs.indices where state.arcs[i].collectionID == col.id && state.arcs[i].isActive {
            if state.arcs[i].kind == .romance && !romanceOK { state.arcs[i].isActive = false; continue }
            let stages = state.arcs[i].kind == .romance ? Self.romanceStages : Self.friendshipStages
            if state.arcs[i].lastAdvancedOn.days(to: day) >= 3 && state.arcs[i].stage < stages.count - 1 {
                state.arcs[i].stage += 1
                state.arcs[i].lastAdvancedOn = day
            }
            let names = state.arcs[i].characterIDs.compactMap { state.character($0)?.name }.joined(separator: ", ")
            directives.append("\(state.arcs[i].kind.rawValue) arc with \(names): now at “\(stages[state.arcs[i].stage])” — do not rush ahead")
        }
        return directives
    }

    func ensureVolume(col: BookCollection, person: Person, number: Int, genre: Genre, jobID: UUID) async throws {
        guard !state.volumes.contains(where: { $0.collectionID == col.id && $0.number == number }) else { return }
        let range = col.volumeRange(number)
        let reply = try await soft("volume title", jobID: jobID) {
            try await askJSON(VolumeReply.self, .publishing, Prompts.volume(person: person, number: number, range: range, genre: genre, synopsis: col.storySoFar), maxTokens: 120, jobID: jobID)
        }
        var v = Volume(collectionID: col.id, number: number, startDate: range.lowerBound, endDate: range.upperBound,
                       title: reply?.title.ifEmpty("Book \(number)") ?? "Book \(number)", subtitle: reply?.subtitle ?? "")
        v.dominantGenre = genre
        state.volumes.append(v)
        persist()
    }

    // MARK: ZMF Multiverse

    /// Writes an alternative-timeline chapter. The main timeline is never modified.
    @discardableResult
    public func generateAlternative(chapterID: UUID, branchIndex: Int) async throws -> Chapter {
        guard let original = state.chapter(chapterID), branchIndex < original.alternativeTimelineIDs.count,
              let col = state.collection(original.collectionID), let person = state.person(col.protagonistPersonID) else { throw EngineError.missingRecord("chapter") }
        let tid = original.alternativeTimelineIDs[branchIndex]
        if let existing = state.chapter(collectionID: col.id, date: original.storyDate, timeline: tid) { return existing }
        let branch = branchIndex < original.alternativeOutcomes.count ? original.alternativeOutcomes[branchIndex] : "Plans change."
        let cast = original.characterIDs.compactMap { state.character($0) }
        let text = try await ask(.alternativeFuture, Prompts.alternative(person: person, day: original.storyDate, original: original, branch: branch, words: 450, cast: cast), maxTokens: 800)
        var alt = original
        alt.id = UUID()
        alt.timelineID = tid
        alt.branchOf = original.id
        alt.narrative = text
        alt.title = "Timeline \(tid.suffix(1)): \(branch)"
        alt.generatedAt = clock.now()
        alt.predictionIDs = []
        alt.alternativeTimelineIDs = []
        alt.alternativeOutcomes = []
        alt.summary = TextTools.truncate(text, maxWords: 60)
        alt.contentHash = Hashing.sha256Hex(alt.narrative)
        state.chapters.append(alt)
        persist()
        return alt
    }

    // MARK: ZMF Reality Anchor

    public func predictionsAwaitingVerification() -> [Prediction] {
        state.predictions.filter { p in
            guard p.status == .pending, p.layer == .evidenceForecast, let person = state.person(p.personID) else { return false }
            return p.rangeEnd < today(for: person)
        }.sorted { $0.expectedDate < $1.expectedDate }
    }

    public func verify(predictionID: UUID, status: OutcomeStatus, whatHappened: String) {
        guard let i = state.predictions.firstIndex(where: { $0.id == predictionID }) else { return }
        let now = clock.now()
        state.predictions[i].status = status
        state.predictions[i].outcomeNote = whatHappened
        state.predictions[i].verifiedAt = now
        let p = state.predictions[i]
        _ = DestinyArchive.append(.outcomeRecorded, subject: p.id, payload: "\(status.rawValue)|\(whatHappened)", expectedDate: p.expectedDate, model: "user", at: now, to: &state.archive)
        if [.confirmed, .partiallyConfirmed].contains(status), !whatHappened.isEmpty {
            state.confirmedEvents.append(ConfirmedEvent(personID: p.personID, date: p.expectedDate, text: whatHappened, linkedPredictionID: p.id, recordedAt: now))
        }
        // Feed routine frequencies.
        if p.method == .routineFrequency, let ref = p.evidence.first?.reference, let pi = state.people.firstIndex(where: { $0.id == p.personID }),
           let ri = state.people[pi].routines.firstIndex(where: { "routine:\($0.id.uuidString)" == ref }) {
            if status == .confirmed { state.people[pi].routines[ri].observedHappened += 1 }
            if status == .incorrect { state.people[pi].routines[ri].observedMissed += 1 }
        }
        persist()
    }

    /// Records a revision while keeping the original text and its archive record untouched.
    public func revise(predictionID: UUID, newText: String, reason: String) {
        guard let i = state.predictions.firstIndex(where: { $0.id == predictionID }) else { return }
        let now = clock.now()
        state.predictions[i].revisions.append(PredictionRevision(revisedAt: now, text: newText, reason: reason))
        _ = DestinyArchive.append(.predictionRevised, subject: predictionID, payload: "\(newText)|\(reason)", expectedDate: state.predictions[i].expectedDate, model: "user", at: now, to: &state.archive)
        persist()
    }

    public func recordLifeEvent(personID: UUID, date: DayStamp, text: String) {
        mutate { s in s.confirmedEvents.append(ConfirmedEvent(personID: personID, date: date, text: text, linkedPredictionID: nil, recordedAt: clock.now())) }
    }

    public func accuracy(includeTestData: Bool = false) -> AccuracyReport {
        AccuracyReport.build(predictions: state.predictions, people: state.people, includeTestData: includeTestData)
    }

    public func archiveVerification() -> DestinyArchive.Verification { DestinyArchive.verify(state.archive) }

    public func replaceState(_ s: LibraryState) { state = s; persist() }
}
