import SwiftUI
import BackgroundTasks
import MagicBooksCore

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let engine: DestinyEngine
    let models = ModelManager()
    let audio = AudiobookPlayer()

    @Published private(set) var state = LibraryState()
    @Published private(set) var liveText: [UUID: String] = [:]
    @Published private(set) var isGenerating = false
    @Published var locked = false
    @Published var banner: String?
    @Published var openChapterID: UUID?
    @Published private(set) var loaded = false
    /// The chapter job the storybook is currently writing, and what it is doing.
    @Published private(set) var liveJobID: UUID?
    @Published private(set) var liveStage: String = ""
    /// Set when the storybook finishes a chapter while it is open.
    @Published private(set) var lastPublishedChapterID: UUID?

    private var runTask: Task<Void, Never>?

    private init() {
        engine = DestinyEngine(store: JSONFileStore(url: JSONFileStore.defaultURL()))
        Task { await bootstrap() }
    }

    var settings: AppSettings { state.settings }

    private func bootstrap() async {
        await engine.setObservers(
            onChange: { s in Task { @MainActor in AppModel.shared.state = s } },
            onEvent: { e in Task { @MainActor in AppModel.shared.handle(e) } })
        await engine.setPauseCondition {
            let low = ProcessInfo.processInfo.isLowPowerModeEnabled
            let hot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
            return hot || low
        }
        state = await engine.state
        loaded = true
        locked = state.settings.appLockEnabled
        Haptics.enabled = state.settings.hapticsEnabled
        NotificationService.shared.enabled = state.settings.notificationsEnabled
        audio.rate = Float(state.settings.speechRate)
        audio.voiceIdentifier = state.settings.narratorVoiceIdentifier
        audio.nextChapterProvider = { [weak self] c in
            guard let s = self?.state else { return nil }
            return s.chapters(in: c.collectionID).first { $0.storyDate > c.storyDate }
        }
        models.onInstalled = { id in
            Task { @MainActor in
                let shared = AppModel.shared
                // A freshly installed model becomes the storyteller when none is working yet.
                if !(await shared.engine.hasModel) { await shared.activateModel(id) }
            }
        }
        let recovered = await engine.recoverInterruptedJobs()
        if recovered > 0 { banner = "Recovered \(recovered) interrupted chapter(s); they will resume automatically." }
        await loadPreferredModel()
        await cycle()
    }

    /// Picks the saved model, else Apple Intelligence when available. Never silently substitutes non-AI text.
    func loadPreferredModel() async {
        // Saved choice first, then Apple Intelligence, then any downloaded model — the first that actually loads wins.
        var candidates: [String] = []
        if let saved = state.settings.activeModelID { candidates.append(saved) }
        if AppleIntelligence.isAvailable { candidates.append(ModelSpec.appleID) }
        candidates += models.installed.map(\.id)
        var seen = Set<String>()
        for id in candidates where seen.insert(id).inserted {
            if let m = await models.activate(id: id) {
                await engine.setModel(m)
                if state.settings.activeModelID != id { await engine.mutate { $0.settings.activeModelID = id } }
                return
            }
        }
        await engine.setModel(nil)
    }

    var hasStoryteller: Bool { models.activeEngine != nil }

    /// What stands between the user and a written chapter, in plain words (nil when the book can write).
    var blocker: String? {
        if state.people.isEmpty { return "Add someone in People — every person gets their own book." }
        if !state.people.contains(where: { $0.consent.consentConfirmed }) {
            return "Each book stays sealed until consent is confirmed in that person's profile (People › edit › Consent)."
        }
        if !hasStoryteller {
            return AppleIntelligence.isAvailable ? "Tap Wake the Storyteller to use Apple Intelligence."
                : "The book needs a storyteller: turn on Apple Intelligence (Settings › Apple Intelligence & Siri) or download a free model below."
        }
        return nil
    }

    /// One-tap fix for a missing storyteller: Apple Intelligence if available, else the recommended free model.
    func wakeStoryteller() {
        Task {
            if AppleIntelligence.isAvailable { await activateModel(ModelSpec.appleID); return }
            if let installed = models.installed.first { await activateModel(installed.id); return }
            if let spec = ModelSpec.catalog.first(where: { $0.id == ModelSpec.recommendedDownloadID }) {
                models.download(spec, maxStorageGB: settings.maxModelStorageGB)
                banner = "Downloading \(spec.name) (\(String(format: "%.1f", spec.approxSizeGB)) GB). Keep the app open; the book starts writing as soon as it is ready."
            }
        }
    }

    /// Lets a series begin today instead of its configured start date (only before its first chapter).
    func beginToday(_ collectionID: UUID) {
        Task {
            await engine.beginToday(collectionID: collectionID)
            await cycle()
        }
    }

    /// Writes a few sentences with the active model and reports exactly what happened.
    func testStoryteller() async -> String {
        guard let m = models.activeEngine else { return blocker ?? "No storyteller is loaded." }
        let req = GenerationRequest(agent: .novelWriting, system: StoryStyle.storybook.writerPrompt,
                                    prompt: "Write three sentences that begin a fairy tale about a lantern-maker named Wren. Output only the story.", maxTokens: 160)
        let started = Date()
        do {
            let text = try await m.generate(req) { _ in }
            return "✓ \(m.displayName) wrote \(TextTools.wordCount(text)) words in \(Int(Date().timeIntervalSince(started)))s:\n\n\(text)"
        } catch {
            return "✗ \(m.displayName) failed: \(error.localizedDescription)"
        }
    }

    func activateModel(_ id: String) async {
        cancelGeneration()
        let m = await models.activate(id: id)
        await engine.setModel(m)
        await engine.mutate { $0.settings.activeModelID = m == nil ? nil : id }
        if m != nil { await cycle() }
    }

    // MARK: production cycle

    /// Plans the Future Vault and writes ahead while the app is open.
    func cycle(maxJobs: Int = .max) async {
        await engine.retryFailedJobs(olderThan: 30 * 60)
        await engine.planVault()
        scheduleReminders()
        guard runTask == nil else { return }
        isGenerating = true
        runTask = Task {
            _ = await engine.runQueue(maxJobs: maxJobs)
            await MainActor.run {
                self.isGenerating = false
                self.runTask = nil
                self.liveText = [:]
                BackgroundScheduler.schedule(earliest: nil)
            }
        }
    }

    func generateAllUpcoming() {
        Task {
            if !hasStoryteller { await loadPreferredModel() }
            await engine.retryFailedJobs()
            await cycle()
        }
    }

    func cancelGeneration() {
        Task { await engine.requestCancel() }
        runTask?.cancel()
    }

    func handleBackgroundTask(_ task: BGTask) {
        let work = Task {
            await engine.planVault()
            if task is BGProcessingTask { _ = await engine.runQueue(until: Date().addingTimeInterval(25 * 60)) }
            task.setTaskCompleted(success: true)
            BackgroundScheduler.schedule(earliest: nil)
        }
        task.expirationHandler = {
            Task { await AppModel.shared.engine.requestCancel() }
            work.cancel()
        }
    }

    private func handle(_ e: EngineEvent) {
        switch e {
        case .tokens(let id, let t):
            liveJobID = id
            var s = (liveText[id] ?? "") + t
            if s.count > 9000 { s = String(s.suffix(8000)) }
            liveText[id] = s
        case .sectionStarted(let id, let index, _):
            liveJobID = id
            if index == 0 { liveText[id] = "" } else if let s = liveText[id], !s.hasSuffix("\n\n") { liveText[id] = s + "\n\n" }
        case .jobChanged(let id, let st, let note):
            if st.isActive { liveJobID = id; liveStage = Self.storybookStage(st) } else if st == .completed || st == .failed { liveStage = note }
        case .chapterPublished(let id, _, _, _):
            liveText = [:]
            lastPublishedChapterID = id
            Haptics.success()
            NotificationService.shared.handle(e)
        case .jobFailed(_, let err):
            banner = "A chapter could not be finished: \(err). It will be retried."
        default:
            NotificationService.shared.handle(e)
        }
    }

    /// Local reminder at each job's target time (12:00 AM local, day before) in case iOS never grants background time.
    static func storybookStage(_ s: JobState) -> String {
        switch s {
        case .researching: return "The book is remembering everything that came before…"
        case .forecasting: return "The stars are being read and the day's possibilities gathered…"
        case .planning: return "The story is choosing its path…"
        case .writing: return "The quill is writing…"
        case .editing: return "The ink is settling and a title is being chosen…"
        case .validating: return "The pages are being checked for continuity…"
        case .publishing: return "The chapter is being bound into the book…"
        default: return s.rawValue
        }
    }

    private func scheduleReminders() {
        for j in state.jobs where !j.state.isTerminal && j.targetStart > Date() {
            guard let c = state.collection(j.collectionID), let p = state.person(c.protagonistPersonID) else { continue }
            NotificationService.shared.post(id: "pending-\(j.id)", title: "Tomorrow's chapter is waiting",
                                            body: "Open Magic Books to write \(p.firstName)'s chapter for \(j.storyDate.longFormatted).", at: j.targetStart)
        }
        if state.settings.askToVerifyYesterday {
            let tomorrow9 = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date().addingTimeInterval(86400))
            NotificationService.shared.post(id: "verify-daily", title: "How did yesterday go?", body: "Check yesterday's predictions against what really happened.", at: tomorrow9)
        }
    }

    // MARK: convenience mutations

    func update(_ f: @escaping (inout LibraryState) -> Void) { Task { await engine.mutate(f) } }

    func register(_ p: Person) {
        Task {
            await engine.register(p)
            await cycle()
        }
    }

    func save(_ p: Person) { Task { await engine.updatePerson(p) } }

    func relate(_ a: UUID, _ b: UUID, _ t: RelationType) { Task { _ = await engine.relate(a, b, as: t) } }

    func verify(_ p: Prediction, _ s: OutcomeStatus, _ note: String) { Task { await engine.verify(predictionID: p.id, status: s, whatHappened: note) } }

    func coverPNG(for col: BookCollection, volume: Volume?) -> Data? {
        guard let p = state.person(col.protagonistPersonID) else { return nil }
        return BookCoverView(title: volume?.title ?? col.seriesTitle, subtitle: volume.map { "Book \($0.number)" } ?? "The Chronicles of Destiny",
                             author: p.fullName, seed: col.coverSeed &+ UInt64(volume?.number ?? 0), zodiac: ChartCalculator.natal(for: p).sunSign,
                             genre: volume?.dominantGenre, accentHex: p.accentHex).pngData()
    }

    func markRead(_ c: Chapter) {
        update { s in
            var pr = s.progress[c.collectionID] ?? ReadingProgress()
            pr.lastChapterID = c.id
            pr.readChapterIDs.insert(c.id)
            pr.history.append(ReadingHistoryItem(chapterID: c.id, openedAt: Date()))
            if pr.history.count > 200 { pr.history.removeFirst(pr.history.count - 200) }
            s.progress[c.collectionID] = pr
        }
    }
}
