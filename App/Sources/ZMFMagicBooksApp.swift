import SwiftUI
import BackgroundTasks
import UserNotifications
import MagicBooksCore

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Background task identifiers must be registered before launch completes.
        BackgroundScheduler.register { task in
            Task { @MainActor in AppModel.shared.handleBackgroundTask(task) }
        }
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct ZMFMagicBooksApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.models)
                .environmentObject(app.audio)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
        }
        .onChange(of: phase) { _, newPhase in
            switch newPhase {
            case .active:
                Task { await app.cycle() }
            case .background:
                if app.settings.appLockEnabled { app.locked = true }
                BackgroundScheduler.schedule(earliest: nil)
            default: break
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        ZStack {
            if !app.loaded {
                CelestialBackdrop()
            } else if !app.settings.onboardingComplete {
                OnboardingView()
            } else {
                TabView {
                    LibraryView().tabItem { Label("Library", systemImage: "books.vertical") }
                    DestinyView().tabItem { Label("Destiny", systemImage: "moon.stars") }
                    PeopleView().tabItem { Label("People", systemImage: "person.2") }
                    ProductionView().tabItem { Label("Production", systemImage: "gearshape.2") }
                    SettingsView().tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                }
            }
            if app.locked { LockView() }
        }
        .overlay(alignment: .top) {
            if let b = app.banner {
                Text(b)
                    .font(.footnote)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 6)
                    .onTapGesture { app.banner = nil }
                    .task { try? await Task.sleep(nanoseconds: 6_000_000_000); app.banner = nil }
            }
        }
    }
}

struct LockView: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        ZStack {
            CelestialBackdrop()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Theme.gold)
                GoldHeading(text: "The library is sealed", size: 26)
                Button("Unlock with Face ID") { unlock() }.buttonStyle(.borderedProminent)
            }
        }
        .task { unlock() }
    }
    func unlock() { Task { if await AppLock.authenticate() { app.locked = false } } }
}
