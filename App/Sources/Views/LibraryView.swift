import SwiftUI
import MagicBooksCore

struct ReaderTarget: Identifiable, Hashable {
    let collectionID: UUID
    let chapterID: UUID
    var id: UUID { chapterID }
}

struct LibraryView: View {
    @EnvironmentObject var app: AppModel
    @State private var reader: ReaderTarget?
    @State private var showVault = false
    @State private var showStorybook = false
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            ZStack {
                CelestialBackdrop(enabled: app.settings.celestialEffects)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        StorybookEntryCard { showStorybook = true }
                        quickActions
                        if app.state.collections.isEmpty {
                            Card { Text("No collections yet. Register a person in People to begin their series.").font(Theme.serif(15)) }
                        }
                        ForEach(app.state.people) { person in
                            let cols = app.state.collections(forPerson: person.id)
                            if !cols.isEmpty { shelf(person, cols) }
                        }
                        if let n = notice { Text(n).font(.footnote).foregroundStyle(Theme.goldLight) }
                    }
                    .padding()
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: UUID.self) { BookDetailView(collectionID: $0) }
            .fullScreenCover(item: $reader) { t in ReaderView(collectionID: t.collectionID, startChapterID: t.chapterID) }
            .sheet(isPresented: $showVault) { FutureVaultView() }
            .fullScreenCover(isPresented: $showStorybook) { StorybookView() }
            .onChange(of: app.openChapterID) { _, id in
                if let id, let c = app.state.chapter(id) { reader = ReaderTarget(collectionID: c.collectionID, chapterID: c.id); app.openChapterID = nil }
            }
        }
    }

    var quickActions: some View {
        HStack(spacing: 10) {
            actionButton("Today in Your Story", "sun.max") { open(offset: 0) }
            actionButton("Tomorrow's Chapter", "moon") { open(offset: 1) }
            actionButton("Future Vault", "lock.rectangle.stack") { showVault = true }
        }
    }

    func actionButton(_ t: String, _ icon: String, _ f: @escaping () -> Void) -> some View {
        Button(action: { Haptics.tap(); f() }) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(t).font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.burgundy.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.6)))
        }
        .foregroundStyle(Theme.goldLight)
    }

    func open(offset: Int) {
        let s = app.state
        for c in s.collections {
            guard let p = s.person(c.protagonistPersonID) else { continue }
            let day = DayStamp(date: Date(), timeZone: p.timeZone).adding(days: offset)
            if let ch = s.chapter(collectionID: c.id, date: day) { reader = ReaderTarget(collectionID: c.id, chapterID: ch.id); return }
        }
        notice = offset == 0 ? "No chapter is dated today yet (stories begin \(app.settings.defaultStoryStart.longFormatted))." : "Tomorrow's chapter isn't written yet — the Future Vault is working on it."
    }

    func shelf(_ person: Person, _ cols: [BookCollection]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GoldHeading(text: person.fullName, size: 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(cols) { col in
                        let vols = app.state.volumes.filter { $0.collectionID == col.id }.sorted { $0.number < $1.number }
                        let chapters = app.state.chapters(in: col.id)
                        let read = app.state.progress[col.id]?.readChapterIDs.count ?? 0
                        NavigationLink(value: col.id) {
                            VStack(alignment: .leading, spacing: 6) {
                                BookCoverView(title: vols.last?.title ?? col.seriesTitle, subtitle: vols.last.map { "Book \($0.number)" } ?? "Awaiting chapter one",
                                              author: person.fullName, seed: col.coverSeed &+ UInt64(vols.last?.number ?? 0),
                                              zodiac: ChartCalculator.natal(for: person).sunSign, genre: vols.last?.dominantGenre, accentHex: person.accentHex)
                                    .frame(width: 140)
                                Text(col.seriesTitle).font(Theme.serif(13, .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text("\(chapters.count) chapters · \(read) read\(col.isPaused ? " · paused" : "")").font(.caption2).foregroundStyle(.secondary)
                                ProgressView(value: Double(read), total: Double(max(1, chapters.count))).tint(Theme.gold).frame(width: 140)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct BookDetailView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var audio: AudiobookPlayer
    let collectionID: UUID
    @State private var reader: ReaderTarget?
    @State private var exportVolume: Int?
    @State private var showExport = false

    var body: some View {
        let s = app.state
        if let col = s.collection(collectionID), let person = s.person(col.protagonistPersonID) {
            let chapters = s.chapters(in: col.id)
            let vols = s.volumes.filter { $0.collectionID == col.id }.sorted { $0.number < $1.number }
            List {
                Section {
                    HStack(alignment: .top, spacing: 14) {
                        BookCoverView(title: vols.last?.title ?? col.seriesTitle, subtitle: vols.last.map { "Book \($0.number)" } ?? "",
                                      author: person.fullName, seed: col.coverSeed &+ UInt64(vols.last?.number ?? 0),
                                      zodiac: ChartCalculator.natal(for: person).sunSign, genre: vols.last?.dominantGenre, accentHex: person.accentHex)
                            .frame(width: 110)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(col.seriesTitle).font(Theme.serif(20, .bold))
                            Text("Began \(col.startDate.longFormatted)").font(.caption)
                            Text(col.storySoFar.isEmpty ? "The story has not begun." : col.storySoFar).font(.caption).foregroundStyle(.secondary).lineLimit(6)
                            Toggle("Paused", isOn: Binding(get: { col.isPaused }, set: { v in Task { await app.engine.setPaused(col.id, v) } })).font(.caption)
                        }
                    }
                    Button { showExport = true } label: { Label("Export / print this collection", systemImage: "square.and.arrow.up") }
                }
                ForEach(vols) { v in
                    Section("Book \(v.number): \(v.title) — \(v.startDate.longFormatted) to \(v.endDate.longFormatted)") {
                        if !v.subtitle.isEmpty { Text(v.subtitle).font(.caption.italic()) }
                        ForEach(chapters.filter { $0.volumeNumber == v.number }) { c in
                            Button { reader = ReaderTarget(collectionID: col.id, chapterID: c.id) } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("Chapter \(c.number): \(c.title)").font(Theme.serif(15, .semibold))
                                        Text("\(c.storyDate.longFormatted) · \(c.primaryGenre.rawValue)\(c.isRetrospective ? " · retrospective" : "")").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if s.progress[col.id]?.readChapterIDs.contains(c.id) == true { Image(systemName: "checkmark").foregroundStyle(Theme.gold) }
                                    if s.bookmarks.contains(where: { $0.chapterID == c.id }) { Image(systemName: "bookmark.fill").foregroundStyle(Theme.burgundy) }
                                }
                            }
                            .swipeActions {
                                Button("Listen") { audio.play(c, seriesTitle: col.seriesTitle) }.tint(Theme.emerald)
                            }
                        }
                    }
                }
                if !s.progress[col.id, default: ReadingProgress()].history.isEmpty {
                    Section("Reading history") {
                        ForEach(Array(s.progress[col.id]!.history.suffix(10).reversed().enumerated()), id: \.offset) { _, h in
                            if let c = s.chapter(h.chapterID) { Text("\(h.openedAt.formatted(date: .abbreviated, time: .shortened)) — Chapter \(c.number)").font(.caption) }
                        }
                    }
                }
            }
            .navigationTitle(person.firstName)
            .fullScreenCover(item: $reader) { t in ReaderView(collectionID: t.collectionID, startChapterID: t.chapterID) }
            .sheet(isPresented: $showExport) { ExportView(collectionID: col.id) }
            .safeAreaInset(edge: .bottom) { MiniPlayer() }
        } else {
            Text("Collection not found")
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var audio: AudiobookPlayer
    var body: some View {
        if let c = audio.chapter {
            HStack {
                Image(systemName: "waveform").foregroundStyle(Theme.gold)
                VStack(alignment: .leading) {
                    Text("Chapter \(c.number): \(c.title)").font(.caption.weight(.semibold)).lineLimit(1)
                    ProgressView(value: audio.progress).tint(Theme.gold)
                }
                Button { audio.togglePause() } label: { Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill") }
                Menu {
                    ForEach([5, 15, 30, 60], id: \.self) { m in Button("\(m) min") { audio.setSleepTimer(minutes: m) } }
                    Button("Off") { audio.setSleepTimer(minutes: nil) }
                } label: { Image(systemName: audio.sleepTimerEnd == nil ? "moon.zzz" : "moon.zzz.fill") }
                Button { audio.stop() } label: { Image(systemName: "xmark") }
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)
        }
    }
}

struct FutureVaultView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var status: [DestinyEngine.VaultStatus] = []

    var body: some View {
        NavigationStack {
            List {
                Section("Buffer") {
                    Picker("Prepare ahead", selection: Binding(get: { app.settings.vaultBufferDays }, set: { v in app.update { $0.settings.vaultBufferDays = v } })) {
                        ForEach(AppSettings.vaultOptions, id: \.self) { Text("\($0) day\($0 == 1 ? "" : "s")").tag($0) }
                    }
                    Button { app.generateAllUpcoming(); Task { status = await app.engine.vaultStatus() } } label: {
                        Label("Generate All Upcoming Chapters", systemImage: "wand.and.stars")
                    }
                    .disabled(app.isGenerating)
                    if app.isGenerating { ProgressView("Writing…") }
                }
                Section("Collections") {
                    ForEach(status, id: \.collectionID) { v in
                        VStack(alignment: .leading) {
                            Text(v.personName).font(.headline)
                            Text("\(v.daysReady) day(s) ready from today · next missing \(v.nextMissing?.longFormatted ?? "-") · \(v.pendingJobs) queued").font(.caption)
                        }
                    }
                }
                Section {
                    Text("iOS decides when background work may run, so the vault writes ahead whenever the app is open and opportunistically in the background. Chapters are always generated before their dates when possible; anything written on or after its date is marked retrospective.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Future Vault")
            .toolbar { Button("Done") { dismiss() } }
            .task { status = await app.engine.vaultStatus() }
        }
    }
}
