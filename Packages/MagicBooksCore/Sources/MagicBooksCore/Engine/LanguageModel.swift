import Foundation

public struct GenerationRequest: Sendable {
    public var agent: DestinyAgent
    public var system: String
    public var prompt: String
    public var maxTokens: Int
    public var temperature: Double
    /// When true the caller expects a single JSON object and will parse it.
    public var expectsJSON: Bool
    public init(agent: DestinyAgent, system: String, prompt: String, maxTokens: Int, temperature: Double = 0.8, expectsJSON: Bool = false) {
        self.agent = agent; self.system = system; self.prompt = prompt; self.maxTokens = maxTokens
        self.temperature = temperature; self.expectsJSON = expectsJSON
    }
}

public enum LanguageModelError: Error, LocalizedError, Sendable {
    case notLoaded
    case unavailable(String)
    case generationFailed(String)
    case cancelled
    /// Temporary: the model is rate-limited, busy or its assets are not ready. Retry later; not counted as a failure.
    case busy(String)
    /// The model declined the request (e.g. a safety guardrail). A gentler prompt may succeed.
    case refused(String)
    public var isTransient: Bool { if case .busy = self { return true }; return false }
    public var errorDescription: String? {
        switch self {
        case .busy(let s): return "The storyteller is busy right now (\(s)). It will try again shortly."
        case .refused(let s): return "The storyteller declined this passage (\(s))."
        case .notLoaded: return "No local language model is loaded."
        case .unavailable(let s): return "Model unavailable: \(s)"
        case .generationFailed(let s): return "Generation failed: \(s)"
        case .cancelled: return "Generation cancelled."
        }
    }
}

/// A genuine local language model shared by every J.A.R.V.I.S. agent.
/// Implementations: Apple Foundation Models (iOS 26+) and llama.cpp GGUF. Tests use a clearly-labelled double.
public protocol LanguageModel: AnyObject, Sendable {
    var displayName: String { get }
    var engineKind: EngineKind { get }
    /// Context window in tokens; prompts are budgeted against it.
    var contextTokens: Int { get }
    func generate(_ request: GenerationRequest, onToken: @escaping @Sendable (String) -> Void) async throws -> String
}

/// The 20 logical agents. They share one model through role prompts (LLM agents)
/// or run deterministic tools (calculation, timeline and verification agents).
public enum DestinyAgent: String, CaseIterable, Codable, Sendable {
    case chiefCoordinator = "Chief Destiny Coordinator"
    case evidenceResearch = "Evidence Research Agent"
    case astronomicalCalculation = "Astronomical Calculation Agent"
    case horoscopeInterpretation = "Horoscope Interpretation Agent"
    case forecasting = "Forecasting Agent"
    case alternativeFuture = "Alternative Future Agent"
    case genreSelection = "Genre Selection Agent"
    case romanceDevelopment = "Romance Development Agent"
    case friendshipDevelopment = "Friendship Development Agent"
    case characterCreation = "Character Creation Agent"
    case characterContinuity = "Character Continuity Agent"
    case sharedUniverse = "Shared Universe Agent"
    case timelineManagement = "Timeline Management Agent"
    case chapterOutline = "Chapter Outline Agent"
    case novelWriting = "Novel Writing Agent"
    case dialogue = "Dialogue Agent"
    case editing = "Editing Agent"
    case sourceVerification = "Source Verification Agent"
    case predictionEvaluation = "Prediction Evaluation Agent"
    case publishing = "Publishing Agent"

    public enum Mode: String, Sendable { case languageModel = "Local language model", tool = "Deterministic tool", hybrid = "Tool + language model" }

    public var mode: Mode {
        switch self {
        case .astronomicalCalculation, .timelineManagement, .sourceVerification, .predictionEvaluation, .evidenceResearch, .genreSelection:
            return .tool
        case .chiefCoordinator, .characterContinuity, .publishing, .romanceDevelopment, .friendshipDevelopment:
            return .hybrid
        default:
            return .languageModel
        }
    }

    public var responsibility: String {
        switch self {
        case .chiefCoordinator: return "Runs the 22-step production cycle and the persistent queue."
        case .evidenceResearch: return "Collects authorized plans, routines, calendar items, journal entries and confirmed events."
        case .astronomicalCalculation: return "Computes planetary positions, phases, retrogrades and eclipses for the story date."
        case .horoscopeInterpretation: return "Turns the sky into symbolic creative themes."
        case .forecasting: return "Phrases one to five predictions strictly from the evidence provided."
        case .alternativeFuture: return "Imagines alternative outcomes and timeline branches."
        case .genreSelection: return "Weights genres from themes, events, history and interests."
        case .romanceDevelopment: return "Paces slow-burn romance arcs for consenting adults only."
        case .friendshipDevelopment: return "Develops friendships and documented relationships."
        case .characterCreation: return "Invents fictional future characters with a full CharacterDNA."
        case .characterContinuity: return "Keeps names and appearances identical across all books."
        case .sharedUniverse: return "Plans shared events once, before any perspective is written."
        case .timelineManagement: return "Maintains the master chronology and alternative timelines."
        case .chapterOutline: return "Builds the beat outline and fictional scenarios."
        case .novelWriting: return "Writes the chapter prose section by section."
        case .dialogue: return "Shapes natural dialogue inside the prose pass."
        case .editing: return "Titles, summarizes and checks the chapter."
        case .sourceVerification: return "Rejects any prediction whose source is not a stored record."
        case .predictionEvaluation: return "Scores verified outcomes against simple baselines."
        case .publishing: return "Hashes, archives and publishes the chapter and volume."
        }
    }

    /// Role prompt for agents that call the language model.
    public var systemPrompt: String {
        let base = "You are the \(rawValue) inside ZMF Magic Books, an on-device fiction studio. Write original prose. Never copy existing novels or franchises. Never claim to see the future or guarantee real-world outcomes. Never state that a real person has secret feelings or will become someone's partner."
        switch self {
        case .forecasting:
            return base + " You rewrite evidence items as short, hedged, checkable forecasts. Use only the evidence given; do not invent sources, numbers or probabilities. Reply with JSON only."
        case .chapterOutline:
            return base + " You plan one chapter of a continuing daily novel as a short beat outline. Reply with JSON only."
        case .characterCreation:
            return base + " You invent a plausible FICTIONAL person. They must not be a real or famous person. Reply with JSON only."
        case .sharedUniverse:
            return base + " You plan one fictional shared scene attended by several characters so every book can tell it consistently. Reply with JSON only."
        case .novelWriting, .dialogue:
            return StoryStyle.novel.writerPrompt
        case .alternativeFuture:
            return "You are a novelist exploring an alternative timeline of an ongoing daily novel. Write only story prose. It is clearly fiction."
        case .horoscopeInterpretation:
            return base + " You write warm, symbolic horoscope interpretations and always treat astrology as a creative lens, not science."
        default:
            return base
        }
    }

}
