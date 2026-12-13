import Foundation

public enum Genre: String, Codable, CaseIterable, Sendable {
    case contemporaryRomance = "Contemporary romance"
    case romanticComedy = "Romantic comedy"
    case slowBurnRomance = "Slow-burn romance"
    case friendsToLovers = "Friends-to-lovers fiction"
    case secondChanceRomance = "Second-chance romance"
    case holidayRomance = "Holiday romance"
    case summerRomance = "Summer romance"
    case winterRomance = "Winter romance"
    case travelRomance = "Travel romance"
    case longDistanceRomance = "Long-distance romance"
    case romanticDrama = "Romantic drama"
    case romanticMystery = "Romantic mystery"
    case familySaga = "Family saga"
    case friendshipDrama = "Friendship drama"
    case comingOfAge = "Coming of age"
    case sliceOfLife = "Slice of life"
    case contemporaryFiction = "Contemporary fiction"
    case adventure = "Adventure"
    case roadTripAdventure = "Road-trip adventure"
    case mystery = "Mystery"
    case comedy = "Comedy"
    case careerDrama = "Career drama"
    case musicalFiction = "Musical fiction"
    case inspirational = "Inspirational fiction"
    case magicalRealism = "Magical realism"
    case fantasy = "Fantasy"
    case scienceFiction = "Science fiction"
    case historicalFiction = "Historical fiction"
    case suspense = "Suspense"
    case ensembleDrama = "Ensemble drama"

    public enum Family: String, Codable, CaseIterable, Sendable {
        case romance = "Romance", drama = "Drama", adventure = "Adventure", comingOfAge = "Coming of age"
        case mystery = "Mystery", comedy = "Comedy", familyFriendship = "Family and friendship", other = "Other"
    }

    public var family: Family {
        switch self {
        case .contemporaryRomance, .romanticComedy, .slowBurnRomance, .friendsToLovers, .secondChanceRomance,
             .holidayRomance, .summerRomance, .winterRomance, .travelRomance, .longDistanceRomance, .romanticDrama, .romanticMystery:
            return .romance
        case .contemporaryFiction, .careerDrama, .ensembleDrama, .suspense: return .drama
        case .adventure, .roadTripAdventure: return .adventure
        case .comingOfAge: return .comingOfAge
        case .mystery: return .mystery
        case .comedy: return .comedy
        case .familySaga, .friendshipDrama, .sliceOfLife: return .familyFriendship
        case .musicalFiction, .inspirational, .magicalRealism, .fantasy, .scienceFiction, .historicalFiction: return .other
        }
    }
}

public enum ChapterLength: String, Codable, CaseIterable, Sendable {
    case quick = "Quick (300–500 words)"
    case standard = "Standard (750–1,500 words)"
    case extended = "Extended (1,500–3,000 words)"
    case deluxe = "Deluxe (3,000–5,000 words)"

    public var wordRange: ClosedRange<Int> {
        switch self {
        case .quick: return 300...500
        case .standard: return 750...1500
        case .extended: return 1500...3000
        case .deluxe: return 3000...5000
        }
    }

    /// Long chapters are written in sections with a persistent running summary.
    public var sectionCount: Int {
        switch self {
        case .quick: return 1
        case .standard: return 2
        case .extended: return 4
        case .deluxe: return 7
        }
    }

    public var wordsPerSection: Int { (wordRange.lowerBound + wordRange.upperBound) / 2 / sectionCount }
}

public enum EditionKind: String, Codable, CaseIterable, Sendable {
    case main = "Main novel series"
    case annual = "Annual collection"
    case monthly = "Monthly volume"
    case seasonal = "Seasonal volume"
    case holiday = "Holiday special"
    case travel = "Travel special"
    case friendship = "Friendship special"
    case family = "Family special"
    case romanticSpinOff = "Romantic spin-off"
    case crossover = "Crossover novel"
    case alternativeFuture = "Alternative future edition"
    case audiobook = "Audiobook edition"
    case deluxeIllustrated = "Deluxe illustrated edition"
    case originalPredictions = "Original edition"
    case revised = "Revised edition"
    case confirmedHistory = "Confirmed-history edition"
}

/// One person's continuously evolving series.
public struct BookCollection: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var protagonistPersonID: UUID
    public var seriesTitle: String
    public var tagline: String = ""
    public var startDate: DayStamp
    public var isPaused: Bool = false
    /// Persistent condensed synopsis: the series' long-term memory.
    public var storySoFar: String = ""
    public var coverSeed: UInt64 = UInt64.random(in: 1...UInt64.max)
    public var createdAt: Date = Date()
    public init(id: UUID = UUID(), protagonistPersonID: UUID, seriesTitle: String, startDate: DayStamp) {
        self.id = id; self.protagonistPersonID = protagonistPersonID; self.seriesTitle = seriesTitle; self.startDate = startDate
    }

    public static let chaptersPerVolume = 30

    public func chapterNumber(for day: DayStamp) -> Int { startDate.days(to: day) + 1 }
    public func volumeNumber(for day: DayStamp) -> Int { (chapterNumber(for: day) - 1) / Self.chaptersPerVolume + 1 }
    public func volumeRange(_ n: Int) -> ClosedRange<DayStamp> {
        let s = startDate.adding(days: (n - 1) * Self.chaptersPerVolume)
        return s...s.adding(days: Self.chaptersPerVolume - 1)
    }
}

public struct Volume: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var collectionID: UUID
    public var number: Int
    public var startDate: DayStamp
    public var endDate: DayStamp
    public var title: String
    public var subtitle: String
    public var edition: EditionKind = .main
    public var dominantGenre: Genre?
    public var completedAt: Date?
    public init(collectionID: UUID, number: Int, startDate: DayStamp, endDate: DayStamp, title: String, subtitle: String) {
        self.collectionID = collectionID; self.number = number; self.startDate = startDate; self.endDate = endDate
        self.title = title; self.subtitle = subtitle
    }
}

public enum EngineKind: String, Codable, Sendable {
    case appleFoundationModels = "Apple on-device foundation model"
    case llamaCpp = "llama.cpp GGUF (on-device)"
    case testDouble = "Test double (automated tests only — not AI)"
}

public struct Chapter: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var collectionID: UUID
    public var volumeNumber: Int
    public var number: Int
    public var storyDate: DayStamp
    public var timelineID: String = TimelineID.main
    public var title: String
    public var generatedAt: Date
    /// True when generated on or after its story date: fiction / reconstruction, not an advance prediction.
    public var isRetrospective: Bool
    public var primaryGenre: Genre
    public var secondaryGenre: Genre
    public var characterIDs: [UUID]
    public var horoscopeThemes: [String]
    public var predictionIDs: [UUID]
    public var narrative: String
    public var sharedEventIDs: [UUID]
    public var alternativeTimelineIDs: [String]
    /// Human-readable branch descriptions, index-aligned with alternativeTimelineIDs.
    public var alternativeOutcomes: [String] = []
    /// Set for alternative-timeline chapters: the main chapter they branch from.
    public var branchOf: UUID?
    public var endingHook: String
    public var evidenceAppendix: String
    /// Rolling memory used by later chapters.
    public var summary: String
    public var continuityNotes: [String]
    public var engine: EngineKind
    public var modelName: String
    public var contentHash: String = ""

    public var wordCount: Int { TextTools.wordCount(narrative) }

    public init(collectionID: UUID, volumeNumber: Int, number: Int, storyDate: DayStamp, title: String, generatedAt: Date,
                isRetrospective: Bool, primaryGenre: Genre, secondaryGenre: Genre, characterIDs: [UUID], horoscopeThemes: [String],
                predictionIDs: [UUID], narrative: String, sharedEventIDs: [UUID], alternativeTimelineIDs: [String], endingHook: String,
                evidenceAppendix: String, summary: String, continuityNotes: [String], engine: EngineKind, modelName: String) {
        self.collectionID = collectionID; self.volumeNumber = volumeNumber; self.number = number; self.storyDate = storyDate
        self.title = title; self.generatedAt = generatedAt; self.isRetrospective = isRetrospective; self.primaryGenre = primaryGenre
        self.secondaryGenre = secondaryGenre; self.characterIDs = characterIDs; self.horoscopeThemes = horoscopeThemes
        self.predictionIDs = predictionIDs; self.narrative = narrative; self.sharedEventIDs = sharedEventIDs
        self.alternativeTimelineIDs = alternativeTimelineIDs; self.endingHook = endingHook; self.evidenceAppendix = evidenceAppendix
        self.summary = summary; self.continuityNotes = continuityNotes; self.engine = engine; self.modelName = modelName
    }
}

/// A fictional gathering planned once and then told from each attendee's perspective (DestinySync).
public struct SharedEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var date: DayStamp
    public var title: String
    public var location: String
    public var attendeeCharacterIDs: [UUID]
    public var premise: String
    public var outcome: String
    public var dialogueBeats: [String]
    public var timelineID: String = TimelineID.main
    public var basedOnRealPlanID: UUID?
    public var createdAt: Date
    public var isFictional: Bool = true
    public init(date: DayStamp, title: String, location: String, attendeeCharacterIDs: [UUID], premise: String, outcome: String,
                dialogueBeats: [String], createdAt: Date) {
        self.date = date; self.title = title; self.location = location; self.attendeeCharacterIDs = attendeeCharacterIDs
        self.premise = premise; self.outcome = outcome; self.dialogueBeats = dialogueBeats; self.createdAt = createdAt
    }
}

/// ZMF Ripple Effect: how a fictional development travels between books.
public struct RippleLink: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var date: DayStamp
    public var originCollectionID: UUID
    public var affectedCollectionIDs: [UUID]
    public var characterID: UUID?
    public var sharedEventID: UUID?
    public var note: String
    public var isFictional: Bool = true
    public init(date: DayStamp, originCollectionID: UUID, affectedCollectionIDs: [UUID], characterID: UUID? = nil, sharedEventID: UUID? = nil, note: String) {
        self.date = date; self.originCollectionID = originCollectionID; self.affectedCollectionIDs = affectedCollectionIDs
        self.characterID = characterID; self.sharedEventID = sharedEventID; self.note = note
    }
}

public struct Bookmark: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var chapterID: UUID
    public var createdAt: Date = Date()
    public var note: String = ""
    public init(chapterID: UUID, note: String = "") { self.chapterID = chapterID; self.note = note }
}

public struct ReadingProgress: Codable, Hashable, Sendable {
    public var lastChapterID: UUID?
    public var lastPage: Int = 0
    public var readChapterIDs: Set<UUID> = []
    public var history: [ReadingHistoryItem] = []
    public init() {}
}

public struct ReadingHistoryItem: Codable, Hashable, Sendable {
    public var chapterID: UUID
    public var openedAt: Date
    public init(chapterID: UUID, openedAt: Date) { self.chapterID = chapterID; self.openedAt = openedAt }
}

public enum ArcKind: String, Codable, CaseIterable, Sendable {
    case romance = "Romance", friendship = "Friendship", family = "Family", career = "Career", mystery = "Mystery", adventure = "Adventure"
}

/// A long-running storyline that develops over many chapters (ZMF Cupid & friends).
public struct StoryArc: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var collectionID: UUID
    public var kind: ArcKind
    public var characterIDs: [UUID]
    public var stage: Int = 0
    public var startedOn: DayStamp
    public var lastAdvancedOn: DayStamp
    public var notes: [String] = []
    public var isActive: Bool = true
    public init(collectionID: UUID, kind: ArcKind, characterIDs: [UUID], startedOn: DayStamp) {
        self.collectionID = collectionID; self.kind = kind; self.characterIDs = characterIDs
        self.startedOn = startedOn; self.lastAdvancedOn = startedOn
    }
}
