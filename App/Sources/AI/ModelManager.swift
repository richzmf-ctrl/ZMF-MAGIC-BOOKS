import Foundation
import CryptoKit
import UIKit
import MagicBooksCore
import MagicBooksLlama
import os

struct ModelSpec: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let parameters: String
    let quantization: String
    let approxSizeGB: Double
    let url: URL?
    let license: String
    let minDeviceRAMGB: Double
    /// Publisher-supplied SHA-256 when known. When nil, the hash is computed on download and shown for manual comparison.
    let expectedSHA256: String?
    let notes: String

    static let appleID = "apple-foundation-model"

    /// The free model offered by "Wake the Storyteller": the 3B Llama on 8 GB iPhones (e.g. iPhone 16 Pro), the 1.5B Qwen otherwise.
    static var recommendedDownloadID: String {
        ProcessInfo.processInfo.physicalMemory >= 7_000_000_000 ? "llama-3.2-3b-instruct-q4_k_m" : "qwen2.5-1.5b-instruct-q4_k_m"
    }

    static let catalog: [ModelSpec] = [
        ModelSpec(id: appleID, name: "Apple Intelligence on-device model", parameters: "≈3B", quantization: "Apple-optimised",
                  approxSizeGB: 0, url: nil, license: "Apple system model (no download)", minDeviceRAMGB: 8, expectedSHA256: nil,
                  notes: "Built into iOS 26 on Apple Intelligence devices such as iPhone 16 Pro. No download."),
        ModelSpec(id: "qwen2.5-1.5b-instruct-q4_k_m", name: "Qwen2.5 1.5B Instruct", parameters: "1.5B", quantization: "Q4_K_M",
                  approxSizeGB: 1.1, url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"),
                  license: "Apache-2.0", minDeviceRAMGB: 4, expectedSHA256: nil, notes: "Good JSON discipline; the CI inference test uses this model."),
        ModelSpec(id: "llama-3.2-1b-instruct-q4_k_m", name: "Llama 3.2 1B Instruct", parameters: "1.2B", quantization: "Q4_K_M",
                  approxSizeGB: 0.8, url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf"),
                  license: "Llama 3.2 Community License", minDeviceRAMGB: 4, expectedSHA256: nil, notes: "Fastest candidate; lighter prose."),
        ModelSpec(id: "smollm2-1.7b-instruct-q4_k_m", name: "SmolLM2 1.7B Instruct", parameters: "1.7B", quantization: "Q4_K_M",
                  approxSizeGB: 1.1, url: URL(string: "https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct-GGUF/resolve/main/smollm2-1.7b-instruct-q4_k_m.gguf"),
                  license: "Apache-2.0", minDeviceRAMGB: 4, expectedSHA256: nil, notes: "Fully open weights and data."),
        ModelSpec(id: "gemma-2-2b-it-q4_k_m", name: "Gemma 2 2B Instruct", parameters: "2.6B", quantization: "Q4_K_M",
                  approxSizeGB: 1.7, url: URL(string: "https://huggingface.co/bartowski/gemma-2-2b-it-GGUF/resolve/main/gemma-2-2b-it-Q4_K_M.gguf"),
                  license: "Gemma Terms of Use", minDeviceRAMGB: 6, expectedSHA256: nil, notes: "Rich prose; slower."),
        ModelSpec(id: "llama-3.2-3b-instruct-q4_k_m", name: "Llama 3.2 3B Instruct", parameters: "3.2B", quantization: "Q4_K_M",
                  approxSizeGB: 2.0, url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf"),
                  license: "Llama 3.2 Community License", minDeviceRAMGB: 8, expectedSHA256: nil, notes: "Best quality candidate for iPhone 16 Pro (8 GB)."),
        ModelSpec(id: "qwen2.5-3b-instruct-q4_k_m", name: "Qwen2.5 3B Instruct", parameters: "3.1B", quantization: "Q4_K_M",
                  approxSizeGB: 2.1, url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf"),
                  license: "Qwen Research License (non-commercial)", minDeviceRAMGB: 8, expectedSHA256: nil, notes: "Optional larger model; check the licence."),
    ]
}

struct InstalledModel: Identifiable, Codable, Hashable {
    var id: String
    var displayName: String
    var fileName: String
    var sizeBytes: Int64
    var sha256: String
    var expectedSHA256: String?
    var installedAt: Date
    var imported: Bool
    var license: String
    var lastBenchmark: String?
    var checksumMatches: Bool? { expectedSHA256.map { $0.lowercased() == sha256.lowercased() } }
}

@MainActor
final class ModelManager: ObservableObject {
    enum LoadState: Equatable { case idle, loading(String), loaded(String), failed(String) }

    @Published private(set) var installed: [InstalledModel] = []
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var loadState: LoadState = .idle
    @Published var lastError: String?
    @Published private(set) var memorySnapshot = MemorySnapshot.current()

    private var tasks: [String: Task<Void, Never>] = [:]
    /// Called after a model is downloaded or imported and verified (the app switches to it if none is active).
    var onInstalled: ((String) -> Void)?
    private(set) var activeEngine: LanguageModel?

    static var directory: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = d
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? v.setResourceValues(rv)
        return d
    }
    private var manifestURL: URL { Self.directory.appendingPathComponent("installed.json") }

    init() {
        if let d = try? Data(contentsOf: manifestURL), let list = try? JSONDecoder().decode([InstalledModel].self, from: d) {
            installed = list.filter { FileManager.default.fileExists(atPath: Self.directory.appendingPathComponent($0.fileName).path) }
        }
    }

    private func saveManifest() {
        if let d = try? JSONEncoder().encode(installed) { try? d.write(to: manifestURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    // MARK: hardware

    struct MemorySnapshot: Equatable {
        var physicalGB: Double
        var availableToAppMB: Double
        var thermal: String
        var lowPower: Bool
        var freeDiskGB: Double

        static func current() -> MemorySnapshot {
            let avail = Double(os_proc_available_memory()) / 1_048_576
            let thermal: String
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: thermal = "Nominal"; case .fair: thermal = "Fair"; case .serious: thermal = "Serious"; case .critical: thermal = "Critical"
            @unknown default: thermal = "Unknown"
            }
            let free = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).flatMap { $0 } ?? 0
            return MemorySnapshot(physicalGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824, availableToAppMB: avail,
                                  thermal: thermal, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, freeDiskGB: Double(free) / 1_073_741_824)
        }
    }

    func refreshMemory() { memorySnapshot = .current() }

    func compatibility(_ spec: ModelSpec) -> (ok: Bool, note: String) {
        let m = MemorySnapshot.current()
        if spec.id == ModelSpec.appleID { return (AppleIntelligence.isAvailable, AppleIntelligence.statusText) }
        if m.physicalGB + 0.5 < spec.minDeviceRAMGB { return (false, String(format: "Needs ~%.0f GB RAM; this device has %.1f GB", spec.minDeviceRAMGB, m.physicalGB)) }
        if m.freeDiskGB < spec.approxSizeGB + 0.5 { return (false, String(format: "Needs %.1f GB free storage", spec.approxSizeGB + 0.5)) }
        return (true, String(format: "Compatible · ~%.1f GB download", spec.approxSizeGB))
    }

    var totalStorageBytes: Int64 { installed.map(\.sizeBytes).reduce(0, +) }

    // MARK: download / import

    func download(_ spec: ModelSpec, maxStorageGB: Double) {
        guard let url = spec.url, tasks[spec.id] == nil else { return }
        if Double(totalStorageBytes) / 1_073_741_824 + spec.approxSizeGB > maxStorageGB {
            lastError = "Storage limit (\(Int(maxStorageGB)) GB) would be exceeded. Raise it in Settings or delete a model."
            return
        }
        progress[spec.id] = 0
        tasks[spec.id] = Task { [weak self] in
            do {
                var req = URLRequest(url: url)
                if let token = Keychain.get("hf_token"), !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                let delegate = DownloadProgress { p in Task { @MainActor in self?.progress[spec.id] = p } }
                let (tmp, response) = try await URLSession.shared.download(for: req, delegate: delegate)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                }
                let dest = Self.directory.appendingPathComponent("\(spec.id).gguf")
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                try await self?.register(file: dest, id: spec.id, name: spec.name, license: spec.license, expected: spec.expectedSHA256, imported: false)
                NotificationService.shared.post(id: "model-\(spec.id)", title: "Model ready", body: "\(spec.name) finished downloading and was verified.")
                await MainActor.run { self?.onInstalled?(spec.id) }
            } catch {
                await MainActor.run { self?.lastError = "Download failed: \(error.localizedDescription)" }
            }
            await MainActor.run { self?.progress[spec.id] = nil; self?.tasks[spec.id] = nil }
        }
    }

    func cancelDownload(_ id: String) { tasks[id]?.cancel(); tasks[id] = nil; progress[id] = nil }

    func importModel(from url: URL) {
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let id = "imported-" + url.deletingPathExtension().lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "-")
                let dest = Self.directory.appendingPathComponent("\(id).gguf")
                try? FileManager.default.removeItem(at: dest)
                progress[id] = 0
                try FileManager.default.copyItem(at: url, to: dest)
                try await register(file: dest, id: id, name: url.deletingPathExtension().lastPathComponent, license: "User-supplied (check the licence)", expected: nil, imported: true)
                progress[id] = nil
                onInstalled?(id)
            } catch {
                lastError = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private func register(file: URL, id: String, name: String, license: String, expected: String?, imported: Bool) async throws {
        let (hash, size, magicOK) = try await Task.detached(priority: .utility) { () -> (String, Int64, Bool) in
            let h = try FileHasher.sha256(of: file)
            let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
            let fh = try FileHandle(forReadingFrom: file)
            let magic = try fh.read(upToCount: 4) ?? Data()
            try fh.close()
            return (h, size, magic == Data("GGUF".utf8))
        }.value
        guard magicOK else {
            try? FileManager.default.removeItem(at: file)
            throw NSError(domain: "ZMF", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not a GGUF model file."])
        }
        if let e = expected, e.lowercased() != hash.lowercased() {
            try? FileManager.default.removeItem(at: file)
            throw NSError(domain: "ZMF", code: 2, userInfo: [NSLocalizedDescriptionKey: "Checksum mismatch — file deleted."])
        }
        installed.removeAll { $0.id == id }
        installed.append(InstalledModel(id: id, displayName: name, fileName: file.lastPathComponent, sizeBytes: size, sha256: hash,
                                        expectedSHA256: expected, installedAt: Date(), imported: imported, license: license))
        saveManifest()
    }

    func reverify(_ m: InstalledModel) async -> Bool {
        let file = Self.directory.appendingPathComponent(m.fileName)
        let h = try? await Task.detached { try FileHasher.sha256(of: file) }.value
        return h == m.sha256
    }

    func delete(_ m: InstalledModel) {
        if case .loaded(let n) = loadState, n == m.displayName { unload() }
        try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(m.fileName))
        installed.removeAll { $0.id == m.id }
        saveManifest()
    }

    // MARK: activation

    func unload() {
        (activeEngine as? LlamaEngine)?.unload()
        activeEngine = nil
        loadState = .idle
    }

    /// Loads a model (sequentially — only one model in memory at a time).
    func activate(id: String) async -> LanguageModel? {
        unload()
        if id == ModelSpec.appleID {
            guard let m = AppleIntelligence.makeModel() else { loadState = .failed(AppleIntelligence.statusText); return nil }
            activeEngine = m
            loadState = .loaded(m.displayName)
            return m
        }
        guard let m = installed.first(where: { $0.id == id }) else { loadState = .failed("Model not installed"); return nil }
        loadState = .loading(m.displayName)
        let path = Self.directory.appendingPathComponent(m.fileName).path
        let name = m.displayName
        do {
            let engine = try await Task.detached(priority: .userInitiated) { try LlamaEngine(path: path, displayName: name) }.value
            activeEngine = engine
            loadState = .loaded(name)
            refreshMemory()
            return engine
        } catch {
            loadState = .failed(error.localizedDescription)
            return nil
        }
    }

    func benchmark(_ m: InstalledModel) async {
        guard let engine = activeEngine as? LlamaEngine, engine.displayName == m.displayName else {
            lastError = "Activate the model before benchmarking."
            return
        }
        let before = os_proc_available_memory()
        do {
            let r = try await engine.benchmark(tokens: 64)
            let after = os_proc_available_memory()
            let text = String(format: "%.0f prompt tok/s · %.1f gen tok/s · model %.2f GB · free app memory %.0f→%.0f MB",
                              r.promptTPS, r.genTPS, Double(engine.sizeBytes) / 1_073_741_824, Double(before) / 1_048_576, Double(after) / 1_048_576)
            if let i = installed.firstIndex(where: { $0.id == m.id }) { installed[i].lastBenchmark = text; saveManifest() }
        } catch {
            lastError = "Benchmark failed: \(error.localizedDescription)"
        }
        refreshMemory()
    }
}

final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double) -> Void
    init(_ f: @escaping @Sendable (Double) -> Void) { onProgress = f }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

enum FileHasher {
    /// Streams the file through SHA-256 in 8 MB chunks (models are gigabytes).
    static func sha256(of url: URL) throws -> String {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        var hasher = SHA256()
        while let chunk = try fh.read(upToCount: 8 * 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
