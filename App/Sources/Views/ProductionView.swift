import SwiftUI
import MagicBooksCore

struct ProductionView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var models: ModelManager
    @State private var showVault = false

    var body: some View {
        NavigationStack {
            List {
                Section("J.A.R.V.I.S. Destiny Intelligence") {
                    HStack {
                        Image(systemName: app.isGenerating ? "brain.head.profile" : "brain").foregroundStyle(Theme.gold)
                        VStack(alignment: .leading) {
                            Text(modelLine).font(.callout)
                            Text(app.isGenerating ? "Writing ahead…" : "Idle").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Button { app.generateAllUpcoming() } label: { Label("Generate All Upcoming Chapters", systemImage: "wand.and.stars") }
                            .disabled(app.isGenerating)
                        Spacer()
                        if app.isGenerating { Button("Stop") { app.cancelGeneration() }.tint(.red) }
                    }
                    Button { showVault = true } label: { Label("Future Vault", systemImage: "lock.rectangle.stack") }
                    if let b = app.blocker {
                        Label(b, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                        if !app.hasStoryteller && !app.state.people.isEmpty {
                            Button { app.wakeStoryteller() } label: { Label("Wake the Storyteller", systemImage: "wand.and.stars") }
                        }
                    }
                }
                if !app.liveText.isEmpty {
                    Section("Live manuscript") {
                        ForEach(Array(app.liveText.keys), id: \.self) { id in
                            Text(app.liveText[id] ?? "").font(.system(.caption, design: .serif)).foregroundStyle(Theme.goldLight).lineLimit(12)
                        }
                    }
                }
                Section("Generation queue") {
                    let jobs = app.state.jobs.filter { !$0.state.isTerminal }.sorted { $0.storyDate < $1.storyDate }
                    if jobs.isEmpty { Text("Queue is empty — the vault is full.").font(.caption) }
                    ForEach(jobs) { j in JobRow(job: j) }
                }
                Section("Collections") {
                    ForEach(app.state.collections) { c in
                        Toggle(isOn: Binding(get: { !c.isPaused }, set: { v in Task { await app.engine.setPaused(c.id, !v) } })) {
                            VStack(alignment: .leading) {
                                Text(c.seriesTitle)
                                Text("\(app.state.chapters(in: c.id).count) chapters").font(.caption2)
                            }
                        }
                    }
                }
                Section("Recently completed") {
                    ForEach(app.state.jobs.filter { $0.state == .completed }.sorted { $0.updatedAt > $1.updatedAt }.prefix(10)) { j in JobRow(job: j) }
                }
                Section("The twenty agents") {
                    ForEach(DestinyAgent.allCases, id: \.self) { a in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(a.rawValue).font(.callout.weight(.semibold)); Spacer(); Text(a.mode.rawValue).font(.caption2).foregroundStyle(Theme.gold) }
                            Text(a.responsibility).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Text("All language-model agents share one local model through role prompts and a sequential queue; only one model is ever loaded.").font(.caption2)
                }
            }
            .navigationTitle("Production")
            .sheet(isPresented: $showVault) { FutureVaultView() }
        }
    }

    var modelLine: String {
        switch models.loadState {
        case .idle: return "No model loaded — chapters wait for a model (Settings › Model Manager)"
        case .loading(let n): return "Loading \(n)…"
        case .loaded(let n): return "Model: \(n)"
        case .failed(let e): return "Model failed: \(e)"
        }
    }
}

struct JobRow: View {
    @EnvironmentObject var app: AppModel
    let job: GenerationJob
    var body: some View {
        let col = app.state.collection(job.collectionID)
        let p = col.flatMap { app.state.person($0.protagonistPersonID) }
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(p?.firstName ?? "?") · \(job.storyDate.longFormatted)").font(.callout)
                Spacer()
                Text(job.state.rawValue).font(.caption2.weight(.bold)).foregroundStyle(color)
            }
            Text("Target start \(job.targetStart.formatted(date: .abbreviated, time: .shortened)) · attempts \(job.attempts)").font(.caption2).foregroundStyle(.secondary)
            if let e = job.lastError { Text(e).font(.caption2).foregroundStyle(.orange) }
            if let last = job.log.last { Text(last).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(2) }
            if job.log.count > 1 {
                DisclosureGroup("Full log (\(job.log.count))") {
                    Text(job.log.suffix(40).joined(separator: "\n")).font(.caption2.monospaced()).textSelection(.enabled)
                }
                .font(.caption2)
            }
            if job.state == .failed { Button("Retry") { Task { await app.engine.retry(jobID: job.id); app.generateAllUpcoming() } }.font(.caption) }
        }
    }
    var color: Color {
        switch job.state {
        case .completed: return Theme.emerald
        case .failed: return .red
        case .interrupted, .waitingForModel: return .orange
        default: return Theme.gold
        }
    }
}
