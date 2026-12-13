import Foundation
import MagicBooksCore
import llama

/// Genuine on-device inference over a quantized GGUF model with llama.cpp (Metal on iPhone).
///
/// * Chat formatting uses the template embedded in the GGUF.
/// * Prompt caching: the KV cache is reused for the longest common token prefix between calls
///   (agent system prompts and cast bibles repeat a lot).
/// * Structured outputs: JSON requests are constrained with a GBNF JSON grammar.
/// * Streaming, cancellation and a context-window guard are supported.
public final class LlamaEngine: LanguageModel, @unchecked Sendable {
    public let displayName: String
    public let engineKind = EngineKind.llamaCpp
    public let contextTokens: Int
    public let modelPath: String

    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private var cached: [llama_token] = []
    private let queue = DispatchQueue(label: "com.zmf.magicbooks.llama", qos: .userInitiated)
    private let flagLock = NSLock()
    private var cancelFlag = false
    private let batchSize: Int32 = 512

    public struct LoadOptions: Sendable {
        public var contextTokens: Int = 4096
        public var gpuLayers: Int32 = 99
        public var threads: Int32 = Int32(max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        public init() {}
    }

    public static func backendInit() {
        struct Once { static let done: Void = { llama_backend_init() }() }
        _ = Once.done
    }

    public init(path: String, displayName: String, options: LoadOptions = LoadOptions()) throws {
        Self.backendInit()
        self.modelPath = path
        self.displayName = displayName
        var mp = llama_model_default_params()
        #if targetEnvironment(simulator)
        mp.n_gpu_layers = 0
        #else
        mp.n_gpu_layers = options.gpuLayers
        #endif
        guard let m = llama_model_load_from_file(path, mp) else {
            throw LanguageModelError.unavailable("Could not load GGUF at \(URL(fileURLWithPath: path).lastPathComponent)")
        }
        let trained = Int(llama_model_n_ctx_train(m))
        let nctx = trained > 0 ? min(options.contextTokens, trained) : options.contextTokens
        var cp = llama_context_default_params()
        cp.n_ctx = UInt32(nctx)
        cp.n_batch = UInt32(batchSize)
        cp.n_ubatch = UInt32(batchSize)
        cp.n_threads = options.threads
        cp.n_threads_batch = options.threads
        guard let c = llama_init_from_model(m, cp) else {
            llama_model_free(m)
            throw LanguageModelError.unavailable("Could not create a context (not enough memory?)")
        }
        model = m
        ctx = c
        vocab = llama_model_get_vocab(m)
        contextTokens = Int(llama_n_ctx(c))
    }

    deinit { unload() }

    public func unload() {
        queue.sync {
            if let c = ctx { llama_free(c) }
            if let m = model { llama_model_free(m) }
            ctx = nil; model = nil; vocab = nil; cached = []
        }
    }

    public var parameterCount: UInt64 { model.map { llama_model_n_params($0) } ?? 0 }
    public var sizeBytes: UInt64 { model.map { llama_model_size($0) } ?? 0 }

    public var modelDescription: String {
        guard let m = model else { return "unloaded" }
        var buf = [CChar](repeating: 0, count: 256)
        _ = llama_model_desc(m, &buf, buf.count)
        return String(cString: buf)
    }

    private func setCancel(_ v: Bool) { flagLock.lock(); cancelFlag = v; flagLock.unlock() }
    private var isCancelled: Bool { flagLock.lock(); defer { flagLock.unlock() }; return cancelFlag }

    public func generate(_ request: GenerationRequest, onToken: @escaping @Sendable (String) -> Void) async throws -> String {
        setCancel(false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                queue.async {
                    do { cont.resume(returning: try self.generateSync(request, onToken: onToken)) }
                    catch { cont.resume(throwing: error) }
                }
            }
        } onCancel: {
            self.setCancel(true)
        }
    }

    // MARK: internals (run on `queue`)

    func formatChat(system: String, user: String) -> String {
        guard let m = model else { return user }
        let tmpl = llama_model_chat_template(m, nil)
        let roles = ["system", "user"], contents = [system, user]
        let cRoles = roles.map { strdup($0) }, cContents = contents.map { strdup($0) }
        defer { cRoles.forEach { free($0) }; cContents.forEach { free($0) } }
        var msgs = (0..<2).map { llama_chat_message(role: UnsafePointer(cRoles[$0]), content: UnsafePointer(cContents[$0])) }
        var buf = [CChar](repeating: 0, count: (system.utf8.count + user.utf8.count) * 2 + 512)
        var n = llama_chat_apply_template(tmpl, &msgs, msgs.count, true, &buf, Int32(buf.count))
        if n > Int32(buf.count) {
            buf = [CChar](repeating: 0, count: Int(n) + 1)
            n = llama_chat_apply_template(tmpl, &msgs, msgs.count, true, &buf, Int32(buf.count))
        }
        guard n > 0 else {
            // Model has no recognised template: use a neutral instruction format.
            return "### System:\n\(system)\n\n### User:\n\(user)\n\n### Assistant:\n"
        }
        let bytes = buf.prefix(Int(n)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    func tokenize(_ text: String, addSpecial: Bool) -> [llama_token] {
        guard let v = vocab else { return [] }
        let len = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(len) + 16)
        var n = llama_tokenize(v, text, len, &tokens, Int32(tokens.count), addSpecial, true)
        if n < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-n))
            n = llama_tokenize(v, text, len, &tokens, Int32(tokens.count), addSpecial, true)
        }
        return Array(tokens.prefix(Int(max(0, n))))
    }

    func piece(_ t: llama_token) -> [UInt8] {
        guard let v = vocab else { return [] }
        var buf = [CChar](repeating: 0, count: 64)
        var n = llama_token_to_piece(v, t, &buf, Int32(buf.count), 0, false)
        if n < 0 {
            buf = [CChar](repeating: 0, count: Int(-n))
            n = llama_token_to_piece(v, t, &buf, Int32(buf.count), 0, false)
        }
        return buf.prefix(Int(max(0, n))).map { UInt8(bitPattern: $0) }
    }

    @discardableResult
    func decode(_ tokens: [llama_token]) -> Int32 {
        guard let c = ctx else { return -1 }
        var i = 0
        while i < tokens.count {
            let end = min(tokens.count, i + Int(batchSize))
            var slice = Array(tokens[i..<end])
            let rc = slice.withUnsafeMutableBufferPointer { buf in
                llama_decode(c, llama_batch_get_one(buf.baseAddress, Int32(buf.count)))
            }
            if rc != 0 { return rc }
            i = end
        }
        return 0
    }

    static let jsonGrammar = #"""
    root   ::= object
    value  ::= object | array | string | number | ("true" | "false" | "null") ws
    object ::= "{" ws ( string ":" ws value ("," ws string ":" ws value)* )? "}" ws
    array  ::= "[" ws ( value ("," ws value)* )? "]" ws
    string ::= "\"" ( [^"\\\x7F\x00-\x1F] | "\\" (["\\bfnrt] | "u" [0-9a-fA-F]{4}) )* "\"" ws
    number ::= ("-"? ([0-9] | [1-9] [0-9]{0,15})) ("." [0-9]+)? ([eE] [-+]? [0-9] [1-9]{0,15})? ws
    ws     ::= | " " | "\n" [ \t]{0,20}
    """#

    func generateSync(_ request: GenerationRequest, onToken: @escaping @Sendable (String) -> Void) throws -> String {
        guard let c = ctx, let v = vocab else { throw LanguageModelError.notLoaded }
        let prompt = formatChat(system: request.system, user: request.prompt)
        var tokens = tokenize(prompt, addSpecial: true)
        guard !tokens.isEmpty else { throw LanguageModelError.generationFailed("empty prompt") }
        let nctx = Int(llama_n_ctx(c))
        if tokens.count > nctx - 64 {
            throw LanguageModelError.generationFailed("prompt of \(tokens.count) tokens exceeds the \(nctx)-token context")
        }
        let budget = min(request.maxTokens, nctx - tokens.count - 8)

        // Prompt caching: reuse the KV cache for the shared prefix.
        var common = 0
        while common < min(cached.count, tokens.count) && cached[common] == tokens[common] { common += 1 }
        if common == tokens.count { common -= 1 } // need at least one token to produce logits
        let mem = llama_get_memory(c)
        if common < cached.count {
            if !llama_memory_seq_rm(mem, 0, Int32(common), -1) {
                llama_memory_clear(mem, true)
                common = 0
            }
        }
        let fresh = Array(tokens[common...])
        if decode(fresh) != 0 {
            llama_memory_clear(mem, true)
            cached = []
            if decode(tokens) != 0 { throw LanguageModelError.generationFailed("prompt decode failed") }
        }
        cached = tokens

        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())
        defer { llama_sampler_free(chain) }
        if request.expectsJSON, let g = llama_sampler_init_grammar(v, Self.jsonGrammar, "root") {
            llama_sampler_chain_add(chain, g)
        }
        llama_sampler_chain_add(chain, llama_sampler_init_penalties(llama_vocab_n_tokens(v), 64, 1.1, 0.0, 0.0))
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(40))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(0.95, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_min_p(0.05, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(Float(request.temperature)))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max - 1)))

        var output = [UInt8]()
        var pending = [UInt8]()
        for _ in 0..<max(0, budget) {
            if isCancelled { throw LanguageModelError.cancelled }
            let t = llama_sampler_sample(chain, c, -1)
            if llama_vocab_is_eog(v, t) { break }
            pending += piece(t)
            // Emit only complete UTF-8 sequences.
            if let s = String(bytes: pending, encoding: .utf8) {
                output += pending
                pending.removeAll()
                onToken(s)
            }
            cached.append(t)
            if decode([t]) != 0 { break }
            if cached.count >= nctx - 2 { break }
        }
        output += pending
        return String(decoding: output, as: UTF8.self)
    }

    /// Tokens-per-second benchmark (prompt processing + generation).
    public func benchmark(tokens n: Int = 64) async throws -> (promptTPS: Double, genTPS: Double) {
        let prompt = String(repeating: "The library hums softly at midnight. ", count: 20)
        final class Counter: @unchecked Sendable { let lock = NSLock(); var first: Date?; var count = 0 }
        let k = Counter()
        let t0 = Date()
        _ = try await generate(GenerationRequest(agent: .novelWriting, system: "You are a novelist.", prompt: prompt + "Continue the story.", maxTokens: n, temperature: 0.7)) { _ in
            k.lock.lock(); if k.first == nil { k.first = Date() }; k.count += 1; k.lock.unlock()
        }
        let first = k.first ?? Date()
        let promptTime = first.timeIntervalSince(t0)
        let genTime = Date().timeIntervalSince(first)
        let promptTokens = Double(queue.sync { tokenize(prompt, addSpecial: true).count })
        return (promptTokens / max(promptTime, 0.001), Double(max(k.count - 1, 0)) / max(genTime, 0.001))
    }
}
