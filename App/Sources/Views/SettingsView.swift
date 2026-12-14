import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import MagicBooksCore

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var audio: AudiobookPlayer
    @State private var testing = false
    @State private var testResult: String?

    func bind<T>(_ kp: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { app.settings[keyPath: kp] }, set: { v in app.update { $0.settings[keyPath: kp] = v } })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Local AI") {
                    NavigationLink { ModelManagerView() } label: { Label("Model Manager", systemImage: "cpu") }
                    Button { testing = true; testResult = nil; Task { testResult = await app.testStoryteller(); testing = false } } label: {
                        Label(testing ? "The storyteller is writing…" : "Test the storyteller", systemImage: "wand.and.stars")
                    }
                    .disabled(testing)
                    if let r = testResult { Text(r).font(.caption).textSelection(.enabled) }
                }
                Section("Story style") {
                    Picker("Voice", selection: bind(\.storyStyle)) { ForEach(StoryStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Text("Living storybook retells each day as an original fairy tale, with your people as its heroes. It applies to chapters written from now on; earlier chapters are never rewritten.").font(.caption2)
                }
                Section("Automation") {
                    DatePicker("Default story start", selection: Binding(get: { app.settings.defaultStoryStart.startDate(in: .current) },
                                                                        set: { d in app.update { $0.settings.defaultStoryStart = DayStamp(date: d) } }), displayedComponents: .date)
                    ForEach(app.state.collections) { c in
                        DatePicker("\(app.state.person(c.protagonistPersonID)?.firstName ?? "") starts", selection: Binding(
                            get: { c.startDate.startDate(in: .current) },
                            set: { d in app.update { s in if let i = s.collections.firstIndex(where: { $0.id == c.id }) { s.collections[i].startDate = DayStamp(date: d) } } }),
                                   displayedComponents: .date)
                            .disabled(!app.state.chapters(in: c.id).isEmpty)
                    }
                    Picker("Future Vault buffer", selection: bind(\.vaultBufferDays)) { ForEach(AppSettings.vaultOptions, id: \.self) { Text("\($0) day\($0 == 1 ? "" : "s")").tag($0) } }
                    Picker("Chapter length", selection: bind(\.chapterLength)) { ForEach(ChapterLength.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Stepper("Target generation time: \(app.settings.generationHour):00, day before", value: bind(\.generationHour), in: 0...23)
                    Toggle("Pause in Low Power Mode or when hot", isOn: bind(\.lowPowerPause))
                    Toggle("Ask daily to verify yesterday", isOn: bind(\.askToVerifyYesterday))
                    Toggle("Notifications", isOn: Binding(get: { app.settings.notificationsEnabled }, set: { v in
                        NotificationService.shared.enabled = v
                        app.update { $0.settings.notificationsEnabled = v }
                        if v { Task { _ = await NotificationService.shared.requestAuthorization() } }
                    }))
                    Text("Starting dates in the past produce retrospective chapters, clearly marked as fiction or reconstruction — never as advance predictions.").font(.caption2)
                }
                Section("Genre weighting (romance leads by default)") {
                    ForEach(Genre.Family.allCases, id: \.self) { f in
                        HStack {
                            Text(f.rawValue).font(.caption)
                            Slider(value: Binding(get: { app.settings.genreWeights[f.rawValue] ?? 0 }, set: { v in app.update { $0.settings.genreWeights[f.rawValue] = v } }), in: 0...0.8)
                        }
                    }
                    Text("The AI still picks each chapter's genre; romance is never written without consent or for minors.").font(.caption2)
                }
                Section("Appearance & reading") {
                    Picker("Reader mode", selection: bind(\.readerTheme)) { ForEach(ReaderTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Toggle("Celestial effects", isOn: bind(\.celestialEffects))
                    Toggle("Haptic feedback", isOn: Binding(get: { app.settings.hapticsEnabled }, set: { v in Haptics.enabled = v; app.update { $0.settings.hapticsEnabled = v } }))
                    Toggle("Hide predictions until story date", isOn: bind(\.hidePredictionsUntilStoryDate))
                }
                Section("Voice of Destiny") {
                    Picker("Narrator", selection: Binding(get: { app.settings.narratorVoiceIdentifier ?? "" }, set: { v in
                        audio.voiceIdentifier = v.isEmpty ? nil : v
                        app.update { $0.settings.narratorVoiceIdentifier = v.isEmpty ? nil : v }
                    })) {
                        Text("System default").tag("")
                        ForEach(AudiobookPlayer.voices, id: \.identifier) { v in Text("\(v.name) (\(v.language))\(v.quality == .enhanced || v.quality == .premium ? " ★" : "")").tag(v.identifier) }
                    }
                    Slider(value: Binding(get: { app.settings.speechRate }, set: { v in audio.rate = Float(v); app.update { $0.settings.speechRate = v } }), in: 0.3...0.6) { Text("Speed") }
                    Text("Download enhanced voices in iOS Settings › Accessibility › Spoken Content for richer offline narration.").font(.caption2)
                }
                Section("Privacy & security") {
                    Toggle("Face ID app lock", isOn: Binding(get: { app.settings.appLockEnabled }, set: { v in
                        Task { if await AppLock.authenticate() { app.update { $0.settings.appLockEnabled = v } } }
                    }))
                    NavigationLink("Backups, export & deletion") { DataManagementView() }
                    NavigationLink("Privacy statement") { PrivacyStatement() }
                }
                Section("About") {
                    Text("ZMF Magic Books V0.1.0 — The Living Book Update · ZMF Technologies").font(.caption)
                    NavigationLink("Known limitations") { LimitationsView() }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct ModelManagerView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var models: ModelManager
    @State private var importing = false
    @State private var token = Keychain.get("hf_token") ?? ""
    @State private var verifyResult: [String: Bool] = [:]

    var body: some View {
        List {
            Section("Status") {
                Text(stateText).font(.callout)
                let m = models.memorySnapshot
                Text(String(format: "Device RAM %.1f GB · available to app %.0f MB · thermal %@ · Low Power %@ · free disk %.1f GB",
                            m.physicalGB, m.availableToAppMB, m.thermal, m.lowPower ? "on" : "off", m.freeDiskGB)).font(.caption2)
                Text(String(format: "Models use %.2f GB of a %.0f GB limit", Double(models.totalStorageBytes) / 1_073_741_824, app.settings.maxModelStorageGB)).font(.caption2)
                Stepper("Storage limit \(Int(app.settings.maxModelStorageGB)) GB", value: Binding(get: { app.settings.maxModelStorageGB }, set: { v in app.update { $0.settings.maxModelStorageGB = v } }), in: 2...40)
                Button("Refresh") { models.refreshMemory() }
                if let e = models.lastError { Text(e).font(.caption).foregroundStyle(.orange) }
            }
            Section("Installed") {
                if AppleIntelligence.isAvailable {
                    modelRow(name: "Apple Intelligence on-device model", detail: "System model · no download", id: ModelSpec.appleID, installed: nil)
                }
                ForEach(models.installed) { m in modelRow(name: m.displayName, detail: detail(m), id: m.id, installed: m) }
                Button { importing = true } label: { Label("Import a .gguf model file", systemImage: "square.and.arrow.down") }
            }
            Section("Download (appropriately licensed)") {
                ForEach(ModelSpec.catalog.filter { $0.url != nil }) { spec in
                    let comp = models.compatibility(spec)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(spec.name) · \(spec.parameters) · \(spec.quantization)").font(.callout.weight(.semibold))
                        Text("\(spec.license) · ~\(String(format: "%.1f", spec.approxSizeGB)) GB · \(spec.notes)").font(.caption2)
                        Text(comp.note).font(.caption2).foregroundStyle(comp.ok ? Theme.emerald : .orange)
                        if let p = models.progress[spec.id] {
                            HStack { ProgressView(value: p); Button("Cancel") { models.cancelDownload(spec.id) }.font(.caption) }
                        } else if !models.installed.contains(where: { $0.id == spec.id }) {
                            Button("Download") { models.download(spec, maxStorageGB: app.settings.maxModelStorageGB) }.disabled(!comp.ok)
                        }
                    }
                }
                Text("Defaults are provisional: run Benchmark on your own iPhone to compare speed and memory, then choose. Apple Intelligence is preferred when available.").font(.caption2)
            }
            Section("Optional Hugging Face token (stored in the Keychain)") {
                SecureField("hf_… (only for gated models)", text: $token)
                Button("Save token") { Keychain.set(token, for: "hf_token") }
            }
        }
        .navigationTitle("Model Manager")
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "gguf") ?? .data, .data]) { r in
            if case .success(let url) = r { models.importModel(from: url) }
        }
        .onAppear { models.refreshMemory() }
    }

    var stateText: String {
        switch models.loadState {
        case .idle: return "No model loaded."
        case .loading(let n): return "Loading \(n)…"
        case .loaded(let n): return "Active: \(n)"
        case .failed(let e): return "Failed: \(e)"
        }
    }

    func detail(_ m: InstalledModel) -> String {
        var s = String(format: "%.2f GB · %@ · SHA-256 %@…", Double(m.sizeBytes) / 1_073_741_824, m.license, String(m.sha256.prefix(12)))
        if let ok = m.checksumMatches { s += ok ? " · checksum verified" : " · CHECKSUM MISMATCH" } else { s += " · compare the hash with the publisher's" }
        if let b = m.lastBenchmark { s += "\n\(b)" }
        return s
    }

    func modelRow(name: String, detail: String, id: String, installed: InstalledModel?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.callout.weight(.semibold))
                Spacer()
                if app.settings.activeModelID == id, case .loaded = models.loadState { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.gold) }
            }
            Text(detail).font(.caption2).textSelection(.enabled)
            HStack {
                Button("Activate") { Task { await app.activateModel(id) } }
                if let m = installed {
                    Button("Benchmark") { Task { await models.benchmark(m) } }
                    Button("Verify") { Task { verifyResult[m.id] = await models.reverify(m) } }
                    if let v = verifyResult[m.id] { Image(systemName: v ? "checkmark.circle" : "xmark.octagon").foregroundStyle(v ? .green : .red) }
                    Spacer()
                    Button(role: .destructive) { models.delete(m) } label: { Image(systemName: "trash") }
                }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }
}

struct DataManagementView: View {
    @EnvironmentObject var app: AppModel
    @State private var password = ""
    @State private var exportURL: URL?
    @State private var restoring = false
    @State private var message: String?
    @State private var confirmWipe = false

    var body: some View {
        Form {
            Section("Encrypted backup (AES-GCM)") {
                SecureField("Backup password", text: $password)
                Button("Create encrypted backup") {
                    do {
                        let d = try BackupService.encrypt(app.state, password: password)
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MagicBooks-\(DayStamp(date: Date()).iso).zmfbackup")
                        try d.write(to: url, options: .completeFileProtection)
                        exportURL = url
                    } catch { message = error.localizedDescription }
                }
                .disabled(password.count < 8)
                if let u = exportURL { ShareLink(item: u) { Label("Save or share backup", systemImage: "square.and.arrow.up") } }
                Button("Restore from backup") { restoring = true }.disabled(password.count < 8)
                Text("Backups are encrypted on-device. Without the password they cannot be opened — not even by ZMF.").font(.caption2)
            }
            Section("Export") {
                Button("Export structured JSON archive (unencrypted)") {
                    if let d = try? BookExporter.jsonArchive(app.state) {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MagicBooks-archive.json")
                        try? d.write(to: url)
                        exportURL = url
                    }
                }
            }
            Section("Deletion") {
                Button("Delete everything", role: .destructive) { confirmWipe = true }
            }
            if let m = message { Text(m).font(.caption) }
        }
        .navigationTitle("Data")
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.data]) { r in
            guard case .success(let url) = r else { return }
            let s = url.startAccessingSecurityScopedResource()
            defer { if s { url.stopAccessingSecurityScopedResource() } }
            do {
                let st = try BackupService.decrypt(Data(contentsOf: url), password: password)
                Task { await app.engine.replaceState(st) }
                message = "Restored \(st.people.count) people and \(st.chapters.count) chapters."
            } catch { message = "Restore failed: wrong password or damaged file." }
        }
        .confirmationDialog("Delete all people, books, predictions and the archive on this iPhone?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                var s = LibraryState(); s.settings = app.settings
                Task { await app.engine.replaceState(s) }
            }
        }
    }
}

struct PrivacyStatement: View {
    var body: some View {
        ScrollView {
            Text("""
            • Everything — profiles, photographs, relationships, books, predictions and the archive — is stored only on this iPhone, inside the app sandbox with iOS Complete file protection.
            • Writing happens on-device. No cloud AI, no paid API, no account.
            • The internet is used only when you choose to download a model, and never to upload your data.
            • Calendar and photos are read only with your permission and only for people whose consent toggles allow it.
            • Register only people who agree (or their guardians). Do not use the app to research, track or identify private individuals.
            • Fictional characters and portraits are imaginary; they are never presented as real people or future partners.
            • Delete any profile and its books at any time; archive entries for deleted people are redacted.
            """)
            .font(Theme.serif(15))
            .padding()
        }
        .navigationTitle("Privacy")
    }
}

struct LimitationsView: View {
    var body: some View {
        ScrollView {
            Text("""
            • iOS does not guarantee background execution. The Future Vault writes ahead while the app is open and opportunistically in the background; a reminder notification fires at each chapter's target time.
            • On-device models are small. Prose quality depends on the model you install; benchmark before choosing a default.
            • Astronomy uses compact public-domain algorithms (accuracy ≈0.01° Sun, ≈0.3° Moon, <1° planets; valid 1800–2050). Houses use Whole Sign or Equal systems. Eclipse detection is approximate.
            • Astrology and numerology are creative lenses, not science.
            • Evidence-based forecasts come only from what you record; probabilities appear only after enough verified observations.
            • Local hashes and timestamps detect tampering on this device but are not independent proof against clock changes.
            • Image generation is not included in V0.1.0; covers and portraits are procedural.
            • The llama.cpp framework ships for physical devices only; the app does not run in the iOS Simulator.
            """)
            .font(Theme.serif(15))
            .padding()
        }
        .navigationTitle("Limitations")
    }
}
