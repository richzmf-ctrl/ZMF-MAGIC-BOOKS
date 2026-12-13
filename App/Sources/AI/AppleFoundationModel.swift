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
        // A fresh session per agent call keeps agents independent and within the context window.
        let session = LanguageModelSession(instructions: request.system)
        let options = GenerationOptions(temperature: request.temperature, maximumResponseTokens: request.maxTokens)
        do {
            let response = try await session.respond(to: request.prompt, options: options)
            let text = response.content
            onToken(text)
            return text
        } catch is CancellationError {
            throw LanguageModelError.cancelled
        } catch {
            throw LanguageModelError.generationFailed(error.localizedDescription)
        }
    }
}
#endif
