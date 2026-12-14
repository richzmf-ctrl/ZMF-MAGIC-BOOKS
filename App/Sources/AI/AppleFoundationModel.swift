import Foundation
import MagicBooksCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device foundation model (iOS 26+, Apple Intelligence devices such as iPhone 16 Pro).
/// Free, private and offline once Apple Intelligence is enabled — no download required.
enum AppleIntelligence {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static var statusText: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return "Available on this iPhone"
            case .unavailable(let reason): return "Unavailable: \(String(describing: reason))"
            @unknown default: return "Unknown availability"
            }
        }
        return "Requires iOS 26 or later"
        #else
        return "Not included in this build (needs the iOS 26 SDK)"
        #endif
    }

    static func makeModel() -> LanguageModel? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isAvailable { return AppleFoundationModelEngine() }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
final class AppleFoundationModelEngine: LanguageModel, @unchecked Sendable {
    let displayName = "Apple Intelligence on-device model"
    let engineKind = EngineKind.appleFoundationModels
    let contextTokens = 4096

    func generate(_ request: GenerationRequest, onToken: @escaping @Sendable (String) -> Void) async throws -> String {
        do {
            return try await attempt(request, prompt: Self.fit(request), onToken: onToken)
        } catch let e as LanguageModelError {
            throw e
        } catch {
            let kind = Self.classify(error)
            switch kind {
            case .tooLong:
                // Retry once with a much tighter prompt (keeps the instructions at the end).
                do { return try await attempt(request, prompt: Self.fit(request, budgetScale: 0.5), onToken: onToken) }
                catch { throw Self.map(error) }
            default:
                throw Self.map(error)
            }
        }
    }

    private func attempt(_ request: GenerationRequest, prompt: String, onToken: @escaping @Sendable (String) -> Void) async throws -> String {
        // A fresh session per agent call keeps agents independent and within the context window.
        let session = LanguageModelSession(instructions: request.system)
        let options = GenerationOptions(temperature: request.temperature, maximumResponseTokens: Self.responseBudget(request))
        if request.expectsJSON {
            return try await session.respond(to: prompt, options: options).content
        }
        // Stream prose so the storybook can show the ink appearing.
        var text = ""
        for try await snapshot in session.streamResponse(to: prompt, options: options) {
            let current = snapshot.content
            if current.count > text.count, current.hasPrefix(text) {
                onToken(String(current.dropFirst(text.count)))
            } else if current != text {
                onToken("")
            }
            text = current
        }
        return text
    }

    // MARK: budgeting (≈3.5 characters per token; the window holds instructions + prompt + reply)

    static func responseBudget(_ r: GenerationRequest) -> Int { min(r.maxTokens, 1400) }

    static func fit(_ r: GenerationRequest, budgetScale: Double = 1) -> String {
        let windowChars = Int(Double(4096 - responseBudget(r) - 150) * 3.5 * budgetScale)
        let available = max(800, windowChars - r.system.count)
        guard r.prompt.count > available else { return r.prompt }
        // Keep the start (who/when) and the end (what to write now); trim the middle (history, cast details).
        let head = r.prompt.prefix(available / 3)
        let tail = r.prompt.suffix(available - head.count - 5)
        return String(head) + "\n…\n" + String(tail)
    }

    // MARK: errors

    enum Kind { case tooLong, refused, busy, other }

    static func classify(_ error: Error) -> Kind {
        let d = String(describing: error).lowercased() + " " + error.localizedDescription.lowercased()
        if d.contains("exceededcontextwindow") || d.contains("context window") { return .tooLong }
        if d.contains("guardrail") || d.contains("refusal") || d.contains("unsafe") || d.contains("sensitive") { return .refused }
        if d.contains("ratelimit") || d.contains("rate limit") || d.contains("concurrent") || d.contains("assetsunavailable")
            || d.contains("assets") || d.contains("busy") || d.contains("background") { return .busy }
        return .other
    }

    static func map(_ error: Error) -> LanguageModelError {
        if error is CancellationError { return .cancelled }
        switch classify(error) {
        case .busy: return .busy(error.localizedDescription)
        case .refused: return .refused(error.localizedDescription)
        case .tooLong: return .generationFailed("prompt too long for Apple Intelligence (\(error.localizedDescription))")
        case .other: return .generationFailed(error.localizedDescription)
        }
    }
}
#endif
