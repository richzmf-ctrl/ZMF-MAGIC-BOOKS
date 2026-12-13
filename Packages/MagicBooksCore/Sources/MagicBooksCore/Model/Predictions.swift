import Foundation

/// The Three Layers of Destiny.
public enum PredictionLayer: String, Codable, CaseIterable, Sendable {
    case evidenceForecast = "Layer One — Evidence-Based Forecast"
    case horoscope = "Layer Two — Horoscope Interpretation"
    case unwritten = "Layer Three — Unwritten Future"

    public var shortName: String {
        switch self {
        case .evidenceForecast: return "Evidence"
        case .horoscope: return "Horoscope"
        case .unwritten: return "Fiction"
        }
    }

    public var disclaimer: String {
        switch self {
        case .evidenceForecast: return "A possibility grounded in the listed evidence. Not a certainty."
        case .horoscope: return "A symbolic, creative interpretation of astrology. Not a scientifically validated prediction."
        case .unwritten: return "Invented for the novel. Not a prediction about real people."
        }
    }

    /// Only Layer One is scored for factual accuracy.
    public var countsTowardAccuracy: Bool { self == .evidenceForecast }
}

public enum PredictionCategory: String, Codable, CaseIterable, Sendable {
    case romance = "Romance", friendship = "Friendship", family = "Family", career = "Career", education = "Education"
    case travel = "Travel", entertainment = "Entertainment", achievements = "Personal achievements"
    case newAcquaintances = "New acquaintances", social = "Social opportunities", milestones = "Life milestones"
    case everydayAdventures = "Everyday adventures", unexpectedOpportunities = "Unexpected opportunities"
    case personalGrowth = "Personal growth", creativeProjects = "Creative projects", celebrations = "Celebrations"
    case reunions = "Reunions", newBeginnings = "New beginnings", lifestyle = "Lifestyle changes"
    case decisions = "Important decisions", holidays = "Holidays", invitations = "Invitations", hobbies = "Hobbies"
    case performances = "Performances", community = "Community events", collaborations = "Collaborations"
    case familyGatherings = "Family gatherings", discoveries = "Personal discoveries"
    case relationshipMilestones = "Relationship milestones", planChanges = "Changes to existing plans"

    /// Loose keyword matching used when classifying plan titles and model output.
    public static func infer(from text: String) -> PredictionCategory {
        let t = text.lowercased()
        let table: [(PredictionCategory, [String])] = [
            (.holidays, ["christmas", "hanukkah", "holiday", "new year", "thanksgiving", "eid", "diwali", "kwanzaa"]),
            (.familyGatherings, ["family dinner", "family gathering", "reunion with family", "grandparents"]),
            (.celebrations, ["birthday", "party", "celebrat", "anniversary", "wedding"]),
            (.travel, ["flight", "trip", "travel", "airport", "vacation", "hotel", "drive to"]),
            (.career, ["work", "meeting", "interview", "shift", "office", "promotion", "deadline", "job"]),
            (.education, ["class", "exam", "school", "lecture", "semester", "course", "study"]),
            (.performances, ["concert", "recital", "performance", "show", "gig", "play"]),
            (.entertainment, ["movie", "film", "game night", "theater", "festival"]),
            (.community, ["volunteer", "community", "market", "parade", "church", "town"]),
            (.hobbies, ["practice", "gym", "run", "hike", "paint", "knit", "garden", "game"]),
            (.friendship, ["friend", "hang out", "coffee with"]),
            (.romance, ["date", "romantic"]),
            (.collaborations, ["project with", "collaborat", "team"]),
            (.creativeProjects, ["write", "record", "design", "draw", "compose", "film project"]),
            (.decisions, ["decide", "decision", "choose"]),
            (.newBeginnings, ["first day", "start", "move", "new "]),
        ]
        for (cat, keys) in table where keys.contains(where: { t.contains($0) }) { return cat }
        return .everydayAdventures
    }
}

public enum OutcomeStatus: String, Codable, CaseIterable, Sendable {
    case pending = "Pending"
    case confirmed = "Confirmed"
    case partiallyConfirmed = "Partially confirmed"
    case incorrect = "Incorrect"
    case unresolved = "Unresolved"
    case canceled = "Event canceled"
    case tooVague = "Too vague to evaluate"
    case fictional = "Fictional scenario"

    /// Score for accuracy (nil = excluded). Vague matches are never counted as hits.
    public var score: Double? {
        switch self {
        case .confirmed: return 1
        case .partiallyConfirmed: return 0.5
        case .incorrect: return 0
        default: return nil
        }
    }
}

public enum ForecastMethod: String, Codable, Sendable {
    case plannedEvent = "Documented plan"
    case routineFrequency = "Routine frequency (Laplace-smoothed)"
    case anniversary = "Recurring anniversary"
    case seasonal = "Seasonal pattern"
    case astrologicalTheme = "Astrological theme (symbolic)"
    case narrativeInvention = "Narrative invention"
    case modelSuggestion = "Language-model suggestion from listed evidence"
}

public struct EvidenceItem: Codable, Hashable, Sendable {
    public var source: EvidenceSourceKind
    public var summary: String
    public var reference: String
    public var observedAt: Date?
    public init(source: EvidenceSourceKind, summary: String, reference: String, observedAt: Date? = nil) {
        self.source = source; self.summary = summary; self.reference = reference; self.observedAt = observedAt
    }
}

public struct Prediction: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var personID: UUID
    public var chapterID: UUID?
    public var createdAt: Date
    public var expectedDate: DayStamp
    public var rangeStart: DayStamp
    public var rangeEnd: DayStamp
    public var category: PredictionCategory
    public var text: String
    public var layer: PredictionLayer
    public var method: ForecastMethod
    public var evidence: [EvidenceItem]
    public var assumptions: [String]
    public var uncertainty: String
    /// Only set when a defensible statistical method produced it.
    public var probability: Double?
    public var probabilityBasis: String?
    public var alternatives: [String]
    public var verificationCriteria: String
    public var status: OutcomeStatus
    public var outcomeNote: String = ""
    public var verifiedAt: Date?
    /// Later revisions. The original `text` is never overwritten.
    public var revisions: [PredictionRevision] = []
    /// True when created on/after its expected date — never an advance forecast.
    public var isRetrospective: Bool
    public var isTestData: Bool
    public var modelName: String

    public init(personID: UUID, createdAt: Date, expectedDate: DayStamp, category: PredictionCategory, text: String,
                layer: PredictionLayer, method: ForecastMethod, evidence: [EvidenceItem], assumptions: [String], uncertainty: String,
                probability: Double? = nil, probabilityBasis: String? = nil, alternatives: [String], verificationCriteria: String,
                isRetrospective: Bool, isTestData: Bool, modelName: String) {
        self.personID = personID; self.createdAt = createdAt; self.expectedDate = expectedDate
        self.rangeStart = expectedDate; self.rangeEnd = expectedDate; self.category = category; self.text = text
        self.layer = layer; self.method = method; self.evidence = evidence; self.assumptions = assumptions
        self.uncertainty = uncertainty; self.probability = probability; self.probabilityBasis = probabilityBasis
        self.alternatives = alternatives; self.verificationCriteria = verificationCriteria
        self.status = layer == .unwritten ? .fictional : .pending
        self.isRetrospective = isRetrospective; self.isTestData = isTestData; self.modelName = modelName
    }

    /// Canonical, order-stable content for hashing in the Destiny Archive.
    public var canonicalContent: String {
        [id.uuidString, personID.uuidString, createdAt.iso8601, expectedDate.iso, rangeStart.iso, rangeEnd.iso,
         category.rawValue, layer.rawValue, method.rawValue, text,
         evidence.map { "\($0.source.rawValue)|\($0.summary)|\($0.reference)" }.joined(separator: ";"),
         assumptions.joined(separator: ";"), uncertainty, probability.map { String($0) } ?? "-",
         alternatives.joined(separator: ";"), verificationCriteria, modelName].joined(separator: "\u{1F}")
    }
}

/// Reality Anchor: what actually happened, as recorded by the user.
public struct ConfirmedEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var personID: UUID
    public var date: DayStamp
    public var text: String
    public var linkedPredictionID: UUID?
    public var recordedAt: Date
    public init(personID: UUID, date: DayStamp, text: String, linkedPredictionID: UUID?, recordedAt: Date) {
        self.personID = personID; self.date = date; self.text = text; self.linkedPredictionID = linkedPredictionID; self.recordedAt = recordedAt
    }
}

public struct PredictionRevision: Codable, Hashable, Sendable {
    public var revisedAt: Date
    public var text: String
    public var reason: String
    public init(revisedAt: Date, text: String, reason: String) { self.revisedAt = revisedAt; self.text = text; self.reason = reason }
}
