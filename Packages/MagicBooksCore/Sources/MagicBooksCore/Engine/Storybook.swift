import Foundation

/// How the book tells each day's chapter.
public enum StoryStyle: String, Codable, CaseIterable, Sendable {
    /// A living, self-writing storybook: an enchanted narrator retells the person's days as an original fairy tale.
    case storybook = "Living storybook (fairy-tale voice)"
    /// A contemporary novel voice.
    case novel = "Modern novel"

    public var writerPrompt: String {
        switch self {
        case .storybook:
            return """
            You are an enchanted storybook that writes itself, one chapter for every day of a person's life. \
            You narrate like a classic fairy-tale storybook read aloud by candlelight: a warm, wise narrator; lyrical, vivid and gently magical; \
            ordinary moments become small quests, kindnesses become enchantments, and the weather, stars and seasons feel alive. \
            The people keep their real first names and are reimagined as heroes of an ORIGINAL fairy-tale realm that you invent and keep consistent. \
            Never use characters, places, names or plots from existing films, TV series, books or fairy-tale adaptations. \
            Include natural dialogue. Write only story prose, past tense, third person. \
            This is a story, not a prophecy: never claim real events will happen and never state what a real person secretly feels.
            """
        case .novel:
            return "You are a gifted novelist writing an original, elegant modern ensemble saga with warmth, wit, cinematic detail and natural dialogue. You continue an ongoing daily novel; respect everything that already happened. Write only story prose in the past tense, third person. Never copy existing novels. Never present imagined events as facts about real people."
        }
    }
}

/// Deterministic storybook flavour (no model needed): the realm each series is set in and each hero's epithet.
public enum Storybook {
    static let realmFirst = ["Ever", "Moon", "Silver", "Briar", "Lantern", "Star", "Amber", "Willow", "Thistle", "Glass", "Ember", "Cloud"]
    static let realmLast = ["mere", "hollow", "vale", "reach", "wick", "haven", "glen", "fall", "mark", "brook", "crest", "wood"]

    /// The original fairy-tale realm a series lives in, stable for the life of the collection.
    public static func realm(for collectionID: UUID) -> String {
        var rng = SeededRandom(string: collectionID.uuidString)
        let a = realmFirst[Int(rng.next() % UInt64(realmFirst.count))]
        let b = realmLast[Int(rng.next() % UInt64(realmLast.count))]
        return "the Kingdom of \(a)\(b)"
    }

    /// A storybook epithet drawn from the person's sun sign (symbolic only).
    public static func epithet(for sign: ZodiacSign?) -> String {
        switch sign {
        case .aries?: return "the Brave"
        case .taurus?: return "the Steadfast"
        case .gemini?: return "the Quick-Witted"
        case .cancer?: return "the Tender-Hearted"
        case .leo?: return "the Lionhearted"
        case .virgo?: return "the Wise"
        case .libra?: return "the Fair"
        case .scorpio?: return "the Unyielding"
        case .sagittarius?: return "the Wanderer"
        case .capricorn?: return "the Mountain-Climber"
        case .aquarius?: return "the Dreamer"
        case .pisces?: return "the Moon-Touched"
        case nil: return "the Unwritten"
        }
    }

    /// How the narrator opens a chapter.
    public static func openingDirection(chapterNumber: Int, sectionIndex: Int) -> String {
        guard sectionIndex == 0 else { return "Continue seamlessly from the earlier part of this chapter." }
        return chapterNumber == 1
            ? "Begin the very first chapter with the words \"Once upon a time\" and introduce the realm and the hero."
            : "Open with a storybook transition (for example \"When the sun rose over the realm the next morning…\") — do not start with \"Once upon a time\"."
    }
}
