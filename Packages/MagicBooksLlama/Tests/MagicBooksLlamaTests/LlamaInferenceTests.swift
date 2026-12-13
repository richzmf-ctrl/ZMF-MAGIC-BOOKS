import XCTest
import MagicBooksCore
@testable import MagicBooksLlama

/// Genuine offline inference with a real GGUF model (acceptance items 4, 27).
/// Set MAGICBOOKS_TEST_GGUF to a local .gguf path; CI downloads a small Apache-2.0 model first.
final class LlamaInferenceTests: XCTestCase {
    var modelPath: String? { ProcessInfo.processInfo.environment["MAGICBOOKS_TEST_GGUF"] }
    var options: LlamaEngine.LoadOptions {
        var o = LlamaEngine.LoadOptions()
        // Hosted CI VMs may not expose a Metal GPU.
        let env = ProcessInfo.processInfo.environment
        if env["MAGICBOOKS_CPU_ONLY"] == "1" { o.gpuLayers = 0 }
        if let t = env["MAGICBOOKS_THREADS"].flatMap(Int32.init), t > 0 { o.threads = t }
        print("LLAMA OPTIONS gpuLayers:", o.gpuLayers, "threads:", o.threads)
        return o
    }

    func testGenuineGenerationAndJSON() async throws {
        guard let path = modelPath else { throw XCTSkip("MAGICBOOKS_TEST_GGUF not set") }
        let engine = try LlamaEngine(path: path, displayName: "CI model", options: options)
        XCTAssertGreaterThan(engine.parameterCount, 0)
        let prose = try await engine.generate(GenerationRequest(agent: .novelWriting, system: DestinyAgent.novelWriting.systemPrompt,
                                                                prompt: "Write two sentences about a lantern-lit library at midnight.", maxTokens: 80)) { _ in }
        print("GENUINE OUTPUT:", prose)
        XCTAssertGreaterThan(TextTools.wordCount(prose), 5)
        let json = try await engine.generate(GenerationRequest(agent: .editing, system: DestinyAgent.editing.systemPrompt,
                                                               prompt: "Reply with JSON {\"title\": \"a short chapter title\"}.", maxTokens: 60, temperature: 0.2, expectsJSON: true)) { _ in }
        print("GENUINE JSON:", json)
        XCTAssertNotNil(JSONExtraction.firstJSONObject(in: json))
        let bench = try await engine.benchmark(tokens: 32)
        print("BENCHMARK prompt tok/s:", bench.promptTPS, "gen tok/s:", bench.genTPS)
    }

    func testRealModelWritesChapterOne() async throws {
        guard let path = modelPath else { throw XCTSkip("MAGICBOOKS_TEST_GGUF not set") }
        let lm = try LlamaEngine(path: path, displayName: "CI model", options: options)
        let clock = TestClock(DayStamp("2026-12-13")!.startDate(in: TimeZone(identifier: "UTC")!).addingTimeInterval(9 * 3600))
        let engine = DestinyEngine(store: InMemoryStore(), clock: clock)
        await engine.setTestMode(true)
        var p = Person(fullName: "Avery Synthwood", birthDate: DayStamp("1998-04-03")!)
        p.isSynthetic = true; p.timeZoneID = "UTC"; p.consent.consentConfirmed = true
        p.upcomingEvents = [PlannedEvent(title: "Winter concert rehearsal", date: DayStamp("2026-12-15")!)]
        let col = await engine.register(p)
        await engine.mutate { $0.settings.chapterLength = .quick; $0.settings.vaultBufferDays = 2 }
        await engine.setModel(lm)
        _ = await engine.planVault()
        _ = await engine.runQueue(maxJobs: 1)
        let s = await engine.state
        let job = s.jobs.first
        if let err = job?.lastError { print("JOB LOG:", job?.log ?? [], err) }
        let ch = try XCTUnwrap(s.chapter(collectionID: col.id, date: DayStamp("2026-12-15")!), "Chapter One should be written by the real model")
        print("CHAPTER ONE:", ch.title, "\n", ch.narrative)
        XCTAssertEqual(ch.engine, .llamaCpp)
        XCTAssertTrue((1...5).contains(ch.predictionIDs.count))
        XCTAssertGreaterThan(ch.wordCount, 100)
    }
}
