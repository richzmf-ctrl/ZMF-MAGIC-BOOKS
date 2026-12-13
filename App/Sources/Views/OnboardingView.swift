import SwiftUI
import MagicBooksCore

struct OnboardingView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var models: ModelManager
    @State private var step = 0
    @State private var name = ""
    @State private var birth = Calendar.current.date(byAdding: .year, value: -25, to: Date())!
    @State private var consent = false
    @State private var romance = false
    @State private var synthetic = false

    var body: some View {
        ZStack {
            CelestialBackdrop()
            VStack(spacing: 22) {
                switch step {
                case 0: welcome
                case 1: register
                case 2: chooseModel
                default: finish
                }
            }
            .padding(24)
            .animation(.easeInOut, value: step)
        }
    }

    var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "book.closed.fill").font(.system(size: 64)).foregroundStyle(Theme.gold)
            GoldHeading(text: "ZMF Magic Books", size: 34)
            Text("The Chronicles of Destiny").font(Theme.serif(18).italic()).foregroundStyle(Theme.goldLight)
            Text("Every person has a story. Every day has a chapter. The future is still unwritten.")
                .font(Theme.serif(16)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.85))
            Text("Books are written by a local AI on your iPhone. They mix evidence-based possibilities, symbolic astrology and pure fiction — always labelled. Nothing here can see the future.")
                .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.6))
            Spacer()
            Button { step = 1 } label: { Text("Open the library").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
        }
    }

    var register: some View {
        VStack(alignment: .leading, spacing: 14) {
            GoldHeading(text: "Register the first protagonist")
            TextField("Full name", text: $name).textFieldStyle(.roundedBorder).textContentType(.name)
            DatePicker("Date of birth", selection: $birth, displayedComponents: .date)
            Toggle("This person (or their guardian) consents to having fictional books written about them", isOn: $consent)
            Toggle("Romance storylines allowed (adults only, voluntary)", isOn: $romance)
            Toggle("This is a synthetic test profile", isOn: $synthetic)
            Text("Only a name and date of birth are required. Missing details are never invented — you can add birth time, places, interests and plans later.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            HStack {
                Button("Back") { step = 0 }
                Spacer()
                Button("Continue") {
                    var p = Person(fullName: name.trimmingCharacters(in: .whitespaces), birthDate: DayStamp(date: birth))
                    p.consent.consentConfirmed = consent
                    p.consent.consentRecordedAt = Date()
                    p.consent.allowRomanceStorylines = romance
                    p.isSynthetic = synthetic
                    app.register(p)
                    step = 2
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !consent)
            }
        }
    }

    var chooseModel: some View {
        VStack(alignment: .leading, spacing: 14) {
            GoldHeading(text: "Summon the local oracle")
            Text("Chapters are written only by a genuine on-device language model. Without one, chapters wait in the queue — nothing is faked.")
                .font(.footnote).foregroundStyle(.secondary)
            Card {
                Text("Apple Intelligence").font(.headline)
                Text(AppleIntelligence.statusText).font(.caption).foregroundStyle(.secondary)
                Button("Use Apple Intelligence") { Task { await app.activateModel(ModelSpec.appleID); step = 3 } }
                    .disabled(!AppleIntelligence.isAvailable)
            }
            if let rec = ModelSpec.catalog.first(where: { $0.id == "qwen2.5-1.5b-instruct-q4_k_m" }) {
                Card {
                    Text("\(rec.name) · \(rec.quantization)").font(.headline)
                    Text("\(rec.license) · ~\(String(format: "%.1f", rec.approxSizeGB)) GB download over Wi-Fi").font(.caption).foregroundStyle(.secondary)
                    if let p = models.progress[rec.id] {
                        ProgressView(value: p)
                    } else if models.installed.contains(where: { $0.id == rec.id }) {
                        Button("Use \(rec.name)") { Task { await app.activateModel(rec.id); step = 3 } }
                    } else {
                        Button("Download") { models.download(rec, maxStorageGB: app.settings.maxModelStorageGB) }
                    }
                }
            }
            Spacer()
            Button("Skip for now — choose a model later in Settings") { step = 3 }.font(.footnote)
        }
    }

    var finish: some View {
        VStack(spacing: 18) {
            Spacer()
            GoldHeading(text: "The first page turns…", size: 28)
            Text("Your Future Vault will prepare the next \(app.settings.vaultBufferDays) days of chapters, starting \(app.settings.defaultStoryStart.longFormatted). Keep the app open for the first chapter; afterwards it writes ahead whenever iOS allows.")
                .multilineTextAlignment(.center).font(Theme.serif(15)).foregroundStyle(.white.opacity(0.85))
            Spacer()
            Button {
                Task { _ = await NotificationService.shared.requestAuthorization() }
                app.update { $0.settings.onboardingComplete = true }
                app.generateAllUpcoming()
            } label: { Text("Begin the chronicle").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
        }
    }
}
