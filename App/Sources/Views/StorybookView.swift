import SwiftUI
import MagicBooksCore

/// The Living Storybook: an enchanted book that writes each chapter before your eyes.
/// Everything shown while writing is the genuine model output streaming in, word by word.
struct StorybookView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var models: ModelManager
    @Environment(\.dismiss) private var dismiss
    @State private var opened = false

    var body: some View {
        ZStack {
            CandleBackdrop()
            VStack(spacing: 14) {
                header
                book
                    .scaleEffect(opened ? 1 : 0.92)
                    .opacity(opened ? 1 : 0)
                    .rotation3DEffect(.degrees(opened ? 0 : -25), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.6)
                caption
                actions
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .onAppear {
            withAnimation(.spring(response: 1.1, dampingFraction: 0.85)) { opened = true }
            Haptics.page()
        }
    }

    // MARK: pieces

    private var header: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                .foregroundStyle(Theme.goldLight.opacity(0.8))
                .accessibilityLabel("Close the storybook")
            Spacer()
            Text("The Living Storybook").font(Theme.serif(20, .semibold)).foregroundStyle(Theme.goldLight)
            Spacer()
            Image(systemName: "sparkles").font(.title3).foregroundStyle(Theme.gold).symbolEffect(.pulse, isActive: app.isGenerating)
        }
    }

    private var book: some View {
        ZStack {
            // Leather cover edge.
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Theme.burgundy, Color(red: 0.25, green: 0.05, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.gold.opacity(0.8), lineWidth: 2))
                .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
            // Parchment page.
            RoundedRectangle(cornerRadius: 6)
                .fill(Theme.parchment)
                .overlay(PageGrain())
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.gold.opacity(0.5), lineWidth: 1).padding(6))
                .padding(12)
            page
                .padding(.horizontal, 30)
                .padding(.vertical, 28)
            GoldMotes(active: app.isGenerating).allowsHitTesting(false).padding(12)
        }
    }

    @ViewBuilder
    private var page: some View {
        if let msg = app.blocker {
            sealedPage(msg)
        } else if let id = app.liveJobID, let job = app.state.jobs.first(where: { $0.id == id }), app.isGenerating {
            writingPage(job)
        } else if let id = app.lastPublishedChapterID, let ch = app.state.chapter(id) {
            finishedPage(ch)
        } else {
            restingPage
        }
    }

    private func pageHeading(_ top: String, _ title: String, _ sub: String) -> some View {
        VStack(spacing: 4) {
            Text(top.uppercased()).font(.system(size: 11, weight: .semibold, design: .serif)).tracking(2).foregroundStyle(Theme.burgundy.opacity(0.8))
            Text(title).font(Theme.serif(22, .bold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            Text(sub).font(Theme.serif(13).italic()).foregroundStyle(Theme.ink.opacity(0.65)).multilineTextAlignment(.center)
            Flourish().frame(height: 14).padding(.top, 2)
        }
    }

    private func writingPage(_ job: GenerationJob) -> some View {
        let col = app.state.collection(job.collectionID)
        let person = col.flatMap { app.state.person($0.protagonistPersonID) }
        let number = col?.chapterNumber(for: job.storyDate) ?? 1
        let hero = person.map { "\($0.firstName) \(Storybook.epithet(for: ChartCalculator.natal(for: $0).sunSign))" } ?? ""
        let realm = col.map { Storybook.realm(for: $0.id) } ?? ""
        let text = app.liveText[job.id] ?? ""
        return VStack(spacing: 10) {
            pageHeading("Chapter \(number) · \(job.storyDate.longFormatted)", hero, app.settings.storyStyle == .storybook ? "A tale of \(realm)" : (col?.seriesTitle ?? ""))
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        if text.isEmpty {
                            Text("The page is waiting for the first drop of ink…")
                                .font(Theme.serif(16).italic()).foregroundStyle(Theme.ink.opacity(0.5))
                                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 30)
                        } else {
                            InkText(text: text)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                }
                .onChange(of: text.count) { _, _ in withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
    }

    private func finishedPage(_ ch: Chapter) -> some View {
        VStack(spacing: 14) {
            pageHeading("Chapter \(ch.number) · \(ch.storyDate.longFormatted)", ch.title, "The ink has dried.")
            ScrollView(showsIndicators: false) {
                Text(TextTools.truncate(ch.narrative, maxWords: 140) + " …")
                    .font(Theme.serif(16)).foregroundStyle(Theme.ink).lineSpacing(5)
            }
            Button { read(ch.id) } label: { Label("Read the whole chapter", systemImage: "book") }
                .buttonStyle(.borderedProminent).tint(Theme.burgundy)
        }
    }

    private var restingPage: some View {
        let pending = app.state.jobs.filter { !$0.state.isTerminal }.count
        let latest = app.state.chapters.filter { $0.timelineID == TimelineID.main }.max { $0.generatedAt < $1.generatedAt }
        return VStack(spacing: 14) {
            pageHeading("The book is resting", pending > 0 ? "\(pending) chapter\(pending == 1 ? "" : "s") still unwritten" : "Every page is written for now",
                        pending > 0 ? "Open its pages and it will begin to write." : "New chapters appear before each day begins.")
            if let latest {
                Text(TextTools.truncate(latest.narrative, maxWords: 60) + " …")
                    .font(Theme.serif(15).italic()).foregroundStyle(Theme.ink.opacity(0.8)).lineSpacing(4)
                Button { read(latest.id) } label: { Label("Read “\(latest.title)”", systemImage: "book") }
                    .buttonStyle(.bordered).tint(Theme.burgundy)
            }
            startTodayOptions
            Spacer(minLength: 0)
        }
    }

    private func sealedPage(_ msg: String) -> some View {
        VStack(spacing: 16) {
            pageHeading("This book is sealed", "It is waiting for its storyteller", "")
            Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Theme.burgundy.opacity(0.7))
            Text(msg).font(Theme.serif(16)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            if !app.hasStoryteller && !app.state.people.isEmpty {
                storytellerButton
            }
            Spacer(minLength: 0)
        }
    }

    /// Series whose first chapter is still in the future can begin today instead.
    @ViewBuilder
    private var startTodayOptions: some View {
        let waiting = app.state.collections.filter { c in
            guard let p = app.state.person(c.protagonistPersonID) else { return false }
            return app.state.chapters(in: c.id).isEmpty && c.startDate > DayStamp(date: Date(), timeZone: p.timeZone)
        }
        ForEach(waiting) { c in
            let name = app.state.person(c.protagonistPersonID)?.firstName ?? ""
            VStack(spacing: 6) {
                Text("\(name)'s story begins \(c.startDate.longFormatted).").font(Theme.serif(14)).foregroundStyle(Theme.ink.opacity(0.75))
                Button { app.beginToday(c.id) } label: { Label("Begin \(name)'s story today", systemImage: "sunrise") }
                    .buttonStyle(.bordered).tint(Theme.emerald)
            }
        }
    }

    private var storytellerButton: some View {
        VStack(spacing: 6) {
            Button { app.wakeStoryteller() } label: {
                Label(AppleIntelligence.isAvailable ? "Wake the Storyteller (Apple Intelligence)" : "Wake the Storyteller (free download)", systemImage: "wand.and.stars")
            }
            .buttonStyle(.borderedProminent).tint(Theme.burgundy)
            if let entry = models.progress.first {
                ProgressView(value: entry.value) { Text("Downloading \(ModelSpec.catalog.first { $0.id == entry.key }?.name ?? entry.key)…").font(.caption) }
                    .tint(Theme.burgundy)
            }
            if let e = models.lastError { Text(e).font(.caption).foregroundStyle(.red) }
        }
    }

    private var caption: some View {
        Text(app.isGenerating ? (app.liveStage.isEmpty ? "The quill is waking…" : app.liveStage) : (app.banner ?? " "))
            .font(Theme.serif(14).italic())
            .foregroundStyle(Theme.goldLight.opacity(0.9))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .animation(.easeInOut, value: app.liveStage)
    }

    @ViewBuilder
    private var actions: some View {
        if app.blocker == nil {
            if app.isGenerating {
                Button(role: .cancel) { app.cancelGeneration() } label: { Label("Close the inkwell (pause)", systemImage: "pause.circle") }
                    .foregroundStyle(Theme.goldLight)
            } else {
                Button { Haptics.tap(); app.generateAllUpcoming() } label: {
                    Label("Let the book write", systemImage: "pencil.and.scribble")
                        .font(Theme.serif(17, .semibold))
                        .padding(.horizontal, 22).padding(.vertical, 10)
                        .background(Capsule().fill(Theme.burgundy))
                        .overlay(Capsule().stroke(Theme.gold, lineWidth: 1))
                }
                .foregroundStyle(Theme.goldLight)
            }
        }
    }

    private func read(_ chapterID: UUID) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.openChapterID = chapterID }
    }
}

/// Prose in ink with an illuminated drop cap; the newest words fade in as the model writes them.
struct InkText: View {
    let text: String
    @State private var freshOpacity = 0.0

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = trimmed.first.map(String.init) ?? ""
        let rest = String(trimmed.dropFirst())
        let freshCount = min(36, rest.count)
        let settled = String(rest.dropLast(freshCount))
        let fresh = String(rest.suffix(freshCount))
        HStack(alignment: .top, spacing: 6) {
            Text(first)
                .font(.system(size: 46, weight: .bold, design: .serif))
                .foregroundStyle(LinearGradient(colors: [Theme.burgundy, Color(red: 0.6, green: 0.1, blue: 0.12)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.gold, lineWidth: 1).padding(-3))
                .padding(.top, 4)
            (Text(settled).foregroundColor(Theme.ink) + Text(fresh).foregroundColor(Theme.ink.opacity(0.35 + 0.65 * freshOpacity))
             + Text(" ✒︎").foregroundColor(Theme.burgundy))
                .font(Theme.serif(17))
                .lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: text.count) { _, _ in
            freshOpacity = 0
            withAnimation(.easeIn(duration: 0.6)) { freshOpacity = 1 }
        }
    }
}

/// Warm candle-lit study behind the book.
struct CandleBackdrop: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let flicker = 0.85 + 0.08 * sin(t * 7.3) + 0.05 * sin(t * 13.1)
            ZStack {
                LinearGradient(colors: [Theme.midnightDeep, Color(red: 0.12, green: 0.06, blue: 0.04)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.orange.opacity(0.28 * flicker), .clear], center: .bottom, startRadius: 10, endRadius: 520)
                RadialGradient(colors: [Theme.gold.opacity(0.12 * flicker), .clear], center: .top, startRadius: 5, endRadius: 380)
            }
            .ignoresSafeArea()
        }
    }
}

/// Drifting golden motes over the page while the book writes.
struct GoldMotes: View {
    let active: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { tl in
            Canvas { ctx, size in
                guard active else { return }
                let t = tl.date.timeIntervalSinceReferenceDate
                for i in 0..<26 {
                    let seed = Double(i) * 12.9898
                    let speed = 0.03 + 0.02 * abs(sin(seed))
                    let x = (0.5 + 0.45 * sin(seed * 3.1 + t * 0.35)) * Double(size.width)
                    let phase = (t * speed + abs(sin(seed * 7.7))).truncatingRemainder(dividingBy: 1)
                    let y = (1 - phase) * Double(size.height)
                    let r = 1.2 + 1.6 * abs(sin(seed * 5.3))
                    let alpha = 0.55 * sin(phase * .pi)
                    let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Theme.gold.opacity(alpha)))
                }
            }
        }
    }
}

/// Subtle fibres on the parchment.
struct PageGrain: View {
    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRandom(seed: 42)
            for _ in 0..<Int(size.width * size.height / 140) {
                let x = rng.unit() * Double(size.width), y = rng.unit() * Double(size.height)
                ctx.fill(Path(CGRect(x: x, y: y, width: 1.2, height: 0.6)), with: .color(Theme.ink.opacity(0.05 * rng.unit())))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A small gold flourish under headings.
struct Flourish: View {
    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2, midX = size.width / 2
            var p = Path()
            p.move(to: CGPoint(x: midX - 70, y: midY))
            p.addCurve(to: CGPoint(x: midX - 8, y: midY), control1: CGPoint(x: midX - 45, y: midY - 7), control2: CGPoint(x: midX - 25, y: midY + 7))
            p.move(to: CGPoint(x: midX + 8, y: midY))
            p.addCurve(to: CGPoint(x: midX + 70, y: midY), control1: CGPoint(x: midX + 25, y: midY - 7), control2: CGPoint(x: midX + 45, y: midY + 7))
            ctx.stroke(p, with: .color(Theme.gold), lineWidth: 1.2)
            ctx.fill(Path(ellipseIn: CGRect(x: midX - 3, y: midY - 3, width: 6, height: 6)), with: .color(Theme.burgundy))
        }
    }
}

/// The Library's doorway into the storybook, with one-tap fixes for whatever is blocking the writing.
struct StorybookEntryCard: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var models: ModelManager
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: { Haptics.tap(); open() }) {
                HStack(spacing: 14) {
                    Image(systemName: "book.pages").font(.system(size: 34)).foregroundStyle(Theme.goldLight)
                        .symbolEffect(.bounce, value: app.isGenerating)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Open the Storybook").font(Theme.serif(20, .bold)).foregroundStyle(Theme.goldLight)
                        Text(app.isGenerating ? (app.liveStage.isEmpty ? "The quill is writing…" : app.liveStage) : "Watch the book write itself")
                            .font(Theme.serif(13).italic()).foregroundStyle(Theme.goldLight.opacity(0.8)).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.gold)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Theme.burgundy, Color(red: 0.25, green: 0.05, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.gold.opacity(0.7), lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            if let msg = app.blocker {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(msg, systemImage: "exclamationmark.circle").font(Theme.serif(14))
                        if !app.hasStoryteller && !app.state.people.isEmpty {
                            Button { app.wakeStoryteller() } label: { Label("Wake the Storyteller", systemImage: "wand.and.stars") }
                                .buttonStyle(.borderedProminent).tint(Theme.burgundy)
                            if let entry = models.progress.first { ProgressView(value: entry.value).tint(Theme.gold) }
                        }
                    }
                }
            }
        }
    }
}
