import SwiftUI
import UIKit
import MagicBooksCore

/// ZMF Living Book Reader — paginated text with real page-curl turns.
struct ReaderView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var audio: AudiobookPlayer
    @Environment(\.dismiss) var dismiss
    let collectionID: UUID
    @State private var chapterID: UUID
    @State private var page = 0
    @State private var controls = true
    @State private var sheet: ReaderSheet?
    @State private var dateJump = Date()

    enum ReaderSheet: String, Identifiable { case contents, predictions, search, settings, cast, timelines; var id: String { rawValue } }

    init(collectionID: UUID, startChapterID: UUID) {
        self.collectionID = collectionID
        _chapterID = State(initialValue: startChapterID)
    }

    var chapter: Chapter? { app.state.chapter(chapterID) }
    var mainChapters: [Chapter] { app.state.chapters(in: collectionID) }
    var theme: ReaderTheme { app.settings.readerTheme }

    var paper: UIColor {
        theme == .midnight ? UIColor(red: 0.08, green: 0.09, blue: 0.16, alpha: 1) : UIColor(red: 0.96, green: 0.91, blue: 0.80, alpha: 1)
    }
    var ink: UIColor { theme == .midnight ? UIColor(red: 0.90, green: 0.87, blue: 0.80, alpha: 1) : UIColor(red: 0.17, green: 0.12, blue: 0.09, alpha: 1) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(paper).ignoresSafeArea()
                if let c = chapter {
                    let size = CGSize(width: geo.size.width - 48, height: geo.size.height - 120)
                    let pages = Paginator.pages(for: attributed(c), size: size)
                    PageCurlView(pages: pages, index: $page, paper: paper, key: "\(c.id)-\(app.settings.fontSize)-\(app.settings.lineSpacing)-\(theme.rawValue)-\(Int(size.width))")
                        .ignoresSafeArea(edges: .bottom)
                        .onTapGesture { withAnimation { controls.toggle() } }
                    if controls { overlay(c, pages: pages.count) }
                }
            }
        }
        .statusBarHidden(!controls)
        .sheet(item: $sheet) { s in sheetView(s) }
        .onAppear { if let c = chapter { app.markRead(c) } }
        .onChange(of: chapterID) { _, _ in page = 0; if let c = chapter { app.markRead(c) } }
        .onChange(of: page) { _, _ in Haptics.page() }
    }

    // MARK: text

    func attributed(_ c: Chapter) -> NSAttributedString {
        let s = NSMutableAttributedString()
        let fontSize = CGFloat(app.settings.fontSize)
        let body = UIFont(name: "Georgia", size: fontSize) ?? .systemFont(ofSize: fontSize)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = CGFloat(app.settings.lineSpacing)
        para.paragraphSpacing = fontSize * 0.6
        para.firstLineHeadIndent = fontSize * 1.4
        para.alignment = .justified
        let center = NSMutableParagraphStyle(); center.alignment = .center; center.paragraphSpacing = 6
        let gold = UIColor(red: 0.72, green: 0.55, blue: 0.16, alpha: 1)
        s.append(NSAttributedString(string: "CHAPTER \(c.number)\n", attributes: [.font: UIFont(name: "Georgia", size: fontSize * 0.75) ?? body, .foregroundColor: gold, .kern: 3, .paragraphStyle: center]))
        s.append(NSAttributedString(string: c.title + "\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: fontSize * 1.5) ?? body, .foregroundColor: gold, .paragraphStyle: center]))
        var meta = "\(c.storyDate.weekdayName), \(c.storyDate.longFormatted) · \(c.primaryGenre.rawValue)"
        if c.timelineID != TimelineID.main { meta += " · Alternative timeline (fiction)" }
        if c.isRetrospective { meta += "\nRetrospective chapter — fiction / reconstruction" }
        s.append(NSAttributedString(string: meta + "\n\n", attributes: [.font: UIFont(name: "Georgia-Italic", size: fontSize * 0.7) ?? body, .foregroundColor: ink.withAlphaComponent(0.7), .paragraphStyle: center]))
        let paragraphs = TextTools.paragraphs(c.narrative)
        if let first = paragraphs.first, let initial = first.first {
            // Drop-cap style first letter.
            s.append(NSAttributedString(string: String(initial), attributes: [.font: UIFont(name: "Georgia-Bold", size: fontSize * 1.8) ?? body, .foregroundColor: gold, .paragraphStyle: para]))
            s.append(NSAttributedString(string: String(first.dropFirst()) + "\n", attributes: [.font: body, .foregroundColor: ink, .paragraphStyle: para]))
        }
        for p in paragraphs.dropFirst() { s.append(NSAttributedString(string: p + "\n", attributes: [.font: body, .foregroundColor: ink, .paragraphStyle: para])) }
        s.append(NSAttributedString(string: "\n❦\n", attributes: [.font: body, .foregroundColor: gold, .paragraphStyle: center]))
        return s
    }

    // MARK: chrome

    func overlay(_ c: Chapter, pages: Int) -> some View {
        VStack {
            HStack(spacing: 14) {
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                Spacer()
                Button { sheet = .contents } label: { Image(systemName: "list.bullet") }
                Button { sheet = .search } label: { Image(systemName: "magnifyingglass") }
                Button { sheet = .predictions } label: { Image(systemName: "sparkles") }
                Button { sheet = .cast } label: { Image(systemName: "person.3") }
                Button { sheet = .timelines } label: { Image(systemName: "arrow.triangle.branch") }
                Button { toggleBookmark(c) } label: { Image(systemName: app.state.bookmarks.contains { $0.chapterID == c.id } ? "bookmark.fill" : "bookmark") }
                Button { sheet = .settings } label: { Image(systemName: "textformat.size") }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .foregroundStyle(Theme.gold)
            Spacer()
            HStack {
                Button { step(-1) } label: { Image(systemName: "chevron.left.2") }.disabled(index(of: c) == 0)
                Spacer()
                VStack(spacing: 2) {
                    Text("Page \(min(page + 1, pages)) of \(pages)").font(.caption2)
                    ProgressView(value: Double(page + 1), total: Double(max(pages, 1))).frame(width: 140).tint(Theme.gold)
                }
                Spacer()
                Button { audio.isPlaying && audio.chapter?.id == c.id ? audio.togglePause() : audio.play(c, seriesTitle: app.state.collection(collectionID)?.seriesTitle ?? "") } label: {
                    Image(systemName: audio.isPlaying && audio.chapter?.id == c.id ? "pause.circle" : "headphones")
                }
                Spacer()
                Button { step(1) } label: { Image(systemName: "chevron.right.2") }.disabled(index(of: c) >= mainChapters.count - 1)
            }
            .padding()
            .foregroundStyle(Theme.gold)
            .background(.ultraThinMaterial)
        }
    }

    func index(of c: Chapter) -> Int { mainChapters.firstIndex { $0.storyDate == c.storyDate } ?? 0 }

    func step(_ d: Int) {
        guard let c = chapter else { return }
        let i = index(of: c) + d
        guard mainChapters.indices.contains(i) else { return }
        chapterID = mainChapters[i].id
    }

    func toggleBookmark(_ c: Chapter) {
        let p = page
        app.update { s in
            if let i = s.bookmarks.firstIndex(where: { $0.chapterID == c.id }) { s.bookmarks.remove(at: i) }
            else { s.bookmarks.append(Bookmark(chapterID: c.id, note: "Page \(p + 1)")) }
        }
    }

    @ViewBuilder
    func sheetView(_ s: ReaderSheet) -> some View {
        switch s {
        case .contents: contents
        case .predictions: if let c = chapter { PredictionOverlay(chapter: c) }
        case .search: SearchView(collectionID: collectionID) { id in chapterID = id; sheet = nil }
        case .settings: ReaderSettingsSheet()
        case .cast: if let c = chapter { CastSheet(chapter: c) }
        case .timelines: if let c = chapter { TimelineSheet(chapter: c) { id in chapterID = id; sheet = nil } }
        }
    }

    var contents: some View {
        NavigationStack {
            List {
                Section("Go to date") {
                    DatePicker("Story date", selection: $dateJump, displayedComponents: .date)
                    Button("Open that day") {
                        let d = DayStamp(date: dateJump)
                        if let c = app.state.chapter(collectionID: collectionID, date: d) { chapterID = c.id; sheet = nil }
                    }
                }
                let bms = app.state.bookmarks.filter { b in mainChapters.contains { $0.id == b.chapterID } }
                if !bms.isEmpty {
                    Section("Bookmarks") {
                        ForEach(bms) { b in
                            if let c = app.state.chapter(b.chapterID) {
                                Button("Chapter \(c.number): \(c.title) — \(b.note)") { chapterID = c.id; sheet = nil }
                            }
                        }
                    }
                }
                Section("Chapters") {
                    ForEach(mainChapters) { c in
                        Button { chapterID = c.id; sheet = nil } label: {
                            VStack(alignment: .leading) {
                                Text("Chapter \(c.number): \(c.title)").font(Theme.serif(15))
                                Text(c.storyDate.longFormatted).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Contents")
        }
    }
}

// MARK: pagination & page curl

enum Paginator {
    static func pages(for text: NSAttributedString, size: CGSize) -> [NSAttributedString] {
        guard size.width > 50, size.height > 50 else { return [text] }
        let storage = NSTextStorage(attributedString: text)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        var out: [NSAttributedString] = []
        while true {
            let tc = NSTextContainer(size: size)
            tc.lineFragmentPadding = 0
            lm.addTextContainer(tc)
            let glyphs = lm.glyphRange(for: tc)
            if glyphs.length == 0 { break }
            let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            out.append(storage.attributedSubstring(from: chars))
            if NSMaxRange(glyphs) >= lm.numberOfGlyphs { break }
            if out.count > 400 { break }
        }
        return out.isEmpty ? [text] : out
    }
}

enum PaperTexture {
    static func image(tint: UIColor) -> UIImage {
        let size = CGSize(width: 256, height: 256)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            tint.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            var rng = SeededRandom(seed: 99)
            for _ in 0..<5000 {
                let x = rng.unit() * 256, y = rng.unit() * 256
                UIColor(white: rng.unit() > 0.5 ? 0 : 1, alpha: 0.035).setFill()
                ctx.fill(CGRect(x: x, y: y, width: 1.2, height: 1.2))
            }
        }
    }
}

struct PageCurlView: UIViewControllerRepresentable {
    let pages: [NSAttributedString]
    @Binding var index: Int
    let paper: UIColor
    let key: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pvc = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        pvc.dataSource = context.coordinator
        pvc.delegate = context.coordinator
        pvc.isDoubleSided = false
        pvc.setViewControllers([context.coordinator.page(0)], direction: .forward, animated: false)
        context.coordinator.key = key
        return pvc
    }

    func updateUIViewController(_ pvc: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.key != key {
            context.coordinator.key = key
            let i = min(index, max(0, pages.count - 1))
            pvc.setViewControllers([context.coordinator.page(i)], direction: .forward, animated: false)
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PageCurlView
        var key = ""
        lazy var texture: UIImage = PaperTexture.image(tint: parent.paper)
        init(_ p: PageCurlView) { parent = p }

        func page(_ i: Int) -> UIViewController {
            let vc = PageController()
            vc.index = i
            vc.text = parent.pages.indices.contains(i) ? parent.pages[i] : NSAttributedString()
            vc.texture = texture
            return vc
        }

        func pageViewController(_ p: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            guard let i = (vc as? PageController)?.index, i > 0 else { return nil }
            return page(i - 1)
        }

        func pageViewController(_ p: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            guard let i = (vc as? PageController)?.index, i + 1 < parent.pages.count else { return nil }
            return page(i + 1)
        }

        func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            if completed, let i = (p.viewControllers?.first as? PageController)?.index { parent.index = i }
        }
    }
}

final class PageController: UIViewController {
    var index = 0
    var text = NSAttributedString()
    var texture: UIImage?

    override func viewDidLoad() {
        super.viewDidLoad()
        if let t = texture { view.backgroundColor = UIColor(patternImage: t) }
        let tv = UITextView()
        tv.isEditable = false
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.attributedText = text
        tv.adjustsFontForContentSizeCategory = true
        tv.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tv)
        NSLayoutConstraint.activate([
            tv.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            tv.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            tv.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 44),
        ])
        // Subtle gutter shadow along the spine.
        let g = CAGradientLayer()
        g.colors = [UIColor.black.withAlphaComponent(0.12).cgColor, UIColor.clear.cgColor]
        g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        g.frame = CGRect(x: 0, y: 0, width: 18, height: 4000)
        view.layer.addSublayer(g)
    }
}

// MARK: sheets

struct PredictionOverlay: View {
    @EnvironmentObject var app: AppModel
    let chapter: Chapter

    var hidden: Bool {
        guard app.settings.hidePredictionsUntilStoryDate, let col = app.state.collection(chapter.collectionID), let p = app.state.person(col.protagonistPersonID) else { return false }
        return DayStamp(date: Date(), timeZone: p.timeZone) < chapter.storyDate
    }

    var body: some View {
        NavigationStack {
            List {
                if hidden {
                    Text("Predictions for this chapter are sealed until \(chapter.storyDate.longFormatted).").font(Theme.serif(15))
                } else {
                    Section("Horoscope themes") { ForEach(chapter.horoscopeThemes, id: \.self) { Text($0).font(.caption) } }
                    Section("Registered predictions") {
                        ForEach(chapter.predictionIDs, id: \.self) { id in if let p = app.state.prediction(id) { PredictionRow(prediction: p) } }
                    }
                    if !chapter.alternativeOutcomes.isEmpty {
                        Section("Alternative futures") { ForEach(chapter.alternativeOutcomes, id: \.self) { Text($0).font(.caption) } }
                    }
                    Section("Evidence appendix") { Text(chapter.evidenceAppendix).font(.caption2.monospaced()) }
                    Section("Provenance") {
                        Text("Written \(chapter.generatedAt.formatted()) by \(chapter.modelName) (\(chapter.engine.rawValue))").font(.caption2)
                        Text("SHA-256 \(chapter.contentHash)").font(.caption2.monospaced()).textSelection(.enabled)
                        ForEach(chapter.continuityNotes, id: \.self) { Text("Continuity: \($0)").font(.caption2).foregroundStyle(.orange) }
                    }
                }
            }
            .navigationTitle("Destiny ledger")
        }
    }
}

struct PredictionRow: View {
    let prediction: Prediction
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(prediction.layer.shortName, systemImage: prediction.layer.icon).font(.caption2.weight(.bold)).foregroundStyle(prediction.layer.color)
                Text(prediction.category.rawValue).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(prediction.status.rawValue).font(.caption2)
            }
            Text(prediction.text).font(Theme.serif(14))
            if let pr = prediction.probability, let b = prediction.probabilityBasis { Text("≈\(Int(pr * 100))% — \(b)").font(.caption2).foregroundStyle(.secondary) }
            ForEach(prediction.evidence, id: \.self) { e in Text("Source: \(e.source.rawValue) — \(e.summary)").font(.caption2).foregroundStyle(.secondary) }
            Text(prediction.layer.disclaimer).font(.caption2.italic()).foregroundStyle(.secondary)
            if prediction.isRetrospective { Text("Retrospective — not an advance forecast").font(.caption2).foregroundStyle(.orange) }
            Text("Registered \(prediction.createdAt.formatted()) · ID \(prediction.id.uuidString.prefix(8))").font(.caption2.monospaced()).foregroundStyle(.secondary)
        }
    }
}

struct SearchView: View {
    @EnvironmentObject var app: AppModel
    let collectionID: UUID
    let open: (UUID) -> Void
    @State private var q = ""

    var results: [(Chapter, String)] {
        guard q.count >= 2 else { return [] }
        return app.state.chapters(in: collectionID).compactMap { c in
            guard let r = c.narrative.range(of: q, options: .caseInsensitive) else { return c.title.localizedCaseInsensitiveContains(q) ? (c, c.title) : nil }
            let start = c.narrative.index(r.lowerBound, offsetBy: -60, limitedBy: c.narrative.startIndex) ?? c.narrative.startIndex
            let end = c.narrative.index(r.upperBound, offsetBy: 60, limitedBy: c.narrative.endIndex) ?? c.narrative.endIndex
            return (c, "…" + String(c.narrative[start..<end]) + "…")
        }
    }

    var body: some View {
        NavigationStack {
            List(results, id: \.0.id) { c, snippet in
                Button { open(c.id) } label: {
                    VStack(alignment: .leading) { Text("Chapter \(c.number): \(c.title)").font(.headline); Text(snippet).font(.caption) }
                }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Search")
        }
    }
}

struct ReaderSettingsSheet: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        NavigationStack {
            Form {
                Picker("Mode", selection: Binding(get: { app.settings.readerTheme }, set: { v in app.update { $0.settings.readerTheme = v } })) {
                    ForEach(ReaderTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Stepper("Font size \(Int(app.settings.fontSize))", value: Binding(get: { app.settings.fontSize }, set: { v in app.update { $0.settings.fontSize = v } }), in: 12...32)
                Stepper("Line spacing \(Int(app.settings.lineSpacing))", value: Binding(get: { app.settings.lineSpacing }, set: { v in app.update { $0.settings.lineSpacing = v } }), in: 0...16)
                Toggle("Hide predictions until their story date", isOn: Binding(get: { app.settings.hidePredictionsUntilStoryDate }, set: { v in app.update { $0.settings.hidePredictionsUntilStoryDate = v } }))
            }
            .navigationTitle("Reading")
        }
        .presentationDetents([.medium])
    }
}

struct CastSheet: View {
    @EnvironmentObject var app: AppModel
    let chapter: Chapter
    var body: some View {
        NavigationStack {
            List(chapter.characterIDs.compactMap { app.state.character($0) }) { c in
                NavigationLink { CharacterDetailView(characterID: c.id) } label: { CharacterRow(character: c) }
            }
            .navigationTitle("In this chapter")
        }
    }
}

struct TimelineSheet: View {
    @EnvironmentObject var app: AppModel
    let chapter: Chapter
    let open: (UUID) -> Void
    @State private var working: Int?
    @State private var error: String?

    var base: Chapter { chapter.branchOf.flatMap { app.state.chapter($0) } ?? chapter }

    var body: some View {
        NavigationStack {
            List {
                Section("Main timeline") { Button("Timeline A — \(base.title)") { open(base.id) } }
                Section("ZMF Multiverse — alternative fictional timelines") {
                    ForEach(Array(base.alternativeTimelineIDs.enumerated()), id: \.offset) { i, tid in
                        let label = i < base.alternativeOutcomes.count ? base.alternativeOutcomes[i] : tid
                        if let alt = app.state.chapter(collectionID: base.collectionID, date: base.storyDate, timeline: tid) {
                            Button("Timeline \(tid.suffix(1)) — \(label)") { open(alt.id) }
                        } else {
                            Button {
                                working = i
                                Task {
                                    do { let alt = try await app.engine.generateAlternative(chapterID: base.id, branchIndex: i); open(alt.id) }
                                    catch { self.error = error.localizedDescription }
                                    working = nil
                                }
                            } label: { HStack { Text("Write Timeline \(tid.suffix(1)): \(label)"); if working == i { ProgressView() } } }
                            .disabled(working != nil)
                        }
                    }
                    Text("Alternative timelines are fiction and never change the main story or the confirmed history.").font(.caption2).foregroundStyle(.secondary)
                }
                if let e = error { Text(e).foregroundStyle(.red).font(.caption) }
            }
            .navigationTitle("Timelines")
        }
    }
}
