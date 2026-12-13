import Foundation

// Structured replies requested from the local model.

struct OutlineReply: Decodable {
    var beats: [String]
    var fictionalScenarios: [FictionalScenario]?
    var alternativeOutcomes: [String]?
    struct FictionalScenario: Decodable { var text: String; var category: String? }
}

struct PhrasedForecasts: Decodable {
    var items: [Item]
    struct Item: Decodable { var key: String; var text: String }
}

struct CharacterReply: Decodable {
    var name: String
    var age: Int?
    var hair: String?
    var eyes: String?
    var height: String?
    var face: String?
    var clothing: String?
    var personality: String?
    var interests: [String]?
    var career: String?
    var education: String?
    var hobbies: [String]?
    var background: String?
    var role: String?
    var meeting: String?
    var arc: String?
}

struct SharedEventReply: Decodable {
    var title: String
    var location: String
    var premise: String
    var outcome: String
    var beats: [String]?
}

struct EditorReply: Decodable {
    var title: String
    var summary: String
    var hook: String?
}

struct VolumeReply: Decodable {
    var title: String
    var subtitle: String
}

enum Prompts {
    static func castBlock(_ cast: [CharacterRecord]) -> String {
        cast.prefix(7).map { "- " + $0.bibleEntry }.joined(separator: "\n")
    }

    static func outline(person: Person, day: DayStamp, chapterNumber: Int, genres: (Genre, Genre), themes: [String], storySoFar: String,
                        previous: String, cast: [CharacterRecord], forecasts: [ForecastCandidate], shared: SharedEvent?, arcs: [String],
                        retrospective: Bool, wantFiction: Int) -> String {
        """
        Plan chapter \(chapterNumber) of \(person.firstName)'s daily novel. Story date: \(day.weekdayName), \(day.longFormatted).
        Genre: \(genres.0.rawValue), with notes of \(genres.1.rawValue).
        \(retrospective ? "This date has already passed: treat everything as fiction / reconstruction." : "")
        Story so far: \(storySoFar.isEmpty ? "This is the very beginning." : storySoFar)
        Previous chapter: \(previous.isEmpty ? "None." : previous)
        Cast (use these exact names and looks):
        \(castBlock(cast))
        Symbolic themes: \(themes.joined(separator: "; "))
        Possible real-life anchors for today (keep them hedged):
        \(forecasts.filter { $0.layer == .evidenceForecast }.map { "- \($0.baseText)" }.joined(separator: "\n").ifEmpty("- none recorded"))
        \(shared.map { "Shared scene everyone must agree on: \($0.title) at \($0.location). \($0.premise) Outcome: \($0.outcome)" } ?? "")
        Story arcs to advance gently: \(arcs.joined(separator: "; ").ifEmpty("none"))
        Reply with JSON: {"beats": [4 to 6 short beat strings], "fictionalScenarios": [\(wantFiction) objects like {"text": "an imagined event for today", "category": "Romance|Friendship|Family|Career|Everyday adventures|..."}], "alternativeOutcomes": [2 short alternative outcomes for the day's key moment]}
        """
    }

    static func phraseForecasts(person: Person, day: DayStamp, items: [ForecastCandidate]) -> String {
        """
        Rewrite each evidence item for \(person.firstName) on \(day.longFormatted) as one hedged, checkable forecast sentence (use words like "likely", "may", "could").
        Do not add facts, numbers, places or people that are not in the item.
        \(items.map { "key=\($0.key): \($0.baseText)" }.joined(separator: "\n"))
        Reply with JSON: {"items": [{"key": "...", "text": "..."}]}
        """
    }

    static func character(protagonist: Person, day: DayStamp, role: String, avoidNames: [String], setting: String) -> String {
        """
        Invent one fictional person who could plausibly enter \(protagonist.firstName)'s life around \(day.longFormatted) in \(setting.ifEmpty("their hometown")).
        Narrative role: \(role).
        \(protagonist.firstName) is about \(protagonist.age(on: day)); interests: \(protagonist.interests.joined(separator: ", ").ifEmpty("not specified")).
        The name must be ordinary and must not be any of: \(avoidNames.joined(separator: ", ").ifEmpty("-")).
        Reply with JSON: {"name": "First Last", "age": number, "hair": "", "eyes": "", "height": "", "face": "", "clothing": "", "personality": "", "interests": [""], "career": "", "education": "", "hobbies": [""], "background": "one sentence", "role": "\(role)", "meeting": "how they might meet", "arc": "how they could develop over months"}
        """
    }

    static func sharedEvent(day: DayStamp, attendees: [CharacterRecord], relation: String, basedOn: PlannedEvent?, season: String) -> String {
        """
        Plan one fictional shared scene on \(day.weekdayName), \(day.longFormatted) (\(season)).
        Attendees: \(attendees.map { $0.name }.joined(separator: ", ")) (\(relation)).
        \(basedOn.map { "It is inspired by their recorded plan “\($0.title)”\($0.location.isEmpty ? "" : " at \($0.location)"), but the details are imagined." } ?? "Invent a believable gathering.")
        Reply with JSON: {"title": "", "location": "", "premise": "two sentences", "outcome": "one sentence", "beats": ["3 short beats that every perspective must include"]}
        """
    }

    static func section(person: Person, day: DayStamp, chapterNumber: Int, sectionIndex: Int, sectionCount: Int, words: Int, genres: (Genre, Genre),
                        storySoFar: String, previous: String, cast: [CharacterRecord], beats: [String], weave: [String], shared: SharedEvent?,
                        themes: [String], soFarInChapter: String, romanceAllowed: Bool) -> String {
        let isLast = sectionIndex == sectionCount - 1
        return """
        Novel: the daily saga of \(person.fullName). Chapter \(chapterNumber), \(day.weekdayName) \(day.longFormatted). Part \(sectionIndex + 1) of \(sectionCount).
        Genre: \(genres.0.rawValue) with \(genres.1.rawValue).
        Story so far: \(storySoFar.ifEmpty("The saga begins today."))
        Last chapter: \(previous.ifEmpty("None — this is chapter one."))
        Cast (exact names and appearances; never change them):
        \(castBlock(cast))
        Symbolic mood: \(themes.prefix(3).joined(separator: "; "))
        \(shared.map { "Shared scene (keep these facts identical): \($0.title) at \($0.location). \($0.premise) It ends: \($0.outcome) Must include: \($0.dialogueBeats.joined(separator: " / "))" } ?? "")
        Weave in naturally (as possibilities, never certainties): \(weave.joined(separator: " | ").ifEmpty("nothing specific"))
        \(soFarInChapter.isEmpty ? "" : "Earlier in this chapter: \(soFarInChapter)")
        Beats for this part: \(beats.joined(separator: " → "))
        \(romanceAllowed ? "Romance should build slowly and respectfully." : "Do not write romance for \(person.firstName); focus on friendship, family, ambition and adventure.")
        Write about \(words) words of polished prose with dialogue. \(isLast ? "End with a quiet cliffhanger that invites tomorrow's chapter." : "Stop at a natural scene break.") Output only the prose.
        """
    }

    static func editor(chapterNumber: Int, narrative: String) -> String {
        """
        Read this chapter \(chapterNumber) and reply with JSON {"title": "an evocative chapter title of 2-6 words", "summary": "3 sentences recording what happened, who appeared and any open threads", "hook": "one sentence on the cliffhanger"}.
        Chapter:
        \(TextTools.truncate(narrative, maxWords: 1400))
        """
    }

    static func condense(storySoFar: String, newSummary: String) -> String {
        """
        Merge these into one story-so-far synopsis of at most 120 words. Keep names, relationships and unresolved threads.
        Existing synopsis: \(storySoFar.ifEmpty("(empty)"))
        Newest chapter: \(newSummary)
        Reply with the synopsis only.
        """
    }

    static func volume(person: Person, number: Int, range: ClosedRange<DayStamp>, genre: Genre, synopsis: String) -> String {
        """
        Name Book \(number) of \(person.firstName)'s saga, covering \(range.lowerBound.longFormatted) – \(range.upperBound.longFormatted). Mood: \(genre.rawValue).
        Story so far: \(synopsis.ifEmpty("a new beginning"))
        Reply with JSON {"title": "an elegant 2-5 word book title", "subtitle": "a short subtitle"}.
        """
    }

    static func alternative(person: Person, day: DayStamp, original: Chapter, branch: String, words: Int, cast: [CharacterRecord]) -> String {
        """
        Alternative timeline for \(person.fullName) on \(day.longFormatted). In the main timeline: \(original.summary)
        In THIS timeline: \(branch)
        Cast: \(castBlock(cast))
        Write about \(words) words of prose showing how the day unfolds differently. Output only the prose.
        """
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : self }
}
