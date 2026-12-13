import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import MagicBooksCore

struct PeopleView: View {
    @EnvironmentObject var app: AppModel
    @State private var section = 0
    @State private var editing: Person?
    @State private var importingGED = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $section) {
                    Text("People").tag(0); Text("Characters").tag(1); Text("Constellation").tag(2); Text("Timeline").tag(3)
                }
                .pickerStyle(.segmented).padding()
                switch section {
                case 0: peopleList
                case 1: charactersList
                case 2: ConstellationView()
                default: RelationshipTimeline()
                }
            }
            .background(CelestialBackdrop(enabled: false))
            .navigationTitle("People")
            .toolbar {
                Menu {
                    Button { editing = Person(fullName: "", birthDate: DayStamp(year: 2000, month: 1, day: 1)) } label: { Label("Register a person", systemImage: "person.badge.plus") }
                    Button { importingGED = true } label: { Label("Import GEDCOM family tree", systemImage: "tree") }
                } label: { Image(systemName: "plus") }
            }
            .sheet(item: $editing) { p in PersonEditor(person: p, isNew: app.state.person(p.id) == nil) }
            .fileImporter(isPresented: $importingGED, allowedContentTypes: [UTType(filenameExtension: "ged") ?? .plainText, .plainText]) { r in
                if case .success(let url) = r { importGEDCOM(url) }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        }
    }

    var peopleList: some View {
        List {
            ForEach(app.state.people) { p in
                Button { editing = p } label: {
                    HStack {
                        PortraitView(seed: stableSeed(p.id), hair: p.appearance.hairColor, eyes: p.appearance.eyeColor, isFictional: false,
                                     photo: p.consent.allowReferencePhotos ? p.photoFileNames.first.flatMap(PhotoStore.image) : nil)
                            .frame(width: 44, height: 54)
                        VStack(alignment: .leading) {
                            Text(p.fullName).font(Theme.serif(16, .semibold))
                            Text("\(ChartCalculator.natal(for: p).sunSign.name) · born \(p.birthDate.longFormatted)\(p.isSynthetic ? " · synthetic" : "")").font(.caption2)
                            if !p.consent.consentConfirmed { Text("Consent not confirmed — no books will be written").font(.caption2).foregroundStyle(.orange) }
                        }
                    }
                }
            }
            .onDelete { idx in
                for i in idx { let id = app.state.people[i].id; Task { await app.engine.deletePerson(id) } }
            }
            Text("Register only consenting people (or their guardians). Real and fictional characters are always kept separate.").font(.caption2).foregroundStyle(.secondary)
        }
        .scrollContentBackground(.hidden)
    }

    var charactersList: some View {
        List {
            Section("Unwritten future characters (fictional)") {
                ForEach(app.state.characters.filter(\.isFictional)) { c in
                    NavigationLink { CharacterDetailView(characterID: c.id) } label: { CharacterRow(character: c) }
                }
            }
            Section("Registered real people") {
                ForEach(app.state.characters.filter { !$0.isFictional }) { c in
                    NavigationLink { CharacterDetailView(characterID: c.id) } label: { CharacterRow(character: c) }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    func importGEDCOM(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { message = "Could not read the file."; return }
        let r = GEDCOMImporter.parse(text)
        var ids: [String: UUID] = [:]
        var people: [Person] = []
        for ind in r.individuals where !ind.name.isEmpty {
            guard let b = ind.birth else { continue } // DOB is required and never guessed
            var p = Person(fullName: ind.name, birthDate: b)
            p.consent.consentConfirmed = false // must be confirmed per person
            ids[ind.xref] = p.id
            people.append(p)
        }
        let created = people.count
        let links = GEDCOMImporter.links(r)
        Task {
            for p in people { await app.engine.register(p) }
            for (parent, child) in links.parentChild { if let a = ids[parent], let b = ids[child] { _ = await app.engine.relate(a, b, as: .parent) } }
            for (a, b) in links.partners { if let x = ids[a], let y = ids[b] { _ = await app.engine.relate(x, y, as: .partner) } }
            for (a, b) in links.siblings { if let x = ids[a], let y = ids[b] { _ = await app.engine.relate(x, y, as: .sibling) } }
        }
        message = "Imported \(created) people with exact birth dates (\(r.individuals.count - created) skipped). Confirm consent for each before books are written."
    }
}

struct CharacterRow: View {
    let character: CharacterRecord
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack {
            PortraitView(seed: character.portraitSeed, hair: character.appearance.hairColor, eyes: character.appearance.eyeColor, isFictional: character.isFictional,
                         photo: photo)
                .frame(width: 40, height: 50)
            VStack(alignment: .leading) {
                Text(character.name).font(Theme.serif(15, .semibold))
                Text("\(character.kind.rawValue) · \(character.appearances.count) appearance(s)").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    var photo: UIImage? {
        guard let pid = character.personID, let p = app.state.person(pid), p.consent.allowReferencePhotos else { return nil }
        return p.photoFileNames.first.flatMap(PhotoStore.image)
    }
}

struct CharacterDetailView: View {
    @EnvironmentObject var app: AppModel
    let characterID: UUID

    var body: some View {
        if let c = app.state.character(characterID) {
            List {
                Section {
                    HStack(alignment: .top) {
                        CharacterRow(character: c)
                    }
                    if c.isFictional {
                        Text("Fictional character created by the Character Creation Agent. This is not a real person and is not someone the reader is destined to meet; the portrait is imaginary.").font(.caption2).foregroundStyle(.orange)
                    }
                }
                Section("CharacterDNA") {
                    info("Age", c.approximateAge.map(String.init) ?? "—")
                    if let d = c.fictionalBirthDate { info("Fictional birth date", d.longFormatted) }
                    info("Appearance", c.appearance.canonicalDescription)
                    info("Face", c.facialFeatures)
                    info("Personality", c.personality)
                    info("Career", c.career)
                    info("Education", c.education)
                    info("Interests", c.interests.joined(separator: ", "))
                    info("Hobbies", c.hobbies.joined(separator: ", "))
                    info("Background", c.background)
                    info("Narrative role", c.narrativeRole)
                    info("Possible meeting", c.meetingCircumstances)
                    info("Arc", c.developmentArc)
                }
                Section("Relationships") {
                    ForEach(app.state.relationships(of: c.id)) { r in
                        if let o = app.state.character(r.other(than: c.id)) {
                            NavigationLink { CharacterDetailView(characterID: o.id) } label: {
                                VStack(alignment: .leading) {
                                    Text("\(r.type.rawValue): \(o.name)")
                                    Text(r.nature.rawValue).font(.caption2).foregroundStyle(r.nature == .fictional ? Theme.burgundy : Theme.emerald)
                                }
                            }
                        }
                    }
                }
                Section("Appearances") {
                    ForEach(c.appearances.reversed(), id: \.chapterID) { a in
                        if let ch = app.state.chapter(a.chapterID), let col = app.state.collection(a.collectionID) {
                            Button("\(a.storyDate.longFormatted) — \(col.seriesTitle), ch. \(ch.number)") { app.openChapterID = ch.id }
                        }
                    }
                }
                let books = Set(c.appearances.map(\.collectionID)).compactMap { app.state.collection($0)?.seriesTitle }
                Section("Related books") { ForEach(books, id: \.self) { Text($0) } }
            }
            .navigationTitle(c.name)
        }
    }

    @ViewBuilder func info(_ k: String, _ v: String) -> some View {
        if !v.isEmpty { VStack(alignment: .leading) { Text(k).font(.caption2).foregroundStyle(.secondary); Text(v).font(.callout) } }
    }
}

struct PersonEditor: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) var dismiss
    @State var person: Person
    let isNew: Bool
    @State private var birth = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var cityQuery = ""
    @State private var lat = ""
    @State private var lon = ""
    @State private var newEvent = ""
    @State private var newEventDate = Date()
    @State private var newEventTravel = false
    @State private var newEventPublic = false
    @State private var newRoutine = ""
    @State private var routineDays: Set<Int> = []
    @State private var journal = ""
    @State private var relationTarget: UUID?
    @State private var relationType: RelationType = .friend
    @State private var photos: [PhotosPickerItem] = []
    @State private var importICS = false

    init(person: Person, isNew: Bool) {
        _person = State(initialValue: person)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Required") {
                    TextField("Full name", text: $person.fullName)
                    DatePicker("Date of birth", selection: $birth, displayedComponents: .date)
                }
                Section("Consent & privacy") {
                    Toggle("Consent confirmed (by the person or guardian)", isOn: $person.consent.consentConfirmed)
                    TextField("Consent note (who, how)", text: $person.consent.consentNote)
                    Toggle("Allow crossover appearances in others' books", isOn: $person.consent.allowCrossoverAppearances)
                    Toggle("Allow romance storylines (adults only)", isOn: $person.consent.allowRomanceStorylines)
                    Toggle("Allow Apple Calendar evidence", isOn: $person.consent.allowCalendarEvidence)
                    Toggle("Allow reference photographs", isOn: $person.consent.allowReferencePhotos)
                    Toggle("Synthetic test profile", isOn: $person.isSynthetic)
                }
                Section("Birth details (optional — never guessed)") {
                    Toggle("Birth time known", isOn: $hasTime)
                    if hasTime { DatePicker("Birth time", selection: $time, displayedComponents: .hourAndMinute) }
                    TextField("Birth city", text: $cityQuery)
                    ForEach(Gazetteer.search(cityQuery).prefix(4), id: \.self) { c in
                        Button("\(c.name), \(c.country)") {
                            person.birthCity = c.name; person.birthCountry = c.country; cityQuery = c.name
                            lat = String(c.point.latitude); lon = String(c.point.longitude); person.birthTimeZoneID = c.timeZoneID
                        }
                    }
                    TextField("Birth country", text: $person.birthCountry)
                    HStack { TextField("Latitude", text: $lat).keyboardType(.numbersAndPunctuation); TextField("Longitude (E+)", text: $lon).keyboardType(.numbersAndPunctuation) }
                    Picker("Birth time zone", selection: Binding(get: { person.birthTimeZoneID ?? "" }, set: { person.birthTimeZoneID = $0.isEmpty ? nil : $0 })) {
                        Text("Unknown").tag("")
                        ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section("Now") {
                    TextField("Current city or region", text: $person.currentRegion)
                    Picker("Time zone", selection: $person.timeZoneID) { ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) } }
                    TextField("Pronouns", text: $person.pronouns)
                }
                Section("Appearance (used verbatim for continuity)") {
                    TextField("Height", text: $person.appearance.height)
                    TextField("Hair colour", text: $person.appearance.hairColor)
                    TextField("Eye colour", text: $person.appearance.eyeColor)
                    TextField("Physical features", text: $person.appearance.physicalFeatures)
                    TextField("Clothing style", text: $person.appearance.clothingStyle)
                    if person.consent.allowReferencePhotos {
                        PhotosPicker(selection: $photos, maxSelectionCount: 3, matching: .images) { Label("Reference photographs (\(person.photoFileNames.count))", systemImage: "photo") }
                    }
                }
                Section("About") {
                    TextField("Personality", text: $person.personality, axis: .vertical)
                    TextField("Interests (comma separated)", text: list(\.interests))
                    TextField("Hobbies (comma separated)", text: list(\.hobbies))
                    TextField("Education", text: $person.education)
                    TextField("Career", text: $person.career)
                    TextField("Ambitions", text: $person.ambitions, axis: .vertical)
                    TextField("Current plans", text: $person.currentPlans, axis: .vertical)
                    TextField("Relationship status", text: $person.relationshipStatus)
                    TextField("Romantic preferences (only if volunteered)", text: $person.romanticPreferences)
                }
                Section("Upcoming events & travel") {
                    ForEach(person.upcomingEvents) { e in Text("\(e.date.longFormatted): \(e.title)\(e.isTravel ? " ✈︎" : "") · \(e.source.rawValue)").font(.caption) }
                        .onDelete { person.upcomingEvents.remove(atOffsets: $0) }
                    TextField("New plan", text: $newEvent)
                    DatePicker("Date", selection: $newEventDate, displayedComponents: .date)
                    Toggle("Travel", isOn: $newEventTravel)
                    Toggle("Public event", isOn: $newEventPublic)
                    Button("Add plan") {
                        guard !newEvent.isEmpty else { return }
                        person.upcomingEvents.append(PlannedEvent(title: newEvent, date: DayStamp(date: newEventDate), isTravel: newEventTravel, isPublic: newEventPublic))
                        newEvent = ""
                    }
                    if person.consent.allowCalendarEvidence {
                        Button("Import from Apple Calendar") {
                            Task {
                                if await CalendarService.requestAccess() {
                                    let ev = CalendarService.upcomingEvents()
                                    person.upcomingEvents.removeAll { $0.source == .appleCalendar }
                                    person.upcomingEvents += ev
                                }
                            }
                        }
                    }
                    Button("Import .ics calendar file") { importICS = true }
                }
                Section("Routines") {
                    ForEach(person.routines) { r in Text("\(r.title) — \(r.weekdays.map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: " "))").font(.caption) }
                        .onDelete { person.routines.remove(atOffsets: $0) }
                    TextField("New routine", text: $newRoutine)
                    HStack { ForEach(1...7, id: \.self) { d in
                        Button(Calendar.current.veryShortWeekdaySymbols[d - 1]) { if routineDays.contains(d) { routineDays.remove(d) } else { routineDays.insert(d) } }
                            .buttonStyle(.bordered).tint(routineDays.contains(d) ? Theme.gold : .gray)
                    } }
                    Button("Add routine") {
                        guard !newRoutine.isEmpty, !routineDays.isEmpty else { return }
                        person.routines.append(Routine(title: newRoutine, weekdays: routineDays.sorted()))
                        newRoutine = ""; routineDays = []
                    }
                }
                Section("Journal & life events") {
                    ForEach(person.journal) { j in Text("\(j.date.iso): \(j.text)").font(.caption) }
                    TextField("Journal entry for today", text: $journal, axis: .vertical)
                    Button("Add entry") { guard !journal.isEmpty else { return }; person.journal.append(JournalEntry(date: DayStamp(date: Date()), text: journal)); journal = "" }
                }
                if !isNew {
                    Section("Relationships (documented)") {
                        Picker("With", selection: $relationTarget) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(app.state.people.filter { $0.id != person.id }) { Text($0.fullName).tag(Optional($0.id)) }
                        }
                        Picker("Type", selection: $relationType) {
                            ForEach(RelationType.allCases.filter { ![.fictionalFriend, .fictionalRomanticInterest, .recurringSupporting].contains($0) }, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Button("Add relationship") { if let t = relationTarget { app.relate(person.id, t, relationType) } }
                    }
                }
            }
            .navigationTitle(isNew ? "New person" : person.firstName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(person.fullName.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .onAppear(perform: load)
            .onChange(of: photos) { _, items in
                Task {
                    for it in items { if let d = try? await it.loadTransferable(type: Data.self), let name = PhotoStore.save(d) { person.photoFileNames.append(name) } }
                    photos = []
                }
            }
            .fileImporter(isPresented: $importICS, allowedContentTypes: [UTType(filenameExtension: "ics") ?? .calendarEvent, .calendarEvent]) { r in
                if case .success(let url) = r {
                    let s = url.startAccessingSecurityScopedResource()
                    defer { if s { url.stopAccessingSecurityScopedResource() } }
                    if let t = try? String(contentsOf: url, encoding: .utf8) { person.upcomingEvents += ICSImporter.parse(t) }
                }
            }
        }
    }

    func list(_ kp: WritableKeyPath<Person, [String]>) -> Binding<String> {
        Binding(get: { person[keyPath: kp].joined(separator: ", ") },
                set: { person[keyPath: kp] = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } })
    }

    func load() {
        birth = person.birthDate.startDate(in: .current).addingTimeInterval(12 * 3600)
        if let t = person.birthTime {
            hasTime = true
            time = Calendar.current.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: Date()) ?? Date()
        }
        cityQuery = person.birthCity
        if let l = person.birthLocation { lat = String(l.latitude); lon = String(l.longitude) }
    }

    func save() {
        person.fullName = person.fullName.trimmingCharacters(in: .whitespaces)
        person.birthDate = DayStamp(date: birth)
        if hasTime {
            let c = Calendar.current.dateComponents([.hour, .minute], from: time)
            person.birthTime = BirthTime(hour: c.hour ?? 0, minute: c.minute ?? 0)
        } else { person.birthTime = nil }
        person.birthCity = cityQuery
        if let la = Double(lat), let lo = Double(lon), abs(la) <= 90, abs(lo) <= 180 { person.birthLocation = GeoPoint(latitude: la, longitude: lo) } else { person.birthLocation = nil }
        if person.consent.consentConfirmed && person.consent.consentRecordedAt == nil { person.consent.consentRecordedAt = Date() }
        if isNew { app.register(person) } else { app.save(person) }
        dismiss()
    }
}

/// ZMF Destiny Constellation: relationship graph. Solid lines = documented; dashed = fictional.
struct ConstellationView: View {
    @EnvironmentObject var app: AppModel
    @State private var selected: UUID?

    var body: some View {
        let chars = app.state.characters
        let rels = app.state.relationships
        let positions = layout(chars, rels)
        GeometryReader { geo in
            ZStack {
                Canvas { ctx, size in
                    for r in rels {
                        guard let a = positions[r.fromCharacterID], let b = positions[r.toCharacterID] else { continue }
                        var p = Path()
                        p.move(to: CGPoint(x: a.x * size.width, y: a.y * size.height))
                        p.addLine(to: CGPoint(x: b.x * size.width, y: b.y * size.height))
                        let style = r.nature == .documented ? StrokeStyle(lineWidth: r.type == .bestFriend ? 2.5 : 1.5) : StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        let color: Color = r.nature == .fictional ? Theme.burgundy : (r.type.isFamily ? Theme.emerald : Theme.gold)
                        ctx.stroke(p, with: .color(color.opacity(selected == nil || r.involves(selected!) ? 0.9 : 0.25)), style: style)
                    }
                    for ev in app.state.sharedEvents.suffix(12) {
                        let pts = ev.attendeeCharacterIDs.compactMap { positions[$0] }
                        guard pts.count > 1 else { continue }
                        let cx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count), cy = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
                        ctx.fill(Path(ellipseIn: CGRect(x: cx * size.width - 3, y: cy * size.height - 3, width: 6, height: 6)), with: .color(Theme.goldLight.opacity(0.6)))
                    }
                }
                ForEach(chars) { c in
                    if let p = positions[c.id] {
                        VStack(spacing: 2) {
                            Circle()
                                .fill(c.isFictional ? Theme.burgundy : (c.personID != nil && app.state.collections(forPerson: c.personID!).isEmpty == false ? Theme.gold : Theme.emerald))
                                .frame(width: selected == c.id ? 22 : 16, height: selected == c.id ? 22 : 16)
                                .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: c.isFictional ? 0 : 1))
                                .shadow(color: Theme.goldLight.opacity(0.6), radius: 6)
                            Text(c.name.split(separator: " ").first.map(String.init) ?? c.name).font(.caption2).foregroundStyle(.white)
                        }
                        .position(x: p.x * geo.size.width, y: p.y * geo.size.height)
                        .onTapGesture { selected = selected == c.id ? nil : c.id; Haptics.tap() }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                if let id = selected, let c = app.state.character(id) {
                    NavigationLink { CharacterDetailView(characterID: id) } label: { Label("Open \(c.name)", systemImage: "person.crop.circle") }.buttonStyle(.borderedProminent)
                }
                HStack(spacing: 12) {
                    legend(Theme.gold, "Protagonist / friend"); legend(Theme.emerald, "Family"); legend(Theme.burgundy, "Fictional (dashed)")
                }
                .font(.caption2)
            }
            .padding(8)
        }
    }

    func legend(_ c: Color, _ t: String) -> some View { HStack(spacing: 4) { Circle().fill(c).frame(width: 8, height: 8); Text(t) } }

    /// Small deterministic force-directed layout in unit coordinates.
    func layout(_ chars: [CharacterRecord], _ rels: [Relationship]) -> [UUID: CGPoint] {
        guard !chars.isEmpty else { return [:] }
        var pos: [UUID: CGPoint] = [:]
        for (i, c) in chars.enumerated() {
            let a = Double(i) / Double(chars.count) * 2 * .pi
            pos[c.id] = CGPoint(x: 0.5 + 0.35 * cos(a), y: 0.45 + 0.32 * sin(a))
        }
        for _ in 0..<120 {
            var force: [UUID: CGVector] = [:]
            for a in chars { for b in chars where a.id != b.id {
                let pa = pos[a.id]!, pb = pos[b.id]!
                let dx = pa.x - pb.x, dy = pa.y - pb.y
                let d2 = max(dx * dx + dy * dy, 0.0004)
                force[a.id, default: .zero].dx += 0.0009 * dx / d2
                force[a.id, default: .zero].dy += 0.0009 * dy / d2
            } }
            for r in rels {
                guard let pa = pos[r.fromCharacterID], let pb = pos[r.toCharacterID] else { continue }
                let dx = pb.x - pa.x, dy = pb.y - pa.y
                force[r.fromCharacterID, default: .zero].dx += dx * 0.05; force[r.fromCharacterID, default: .zero].dy += dy * 0.05
                force[r.toCharacterID, default: .zero].dx -= dx * 0.05; force[r.toCharacterID, default: .zero].dy -= dy * 0.05
            }
            for c in chars {
                var p = pos[c.id]!
                let f = force[c.id] ?? .zero
                p.x = min(0.92, max(0.08, p.x + max(-0.03, min(0.03, f.dx)) + (0.5 - p.x) * 0.01))
                p.y = min(0.85, max(0.08, p.y + max(-0.03, min(0.03, f.dy)) + (0.45 - p.y) * 0.01))
                pos[c.id] = p
            }
        }
        return pos
    }
}

/// Chronological relationship timeline (documented and fictional, clearly marked).
struct RelationshipTimeline: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        let s = app.state
        let rels = s.relationships.sorted { ($0.since ?? DayStamp(year: 1, month: 1, day: 1)) < ($1.since ?? DayStamp(year: 1, month: 1, day: 1)) }
        List {
            Section("Relationships") {
                ForEach(rels) { r in
                    if let a = s.character(r.fromCharacterID), let b = s.character(r.toCharacterID) {
                        VStack(alignment: .leading) {
                            Text("\(r.since?.longFormatted ?? "Before the story") — \(a.name) & \(b.name)").font(.caption.weight(.semibold))
                            Text("\(r.type.rawValue) · \(r.nature.rawValue)").font(.caption2).foregroundStyle(r.nature == .fictional ? Theme.burgundy : Theme.emerald)
                        }
                    }
                }
            }
            Section("Shared events & ripple effects (fiction)") {
                ForEach(s.sharedEvents.sorted { $0.date < $1.date }) { e in
                    VStack(alignment: .leading) {
                        Text("\(e.date.longFormatted) — \(e.title) @ \(e.location)").font(.caption.weight(.semibold))
                        Text(e.attendeeCharacterIDs.compactMap { s.character($0)?.name }.joined(separator: ", ")).font(.caption2)
                    }
                }
                ForEach(s.ripples.sorted { $0.date < $1.date }) { r in Text("\(r.date.iso): \(r.note)").font(.caption2) }
            }
        }
        .scrollContentBackground(.hidden)
    }
}

func stableSeed(_ id: UUID) -> UInt64 {
    var r = SeededRandom(string: id.uuidString)
    return r.next()
}
