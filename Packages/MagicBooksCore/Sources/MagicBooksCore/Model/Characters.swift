import Foundation

/// CharacterDNA classifications.
public enum CharacterKind: String, Codable, CaseIterable, Sendable {
    /// A registered, consenting real person.
    case registeredPerson = "Existing real person"
    /// A registered person used in a hypothetical crossover with someone they have not met.
    case potentialEncounter = "Potential real encounter"
    /// An invented person. Never the identity or face of anyone the user will meet.
    case unwrittenFuture = "Unwritten future character"
}

public struct ChapterRef: Codable, Hashable, Sendable {
    public var chapterID: UUID
    public var collectionID: UUID
    public var storyDate: DayStamp
    public init(chapterID: UUID, collectionID: UUID, storyDate: DayStamp) {
        self.chapterID = chapterID; self.collectionID = collectionID; self.storyDate = storyDate
    }
}

public struct CharacterRecord: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var kind: CharacterKind
    /// Set when the character mirrors a registered person.
    public var personID: UUID?
    public var name: String
    public var approximateAge: Int?
    public var fictionalBirthDate: DayStamp?
    public var appearance = Appearance()
    public var facialFeatures: String = ""
    public var personality: String = ""
    public var interests: [String] = []
    public var career: String = ""
    public var education: String = ""
    public var hobbies: [String] = []
    public var background: String = ""
    public var narrativeRole: String = ""
    public var meetingCircumstances: String = ""
    public var developmentArc: String = ""
    /// Seed for the procedural portrait so the face is stable everywhere.
    public var portraitSeed: UInt64 = UInt64.random(in: 1...UInt64.max)
    public var introducedIn: ChapterRef?
    public var appearances: [ChapterRef] = []
    public var createdAt: Date = Date()

    public init(id: UUID = UUID(), kind: CharacterKind, personID: UUID? = nil, name: String) {
        self.id = id; self.kind = kind; self.personID = personID; self.name = name
    }

    public var isFictional: Bool { kind == .unwrittenFuture }

    /// The continuity "bible" line used in prompts.
    public var bibleEntry: String {
        var s = "\(name) [\(kind == .unwrittenFuture ? "FICTIONAL" : "REAL, consenting")]"
        if let a = approximateAge { s += ", about \(a)" }
        s += ". Appearance: \(appearance.canonicalDescription)"
        if !facialFeatures.isEmpty { s += "; face: \(facialFeatures)" }
        if !personality.isEmpty { s += ". Personality: \(personality)" }
        if !career.isEmpty { s += ". Work: \(career)" }
        if !narrativeRole.isEmpty { s += ". Role: \(narrativeRole)" }
        return s
    }
}

public enum RelationType: String, Codable, CaseIterable, Sendable {
    case parent = "Parent"
    case child = "Child"
    case sibling = "Sibling"
    case extendedFamily = "Extended family"
    case bestFriend = "Best friend"
    case friend = "Friend"
    case coworker = "Coworker"
    case classmate = "Classmate"
    case acquaintance = "Acquaintance"
    case partner = "Partner"
    case formerPartner = "Former partner"
    case neighbor = "Neighbor"
    case fictionalFriend = "Fictional future friend"
    case fictionalRomanticInterest = "Fictional romantic interest"
    case recurringSupporting = "Recurring supporting character"

    public var isFamily: Bool { [.parent, .child, .sibling, .extendedFamily].contains(self) }
    public var isRomantic: Bool { [.partner, .formerPartner, .fictionalRomanticInterest].contains(self) }

    /// The reciprocal type for symmetric display.
    public var inverse: RelationType {
        switch self {
        case .parent: return .child
        case .child: return .parent
        default: return self
        }
    }
}

/// Documented (real, user-confirmed) vs fictional (exists only in the novels).
public enum RelationNature: String, Codable, Sendable {
    case documented = "Documented real-world relationship"
    case fictional = "Fictional narrative relationship"
}

public struct Relationship: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var fromCharacterID: UUID
    public var toCharacterID: UUID
    public var type: RelationType
    public var nature: RelationNature
    public var since: DayStamp?
    public var note: String = ""
    public var timelineID: String = TimelineID.main
    public init(id: UUID = UUID(), from: UUID, to: UUID, type: RelationType, nature: RelationNature, since: DayStamp? = nil, note: String = "") {
        self.id = id; self.fromCharacterID = from; self.toCharacterID = to; self.type = type; self.nature = nature
        self.since = since; self.note = note
    }

    public func involves(_ c: UUID) -> Bool { fromCharacterID == c || toCharacterID == c }
    public func other(than c: UUID) -> UUID { fromCharacterID == c ? toCharacterID : fromCharacterID }
}

public enum TimelineID {
    public static let main = "main"
    public static func alternative(_ base: UUID, _ letter: String) -> String { "alt-\(base.uuidString.prefix(8))-\(letter)" }
}
