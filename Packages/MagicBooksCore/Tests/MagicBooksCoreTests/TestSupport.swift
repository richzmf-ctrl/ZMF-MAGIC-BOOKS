import Foundation
@testable import MagicBooksCore

/// A scripted stand-in for the language model, used ONLY by automated tests so the
/// pipeline can be exercised deterministically. It is labelled `.testDouble` and is
/// never shipped as an engine. Genuine inference is tested in MagicBooksLlama.
final class ScriptedTestModel: LanguageModel, @unchecked Sendable {
    let displayName = "ScriptedTestModel (test double, not AI)"
    let engineKind = EngineKind.testDouble
    let contextTokens = 4096
    private let lock = NSLock()
    private(set) var prompts: [(DestinyAgent, String)] = []
    private var characterCounter = 0
    /// Throw a cancellation on the Nth novel-writing call (1-based), once.
    var failOnWritingCall: Int?
    private var writingCalls = 0
    /// Simulates a small model that never produces usable JSON (every structured reply is prose).
    var brokenStructuredOutput = false
    /// Throws a temporary "busy" error on the first call.
    var busyOnce = false
    /// Declines the first prose request (like a safety guardrail) so the gentle retry is exercised.
    var refuseFirstProse = false

    func generate(_ request: GenerationRequest, onToken: @escaping @Sendable (String) -> Void) async throws -> String {
        lock.lock()
        prompts.append((request.agent, request.prompt))
        let busy = busyOnce; busyOnce = false
        let refuse = refuseFirstProse && request.agent == .novelWriting
        if refuse { refuseFirstProse = false }
        lock.unlock()
        if busy { throw LanguageModelError.busy("rate limited (test)") }
        if refuse { throw LanguageModelError.refused("guardrail (test)") }
        if brokenStructuredOutput && request.expectsJSON { return "I'd love to help! Here is a lovely outline of the day full of wonder (test, not JSON)." }
        if brokenStructuredOutput && request.agent == .chapterOutline {
            return "1. Dawn breaks over the realm\n2. A letter with a wax seal arrives\n3. A walk to the old bridge\n4. Supper by the fire"
        }
        let out = try reply(request)
        onToken(out)
        return out
    }

    private func castNames(_ prompt: String) -> [String] {
        prompt.components(separatedBy: "\n").filter { $0.hasPrefix("- ") && $0.contains("[") }.compactMap { line in
            line.dropFirst(2).components(separatedBy: " [").first
        }
    }

    private func reply(_ r: GenerationRequest) throws -> String {
        switch r.agent {
        case .forecasting:
            let keys = r.prompt.components(separatedBy: "\n").filter { $0.hasPrefix("key=") }.map { line -> String in
                let k = line.dropFirst(4).components(separatedBy: ": ").first ?? ""
                return "{\"key\": \"\(k)\", \"text\": \"It is likely that this goes ahead (test phrasing).\"}"
            }
            return "Sure! ```json\n{\"items\": [\(keys.joined(separator: ","))]}\n```"
        case .chapterOutline:
            return """
            {"beats": ["Morning light over the town", "A message arrives", "An encounter at the cafe", "A choice is made", "Evening reflection"],
             "fictionalScenarios": [{"text": "A stranger returns a lost scarf (test scenario).", "category": "New acquaintances"}],
             "alternativeOutcomes": ["The gathering is cancelled.", "Plans change at the last minute."]}
            """
        case .characterCreation:
            lock.lock(); characterCounter += 1; let n = characterCounter; lock.unlock()
            let names = ["Juniper Vale", "Rowan Ashby", "Marisol Quint", "Theo Lark", "Ines Calloway", "Dorian Fell"]
            return """
            {"name": "\(names[(n - 1) % names.count])", "age": 27, "hair": "chestnut curls", "eyes": "grey-green", "height": "5'9\\"", "face": "freckles, dimpled smile",
             "clothing": "vintage wool coats", "personality": "wry and kind", "interests": ["jazz"], "career": "bookbinder", "education": "art school",
             "hobbies": ["ice skating"], "background": "Moved to town last spring.", "role": "new friend", "meeting": "at the market", "arc": "from stranger to confidant"}
            """
        case .sharedUniverse:
            return """
            {"title": "The Lantern Walk", "location": "Riverside Park", "premise": "Friends gather for a winter lantern walk. Snow begins to fall.", "outcome": "A promise is made to meet again.", "beats": ["lanterns are lit", "a toast", "a shared secret"]}
            """
        case .novelWriting, .dialogue, .alternativeFuture:
            lock.lock(); writingCalls += 1; let call = writingCalls; lock.unlock()
            if let f = failOnWritingCall, call == f { failOnWritingCall = nil; throw CancellationError() }
            let names = castNames(r.prompt).joined(separator: " and ")
            var scene = ""
            if let range = r.prompt.range(of: "Shared scene (keep these facts identical): ") {
                scene = String(r.prompt[range.upperBound...].prefix(while: { $0 != "." }))
            }
            let sentence = "\(names) walked through the evening \(scene.isEmpty ? "" : "at \(scene) ")and talked about everything that had happened (test prose)."
            return Array(repeating: sentence, count: 30).joined(separator: " ")
        case .editing:
            if r.prompt.range(of: "reply with JSON", options: .caseInsensitive) != nil {
                return "{\"title\": \"Snow and Promises\", \"summary\": \"SUMMARY-MARKER: the friends met and made a promise.\", \"hook\": \"A letter waits.\"}"
            }
            return "Synopsis: the friends keep their promises (test)."
        case .publishing:
            return "{\"title\": \"Winter Lanterns\", \"subtitle\": \"A test volume\"}"
        default:
            return "{}"
        }
    }
}

enum Fixtures {
    static func clock(_ iso: String, hour: Int = 9) -> TestClock {
        let d = DayStamp(iso)!
        return TestClock(DayStamp.calendar(TimeZone(identifier: "UTC")!).date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: hour))!)
    }

    static func person(_ name: String, born: String, romance: Bool = true) -> Person {
        var p = Person(fullName: name, birthDate: DayStamp(born)!)
        p.timeZoneID = "UTC"
        p.isSynthetic = true
        p.consent.consentConfirmed = true
        p.consent.allowRomanceStorylines = romance
        p.appearance = Appearance(height: "5'10\"", hairColor: "dark brown", eyeColor: "hazel", physicalFeatures: "", clothingStyle: "smart casual")
        p.interests = ["music", "film"]
        return p
    }
}
