import SwiftUI
import MagicBooksCore

struct DestinyView: View {
    @EnvironmentObject var app: AppModel
    @State private var section = 0
    @State private var personID: UUID?

    var person: Person? { app.state.person(personID ?? app.state.people.first?.id ?? UUID()) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if app.state.people.count > 1 {
                    Picker("Person", selection: Binding(get: { personID ?? app.state.people.first?.id }, set: { personID = $0 })) {
                        ForEach(app.state.people) { Text($0.firstName).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.segmented).padding(.horizontal)
                }
                Picker("", selection: $section) {
                    Text("Today").tag(0); Text("Horoscope").tag(1); Text("Chart").tag(2); Text("Verify").tag(3); Text("Accuracy").tag(4)
                }
                .pickerStyle(.segmented)
                .padding()
                Group {
                    if let p = person {
                        switch section {
                        case 0: TodayDestiny(person: p)
                        case 1: HoroscopePanel(person: p)
                        case 2: ScrollView { BirthChartPanel(person: p).padding() }
                        case 3: VerificationPanel()
                        default: AccuracyPanel()
                        }
                    } else {
                        Text("Register a person to see their destiny ledger.").padding()
                        Spacer()
                    }
                }
            }
            .background(CelestialBackdrop(enabled: false))
            .navigationTitle("Destiny")
        }
    }
}

struct TodayDestiny: View {
    @EnvironmentObject var app: AppModel
    let person: Person
    var body: some View {
        let today = DayStamp(date: Date(), timeZone: person.timeZone)
        let upcoming = app.state.predictions.filter { $0.personID == person.id && $0.expectedDate >= today }.sorted { $0.expectedDate < $1.expectedDate }
        let sky = HoroscopeEngine.snapshot(for: today, natal: ChartCalculator.natal(for: person), birth: person.birthDate)
        List {
            Section("The sky today") {
                Text(sky.summaryLine).font(Theme.serif(14))
                ForEach(HoroscopeEngine.storyThemes(sky, natal: ChartCalculator.natal(for: person)), id: \.self) { Text("✦ \($0)").font(.caption) }
            }
            Section("Upcoming events") {
                let ev = person.upcomingEvents.filter { ($0.endDate ?? $0.date) >= today }.sorted { $0.date < $1.date }
                if ev.isEmpty { Text("No plans recorded. Add plans in People to ground Layer One forecasts.").font(.caption) }
                ForEach(ev) { e in Text("\(e.date.longFormatted) — \(e.title)\(e.location.isEmpty ? "" : " @ \(e.location)")").font(.caption) }
            }
            Section("Registered predictions ahead") {
                ForEach(upcoming.prefix(30)) { p in
                    VStack(alignment: .leading) {
                        Text(p.expectedDate.longFormatted).font(.caption2.weight(.bold)).foregroundStyle(Theme.gold)
                        if app.settings.hidePredictionsUntilStoryDate && p.expectedDate > today { Text("Sealed until its date.").font(.caption) }
                        else { PredictionRow(prediction: p) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }
}

struct HoroscopePanel: View {
    let person: Person
    @State private var scope: HoroscopeScope = .daily
    @State private var otherID: UUID?
    @EnvironmentObject var app: AppModel

    var body: some View {
        let r = HoroscopeEngine.reading(scope, start: DayStamp(date: Date(), timeZone: person.timeZone), person: person)
        List {
            Picker("Scope", selection: $scope) { ForEach(HoroscopeScope.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Section(r.headline) {
                ForEach(r.themes, id: \.self) { Text("✦ \($0)").font(Theme.serif(14)) }
                ForEach(r.details, id: \.self) { Text($0).font(.caption) }
            }
            Section("Basis") { ForEach(r.basis, id: \.self) { Text($0).font(.caption2) } }
            Section("Identity") {
                let cz = ChineseZodiac.sign(for: person.birthDate)
                Text("Chinese zodiac: \(cz.description) (lunar year \(cz.cycleYear))")
                Text("Life Path \(Numerology.lifePath(person.birthDate)): \(Numerology.meaning(Numerology.lifePath(person.birthDate)))")
                Text("Expression \(Numerology.expression(person.fullName)): \(Numerology.meaning(Numerology.expression(person.fullName)))")
            }.font(.caption)
            Section("Symbolic compatibility") {
                Picker("With", selection: $otherID) {
                    Text("Choose…").tag(UUID?.none)
                    ForEach(app.state.people.filter { $0.id != person.id }) { Text($0.fullName).tag(Optional($0.id)) }
                }
                if let o = otherID.flatMap({ app.state.person($0) }) {
                    let c = HoroscopeEngine.compatibility(person, o)
                    Text(c.elementNote); Text(c.summary)
                    ForEach(c.harmonious.prefix(4), id: \.self) { Text("△ \($0.description)").font(.caption2) }
                    ForEach(c.challenging.prefix(4), id: \.self) { Text("□ \($0.description)").font(.caption2) }
                    Text(HoroscopeEngine.Compatibility.disclaimer).font(.caption2.italic())
                }
            }
            Text(HoroscopeReading.disclaimer).font(.caption2.italic()).foregroundStyle(.secondary)
        }
        .scrollContentBackground(.hidden)
    }
}

/// Interactive natal wheel: tap a planet for details. Unknown data is shown as unavailable, never guessed.
struct BirthChartPanel: View {
    let person: Person
    @State private var selected: BodyPosition?
    @State private var system: HouseSystem = .wholeSign

    var body: some View {
        let chart = ChartCalculator.natal(for: person, houseSystem: system)
        VStack(alignment: .leading, spacing: 12) {
            GoldHeading(text: "Natal chart of \(person.firstName)")
            Picker("Houses", selection: $system) { ForEach(HouseSystem.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            ChartWheel(chart: chart, selected: $selected).frame(height: 340)
            if let s = selected {
                Card {
                    Text(s.formatted).font(Theme.serif(16, .semibold))
                    if let h = s.house { Text("House \(h)").font(.caption) }
                    Text("\(s.sign.element) · \(s.sign.modality) · \(s.sign.keywords.joined(separator: ", "))").font(.caption)
                }
            }
            Card {
                Text("Sun \(chart.sunSign.glyph) \(chart.sunSign.name)")
                Text(chart.moonSign.map { "Moon \($0.glyph) \($0.name)" } ?? "Moon sign uncertain: \(chart.availability.moonSignAlternatives.map(\.name).joined(separator: " / "))")
                Text(chart.risingSign.map { "Rising \($0.glyph) \($0.name)" } ?? "Rising sign unavailable")
                ForEach(chart.availability.notes, id: \.self) { Text($0).font(.caption2).foregroundStyle(.orange) }
            }
            Card {
                Text("Positions").font(.headline)
                ForEach(chart.positions, id: \.body) { Text($0.formatted + ($0.house.map { " · H\($0)" } ?? "")).font(.caption.monospaced()) }
                Text("Aspects").font(.headline).padding(.top, 6)
                ForEach(chart.aspects.prefix(12), id: \.self) { Text($0.description).font(.caption2) }
            }
            Text("Positions computed on-device (Meeus; JPL Standish elements). \(HoroscopeReading.disclaimer)").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct ChartWheel: View {
    let chart: NatalChart
    @Binding var selected: BodyPosition?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let R = size / 2 - 6
            let asc = chart.ascendant ?? 0
            // Ecliptic longitude → angle with the Ascendant (or 0° Aries) on the left.
            let angle: (Double) -> Double = { lon in (180 + (lon - asc)) * .pi / 180 }
            ZStack {
                Canvas { ctx, _ in
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)), with: .color(Theme.gold), lineWidth: 2)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.82, y: c.y - R * 0.82, width: 1.64 * R, height: 1.64 * R)), with: .color(Theme.gold.opacity(0.6)), lineWidth: 1)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.35, y: c.y - R * 0.35, width: 0.7 * R, height: 0.7 * R)), with: .color(Theme.gold.opacity(0.4)), lineWidth: 1)
                    for i in 0..<12 {
                        let a = angle(Double(i) * 30)
                        var p = Path()
                        p.move(to: CGPoint(x: c.x + cos(a) * R * 0.82, y: c.y - sin(a) * R * 0.82))
                        p.addLine(to: CGPoint(x: c.x + cos(a) * R, y: c.y - sin(a) * R))
                        ctx.stroke(p, with: .color(Theme.gold.opacity(0.7)), lineWidth: 1)
                        let m = angle(Double(i) * 30 + 15)
                        ctx.draw(Text(ZodiacSign(rawValue: i)!.glyph).font(.system(size: 14)).foregroundColor(Theme.goldLight), at: CGPoint(x: c.x + cos(m) * R * 0.91, y: c.y - sin(m) * R * 0.91))
                    }
                    if let cusps = chart.houseCusps {
                        for (i, cusp) in cusps.enumerated() {
                            let a = angle(cusp)
                            var p = Path()
                            p.move(to: CGPoint(x: c.x + cos(a) * R * 0.35, y: c.y - sin(a) * R * 0.35))
                            p.addLine(to: CGPoint(x: c.x + cos(a) * R * 0.82, y: c.y - sin(a) * R * 0.82))
                            ctx.stroke(p, with: .color(i % 3 == 0 ? Theme.burgundy : .white.opacity(0.25)), lineWidth: i % 3 == 0 ? 2 : 0.7)
                        }
                    }
                    for asp in chart.aspects where asp.kind != .conjunction {
                        guard let a = chart.position(asp.a), let b = chart.position(asp.b) else { continue }
                        var p = Path()
                        p.move(to: CGPoint(x: c.x + cos(angle(a.longitude)) * R * 0.35, y: c.y - sin(angle(a.longitude)) * R * 0.35))
                        p.addLine(to: CGPoint(x: c.x + cos(angle(b.longitude)) * R * 0.35, y: c.y - sin(angle(b.longitude)) * R * 0.35))
                        let col: Color = [.square, .opposition].contains(asp.kind) ? Theme.burgundy : Theme.emerald
                        ctx.stroke(p, with: .color(col.opacity(0.8)), lineWidth: 0.8)
                    }
                }
                ForEach(chart.positions, id: \.body) { pos in
                    let a = angle(pos.longitude)
                    let r = R * (pos.body == .moon ? 0.58 : (pos.body.rawValue.count % 2 == 0 ? 0.66 : 0.72))
                    Text(pos.body.glyph)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(selected?.body == pos.body ? Theme.goldLight : .white)
                        .position(x: c.x + cos(a) * r, y: c.y - sin(a) * r)
                        .onTapGesture { selected = pos; Haptics.tap() }
                        .accessibilityLabel(pos.formatted)
                }
            }
        }
    }
}

struct VerificationPanel: View {
    @EnvironmentObject var app: AppModel
    @State private var items: [Prediction] = []
    @State private var notes: [UUID: String] = [:]

    var body: some View {
        List {
            Section {
                Text("ZMF Reality Anchor: compare past forecasts with what really happened. The original prediction is preserved exactly as written.").font(.caption)
            }
            if items.isEmpty { Text("Nothing to verify yet.").font(.caption) }
            ForEach(items) { p in
                VStack(alignment: .leading, spacing: 6) {
                    PredictionRow(prediction: p)
                    TextField("What actually happened?", text: Binding(get: { notes[p.id] ?? "" }, set: { notes[p.id] = $0 }))
                        .textFieldStyle(.roundedBorder)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach([OutcomeStatus.confirmed, .partiallyConfirmed, .incorrect, .unresolved, .canceled, .tooVague], id: \.self) { s in
                                Button(s.rawValue) {
                                    app.verify(p, s, notes[p.id] ?? "")
                                    items.removeAll { $0.id == p.id }
                                }
                                .buttonStyle(.bordered).font(.caption)
                            }
                        }
                    }
                }
            }
            Section("Record a real-life event") { LifeEventRecorder() }
        }
        .scrollContentBackground(.hidden)
        .task { items = await app.engine.predictionsAwaitingVerification() }
    }
}

struct LifeEventRecorder: View {
    @EnvironmentObject var app: AppModel
    @State private var text = ""
    @State private var date = Date()
    @State private var personID: UUID?
    var body: some View {
        Picker("Person", selection: $personID) {
            Text("Choose…").tag(UUID?.none)
            ForEach(app.state.people) { Text($0.fullName).tag(Optional($0.id)) }
        }
        DatePicker("Date", selection: $date, displayedComponents: .date)
        TextField("What happened", text: $text)
        Button("Add to confirmed history") {
            guard let pid = personID, !text.isEmpty else { return }
            let d = DayStamp(date: date), t = text
            Task { await app.engine.recordLifeEvent(personID: pid, date: d, text: t) }
            text = ""
        }
    }
}

struct AccuracyPanel: View {
    @EnvironmentObject var app: AppModel
    @State private var includeTests = false
    @State private var verification = ""

    var body: some View {
        let r = AccuracyReport.build(predictions: app.state.predictions, people: app.state.people, includeTestData: includeTests)
        List {
            Toggle("Include synthetic test data", isOn: $includeTests)
            Section("Evidence-based forecasts") {
                row(r.overall)
                Text("Excluded: \(r.excludedFictional) fictional/horoscope entries, \(r.excludedVagueOrUnresolved) vague, unresolved or pending.").font(.caption2)
                if let m = r.brierModel, let b = r.brierBaseline {
                    Text(String(format: "Brier score %.3f vs base-rate baseline %.3f (lower is better)", m, b)).font(.caption)
                } else {
                    Text("No probabilistic forecasts verified yet, so no baseline comparison is possible.").font(.caption2)
                }
            }
            Section("By category") { ForEach(r.byCategory, id: \.label) { row($0) } }
            Section("By source") { ForEach(r.bySource, id: \.label) { row($0) } }
            Section("By method") { ForEach(r.byMethod, id: \.label) { row($0) } }
            Section("By person") { ForEach(r.byPerson, id: \.label) { row($0) } }
            Section("ZMF Destiny Archive") {
                Text("\(app.state.archive.count) chained records").font(.caption)
                Button("Verify hash chain") {
                    switch DestinyArchive.verify(app.state.archive) {
                    case .intact(let n, let head): verification = "Intact: \(n) records. Head \(head.prefix(16))…"
                    case .broken(let i, let reason): verification = "BROKEN at record \(i): \(reason)"
                    }
                }
                if !verification.isEmpty { Text(verification).font(.caption.monospaced()).textSelection(.enabled) }
                Text(DestinyArchive.honestyNotice).font(.caption2).foregroundStyle(.secondary)
                NavigationLink("Browse archive") { ArchiveBrowser() }
            }
        }
        .scrollContentBackground(.hidden)
    }

    func row(_ b: AccuracyReport.Bucket) -> some View {
        HStack {
            Text(b.label).font(.caption)
            Spacer()
            Text(b.accuracy.map { String(format: "%.0f%% of %d", $0 * 100, b.evaluated) } ?? "—").font(.caption.monospacedDigit())
        }
    }
}

struct ArchiveBrowser: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        List(app.state.archive.reversed()) { r in
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(r.sequence) \(r.kind.rawValue)").font(.caption.weight(.semibold))
                Text("\(r.recordedAt.formatted()) · expected \(r.expectedDate?.iso ?? "-") · \(r.modelVersion)").font(.caption2)
                Text(r.hash).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                if r.redacted { Text("Payload redacted after profile deletion").font(.caption2).foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Archive")
    }
}
