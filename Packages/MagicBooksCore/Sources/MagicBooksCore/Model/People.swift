import Foundation

/// Optional birth time. Never invented: absent means "unknown".
public struct BirthTime: Codable, Hashable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(hour: Int, minute: Int) { self.hour = hour; self.minute = minute }
    public var formatted: String { String(format: "%02d:%02d", hour, minute) }
}

public struct GeoPoint: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double // east positive
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
}

public struct Appearance: Codable, Hashable, Sendable {
    public var height: String = ""
    public var hairColor: String = ""
    public var eyeColor: String = ""
    public var physicalFeatures: String = ""
    public var clothingStyle: String = ""
    public init(height: String = "", hairColor: String = "", eyeColor: String = "", physicalFeatures: String = "", clothingStyle: String = "") {
        self.height = height; self.hairColor = hairColor; self.eyeColor = eyeColor
        self.physicalFeatures = physicalFeatures; self.clothingStyle = clothingStyle
    }

    /// The canonical description injected into every prompt so a character always looks the same.
    public var canonicalDescription: String {
        var parts: [String] = []
        if !height.isEmpty { parts.append("height \(height)") }
        if !hairColor.isEmpty { parts.append("\(hairColor) hair") }
        if !eyeColor.isEmpty { parts.append("\(eyeColor) eyes") }
        if !physicalFeatures.isEmpty { parts.append(physicalFeatures) }
        if !clothingStyle.isEmpty { parts.append("dresses in \(clothingStyle)") }
        return parts.isEmpty ? "appearance not specified (do not invent details)" : parts.joined(separator: "; ")
    }
}

public enum EvidenceSourceKind: String, Codable, CaseIterable, Sendable {
    case userEntered = "User-entered plan"
    case appleCalendar = "Apple Calendar (authorized)"
    case importedCalendar = "Imported calendar file"
    case routine = "Historical routine"
    case confirmedEvent = "Confirmed life event"
    case weather = "Public weather forecast"
    case publicEvent = "Public event calendar"
    case municipal = "Official municipal information"
    case seasonal = "Seasonal pattern"
    case educational = "Educational schedule"
    case career = "Career milestone"
    case journal = "Personal journal entry"
    case statistics = "Public statistics"
    case social = "Authorized social information"
    case anniversary = "Important anniversary"
    case astronomy = "Astronomical calculation"
}

public struct PlannedEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var title: String
    public var date: DayStamp
    public var endDate: DayStamp?
    public var location: String = ""
    public var notes: String = ""
    public var isTravel: Bool = false
    public var isPublic: Bool = false
    public var source: EvidenceSourceKind = .userEntered
    public var sourceReference: String = ""
    public init(id: UUID = UUID(), title: String, date: DayStamp, endDate: DayStamp? = nil, location: String = "", notes: String = "",
                isTravel: Bool = false, isPublic: Bool = false, source: EvidenceSourceKind = .userEntered, sourceReference: String = "") {
        self.id = id; self.title = title; self.date = date; self.endDate = endDate; self.location = location
        self.notes = notes; self.isTravel = isTravel; self.isPublic = isPublic; self.source = source; self.sourceReference = sourceReference
    }

    public func covers(_ day: DayStamp) -> Bool {
        day >= date && day <= (endDate ?? date)
    }
}

public struct Routine: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var title: String
    /// 1 = Sunday … 7 = Saturday.
    public var weekdays: [Int]
    public var timeOfDay: String = ""
    public var location: String = ""
    /// Observed outcomes recorded via the Reality Anchor: used for a frequency estimate.
    public var observedHappened: Int = 0
    public var observedMissed: Int = 0
    public init(id: UUID = UUID(), title: String, weekdays: [Int], timeOfDay: String = "", location: String = "") {
        self.id = id; self.title = title; self.weekdays = weekdays; self.timeOfDay = timeOfDay; self.location = location
    }
}

public struct JournalEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var date: DayStamp
    public var text: String
    public init(id: UUID = UUID(), date: DayStamp, text: String) { self.id = id; self.date = date; self.text = text }
}

public struct LifeEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var date: DayStamp
    public var title: String
    public var details: String = ""
    public init(id: UUID = UUID(), date: DayStamp, title: String, details: String = "") {
        self.id = id; self.date = date; self.title = title; self.details = details
    }
}

public struct Anniversary: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var title: String
    public var month: Int
    public var day: Int
    public var sinceYear: Int?
    public init(id: UUID = UUID(), title: String, month: Int, day: Int, sinceYear: Int? = nil) {
        self.id = id; self.title = title; self.month = month; self.day = day; self.sinceYear = sinceYear
    }
}

/// What the person (or their guardian) agreed to. Everything defaults to the conservative choice.
public struct Consent: Codable, Hashable, Sendable {
    public var consentConfirmed: Bool = false
    public var consentRecordedAt: Date?
    public var consentNote: String = ""
    public var allowCrossoverAppearances: Bool = true
    public var allowRomanceStorylines: Bool = false
    public var allowCalendarEvidence: Bool = false
    public var allowReferencePhotos: Bool = false
    public var allowAudiobook: Bool = true
    public init() {}
}

public struct Person: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var fullName: String
    public var birthDate: DayStamp
    public var birthTime: BirthTime?
    public var birthCity: String = ""
    public var birthCountry: String = ""
    public var birthLocation: GeoPoint?
    public var birthTimeZoneID: String?
    public var currentRegion: String = ""
    public var timeZoneID: String = TimeZone.current.identifier
    public var photoFileNames: [String] = []
    public var appearance = Appearance()
    public var pronouns: String = ""
    public var personality: String = ""
    public var interests: [String] = []
    public var hobbies: [String] = []
    public var education: String = ""
    public var career: String = ""
    public var ambitions: String = ""
    public var currentPlans: String = ""
    public var relationshipStatus: String = ""
    public var romanticPreferences: String = ""
    public var upcomingEvents: [PlannedEvent] = []
    public var journal: [JournalEntry] = []
    public var lifeEvents: [LifeEvent] = []
    public var anniversaries: [Anniversary] = []
    public var routines: [Routine] = []
    public var consent = Consent()
    /// Synthetic test profiles are flagged so they never mix with real forecasts.
    public var isSynthetic: Bool = false
    public var accentHex: String = "C9A227"
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(id: UUID = UUID(), fullName: String, birthDate: DayStamp) {
        self.id = id; self.fullName = fullName; self.birthDate = birthDate
    }

    public var firstName: String { fullName.split(separator: " ").first.map(String.init) ?? fullName }

    public func age(on day: DayStamp) -> Int {
        var a = day.year - birthDate.year
        if (day.month, day.day) < (birthDate.month, birthDate.day) { a -= 1 }
        return a
    }

    /// Romance is only written for consenting adults.
    public func romanceAllowed(on day: DayStamp) -> Bool {
        consent.allowRomanceStorylines && age(on: day) >= 18
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
}
