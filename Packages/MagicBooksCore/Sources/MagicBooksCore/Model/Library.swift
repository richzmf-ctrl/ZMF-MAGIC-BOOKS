import Foundation

public enum JobState: String, Codable, CaseIterable, Sendable {
    case scheduled = "Scheduled"
    case waitingForModel = "Waiting for model"
    case researching = "Researching"
    case forecasting = "Forecasting"
    case planning = "Planning"
    case writing = "Writing"
    case editing = "Editing"
    case validating = "Validating"
    case publishing = "Publishing"
    case completed = "Completed"
    case interrupted = "Interrupted"
    case failed = "Failed"

    public var isActive: Bool { [.researching, .forecasting, .planning, .writing, .editing, .validating, .publishing].contains(self) }
    public var isTerminal: Bool { self == .completed }
}

/// Partial work saved between stages so an interrupted job resumes instead of restarting.
public struct JobCheckpoint: Codable, Hashable, Sendable {
    public var predictionIDs: [UUID] = []
    public var genres: [Genre] = []
    public var characterIDs: [UUID] = []
    public var sharedEventIDs: [UUID] = []
    public var outlineBeats: [String] = []
    public var chapterTitle: String = ""
    public var writtenSections: [String] = []
    public var runningSummary: String = ""
    public var horoscopeThemes: [String] = []
    public var alternativeTimelineIDs: [String] = []
    public var alternativeOutcomes: [String] = []
    public init() {}
}

public struct GenerationJob: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var collectionID: UUID
    public var storyDate: DayStamp
    public var state: JobState = .scheduled
    public var createdAt: Date
    public var updatedAt: Date
    /// Target start: 12:00 AM local time one day before the story date.
    public var targetStart: Date
    public var attempts: Int = 0
    public var lastError: String?
    public var log: [String] = []
    public var checkpoint = JobCheckpoint()
    public var resultChapterID: UUID?
    public init(collectionID: UUID, storyDate: DayStamp, createdAt: Date, targetStart: Date) {
        self.collectionID = collectionID; self.storyDate = storyDate; self.createdAt = createdAt
        self.updatedAt = createdAt; self.targetStart = targetStart
    }
}

public enum ReaderTheme: String, Codable, CaseIterable, Sendable {
    case parchment = "Parchment", midnight = "Midnight", system = "System"
}

public struct AppSettings: Codable, Hashable, Sendable {
    public static let defaultStartDate = DayStamp(year: 2026, month: 12, day: 15)
    public static let vaultOptions = [1, 3, 7, 14, 30]

    public var defaultStoryStart: DayStamp = AppSettings.defaultStartDate
    public var vaultBufferDays: Int = 7
    public var chapterLength: ChapterLength = .standard
    /// Hour (local) on the day before the story date when generation should begin. 0 = midnight.
    public var generationHour: Int = 0
    public var hidePredictionsUntilStoryDate: Bool = false
    public var askToVerifyYesterday: Bool = true
    public var readerTheme: ReaderTheme = .parchment
    public var fontSize: Double = 18
    public var lineSpacing: Double = 6
    public var celestialEffects: Bool = true
    public var hapticsEnabled: Bool = true
    public var narratorVoiceIdentifier: String?
    public var speechRate: Double = 0.48
    public var appLockEnabled: Bool = false
    public var notificationsEnabled: Bool = true
    public var activeModelID: String?
    public var lowPowerPause: Bool = true
    public var pauseWhenThermalSerious: Bool = true
    public var maxModelStorageGB: Double = 8
    public var genreWeights: [String: Double] = GenreEngine.defaultFamilyWeights.reduce(into: [:]) { $0[$1.key.rawValue] = $1.value }
    public var onboardingComplete: Bool = false
    public var storyStyle: StoryStyle = .storybook
    enum CodingKeys: String, CodingKey { case defaultStoryStart, vaultBufferDays, chapterLength, generationHour, hidePredictionsUntilStoryDate, askToVerifyYesterday, readerTheme, fontSize, lineSpacing, celestialEffects, hapticsEnabled, narratorVoiceIdentifier, speechRate, appLockEnabled, notificationsEnabled, activeModelID, lowPowerPause, pauseWhenThermalSerious, maxModelStorageGB, genreWeights, onboardingComplete, storyStyle }

    /// Tolerant decoding: settings added in later versions (or unknown values) fall back to defaults
    /// instead of making the whole library unreadable.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        defaultStoryStart = (try? c.decodeIfPresent(DayStamp.self, forKey: .defaultStoryStart)) ?? d.defaultStoryStart
        vaultBufferDays = (try? c.decodeIfPresent(Int.self, forKey: .vaultBufferDays)) ?? d.vaultBufferDays
        chapterLength = (try? c.decodeIfPresent(ChapterLength.self, forKey: .chapterLength)) ?? d.chapterLength
        generationHour = (try? c.decodeIfPresent(Int.self, forKey: .generationHour)) ?? d.generationHour
        hidePredictionsUntilStoryDate = (try? c.decodeIfPresent(Bool.self, forKey: .hidePredictionsUntilStoryDate)) ?? d.hidePredictionsUntilStoryDate
        askToVerifyYesterday = (try? c.decodeIfPresent(Bool.self, forKey: .askToVerifyYesterday)) ?? d.askToVerifyYesterday
        readerTheme = (try? c.decodeIfPresent(ReaderTheme.self, forKey: .readerTheme)) ?? d.readerTheme
        fontSize = (try? c.decodeIfPresent(Double.self, forKey: .fontSize)) ?? d.fontSize
        lineSpacing = (try? c.decodeIfPresent(Double.self, forKey: .lineSpacing)) ?? d.lineSpacing
        celestialEffects = (try? c.decodeIfPresent(Bool.self, forKey: .celestialEffects)) ?? d.celestialEffects
        hapticsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled)) ?? d.hapticsEnabled
        narratorVoiceIdentifier = (try? c.decodeIfPresent(String.self, forKey: .narratorVoiceIdentifier)) ?? d.narratorVoiceIdentifier
        speechRate = (try? c.decodeIfPresent(Double.self, forKey: .speechRate)) ?? d.speechRate
        appLockEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .appLockEnabled)) ?? d.appLockEnabled
        notificationsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)) ?? d.notificationsEnabled
        activeModelID = (try? c.decodeIfPresent(String.self, forKey: .activeModelID)) ?? d.activeModelID
        lowPowerPause = (try? c.decodeIfPresent(Bool.self, forKey: .lowPowerPause)) ?? d.lowPowerPause
        pauseWhenThermalSerious = (try? c.decodeIfPresent(Bool.self, forKey: .pauseWhenThermalSerious)) ?? d.pauseWhenThermalSerious
        maxModelStorageGB = (try? c.decodeIfPresent(Double.self, forKey: .maxModelStorageGB)) ?? d.maxModelStorageGB
        genreWeights = (try? c.decodeIfPresent([String: Double].self, forKey: .genreWeights)) ?? d.genreWeights
        onboardingComplete = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingComplete)) ?? d.onboardingComplete
        storyStyle = (try? c.decodeIfPresent(StoryStyle.self, forKey: .storyStyle)) ?? d.storyStyle
    }

    public init() {}
}

/// The whole local library. Persisted as one protected JSON document.
public struct LibraryState: Codable, Sendable {
    public static let currentSchema = 1
    public var schemaVersion: Int = LibraryState.currentSchema
    public var people: [Person] = []
    public var characters: [CharacterRecord] = []
    public var relationships: [Relationship] = []
    public var collections: [BookCollection] = []
    public var volumes: [Volume] = []
    public var chapters: [Chapter] = []
    public var predictions: [Prediction] = []
    public var sharedEvents: [SharedEvent] = []
    public var ripples: [RippleLink] = []
    public var arcs: [StoryArc] = []
    /// Dates for which DestinySync already planned shared events.
    public var syncedDates: [DayStamp] = []
    public var confirmedEvents: [ConfirmedEvent] = []
    public var jobs: [GenerationJob] = []
    public var archive: [ArchiveRecord] = []
    public var bookmarks: [Bookmark] = []
    public var progress: [UUID: ReadingProgress] = [:]
    public var settings = AppSettings()
    public init() {}

    // MARK: lookups

    public func person(_ id: UUID) -> Person? { people.first { $0.id == id } }
    public func character(_ id: UUID) -> CharacterRecord? { characters.first { $0.id == id } }
    public func character(forPerson pid: UUID) -> CharacterRecord? { characters.first { $0.personID == pid } }
    public func collection(_ id: UUID) -> BookCollection? { collections.first { $0.id == id } }
    public func collections(forPerson pid: UUID) -> [BookCollection] { collections.filter { $0.protagonistPersonID == pid } }
    public func chapter(_ id: UUID) -> Chapter? { chapters.first { $0.id == id } }
    public func prediction(_ id: UUID) -> Prediction? { predictions.first { $0.id == id } }

    public func chapters(in collectionID: UUID, timeline: String = TimelineID.main) -> [Chapter] {
        chapters.filter { $0.collectionID == collectionID && $0.timelineID == timeline }.sorted { $0.storyDate < $1.storyDate }
    }

    public func chapter(collectionID: UUID, date: DayStamp, timeline: String = TimelineID.main) -> Chapter? {
        chapters.first { $0.collectionID == collectionID && $0.storyDate == date && $0.timelineID == timeline }
    }

    public func relationships(of characterID: UUID) -> [Relationship] { relationships.filter { $0.involves(characterID) } }

    public mutating func upsert(_ p: Person) {
        if let i = people.firstIndex(where: { $0.id == p.id }) { people[i] = p } else { people.append(p) }
    }
    public mutating func upsert(_ c: CharacterRecord) {
        if let i = characters.firstIndex(where: { $0.id == c.id }) { characters[i] = c } else { characters.append(c) }
    }
    public mutating func upsert(_ j: GenerationJob) {
        if let i = jobs.firstIndex(where: { $0.id == j.id }) { jobs[i] = j } else { jobs.append(j) }
    }
    public mutating func upsert(_ p: Prediction) {
        if let i = predictions.firstIndex(where: { $0.id == p.id }) { predictions[i] = p } else { predictions.append(p) }
    }
}
