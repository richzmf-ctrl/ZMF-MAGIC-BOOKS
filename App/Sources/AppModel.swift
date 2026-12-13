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
        let recovered = await engine.recoverInterruptedJobs()
        if recovered > 0 { banner = "Recovered \(recovered) interrupted chapter(s); they will resume automatically." }
        await loadPreferredModel()
        await cycle()
    }

    /// Picks the saved model, else Apple Intelligence when available. Never silently substitutes non-AI text.
    func loadPreferredModel() async {
        let id = state.settings.activeModelID ?? (AppleIntelligence.isAvailable ? ModelSpec.appleID : models.installed.first?.id)
        guard let id else { await engine.setModel(nil); return }
        let m = await models.activate(id: id)
        await engine.setModel(m)
        if m != nil && state.settings.activeModelID != id { await engine.mutate { $0.settings.activeModelID = id } }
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

    func generateAllUpcoming() { Task { await cycle() } }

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
            var s = (liveText[id] ?? "") + t
            if s.count > 1200 { s = String(s.suffix(1000)) }
            liveText[id] = s
        case .chapterPublished(let id, _, _, _):
            liveText = [:]
            Haptics.success()
            NotificationService.shared.handle(e)
            _ = id
        case .jobFailed(_, let err):
            banner = "A chapter could not be finished: \(err). It will be retried."
        default:
            NotificationService.shared.handle(e)
        }
    }

    /// Local reminder at each job's target time (12:00 AM local, day before) in case iOS never grants background time.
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
