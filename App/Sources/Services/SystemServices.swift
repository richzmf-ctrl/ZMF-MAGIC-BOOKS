import Foundation
import Security
import UserNotifications
import BackgroundTasks
import EventKit
import LocalAuthentication
import CryptoKit
import CommonCrypto
import MagicBooksCore

// MARK: Keychain — secure credential storage (e.g. an optional Hugging Face token)

enum Keychain {
    private static let service = "com.zmf.magicbooks"

    static func set(_ value: String, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

// MARK: Local notifications

final class NotificationService: @unchecked Sendable {
    static let shared = NotificationService()
    var enabled = true

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func post(id: String, title: String, body: String, at date: Date? = nil) {
        guard enabled else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let trigger: UNNotificationTrigger?
        if let d = date, d > Date().addingTimeInterval(5) {
            trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d), repeats: false)
        } else {
            trigger = nil
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }

    func cancel(_ ids: [String]) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }

    /// Handles engine events (new chapter, vault low, volume completed, verification ready).
    func handle(_ e: EngineEvent) {
        switch e {
        case .chapterPublished(let id, let name, let title, let date):
            post(id: "chapter-\(id)", title: "A new chapter for \(name)", body: "“\(title)” — \(date.longFormatted) is ready in the library.")
            cancel(["pending-\(id)"])
        case .volumeCompleted(_, let n, let title):
            post(id: "volume-\(n)-\(title)", title: "Book \(n) is complete", body: "“\(title)” has been bound and shelved.")
        case .vaultLow(let cid, let name, let days):
            post(id: "vault-\(cid)", title: "Future Vault running low", body: "Only \(days) chapter(s) of \(name)'s story are prepared. Open Magic Books to write ahead.")
        case .upcomingNotGenerated(let cid, let name, let date):
            post(id: "upcoming-\(cid)-\(date.iso)", title: "Upcoming chapter not yet written", body: "\(name)'s chapter for \(date.longFormatted) is still waiting. Open the app to generate it.")
        case .verificationReady(let n):
            post(id: "verify-\(DayStamp(date: Date()).iso)", title: "Predictions ready to check", body: "\(n) forecast(s) can now be compared with what really happened.")
        default:
            break
        }
    }
}

// MARK: Background tasks (opportunistic; iOS decides when they run)

enum BackgroundScheduler {
    static let processingID = "com.zmf.magicbooks.vault"
    static let refreshID = "com.zmf.magicbooks.refresh"

    static func register(handler: @escaping @Sendable (BGTask) -> Void) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: processingID, using: nil) { handler($0) }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: nil) { handler($0) }
    }

    static func schedule(earliest: Date?) {
        let p = BGProcessingTaskRequest(identifier: processingID)
        p.requiresNetworkConnectivity = false
        p.requiresExternalPower = false
        p.earliestBeginDate = earliest ?? Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(p)
        let r = BGAppRefreshTaskRequest(identifier: refreshID)
        r.earliestBeginDate = Date().addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
}

// MARK: EventKit (only with permission) and ICS import

enum CalendarService {
    static func requestAccess() async -> Bool {
        let store = EKEventStore()
        if #available(iOS 17.0, *) { return (try? await store.requestFullAccessToEvents()) ?? false }
        return false
    }

    /// Reads events for the next `days` days. Each becomes a PlannedEvent with the calendar item identifier as its source reference.
    static func upcomingEvents(days: Int = 45) -> [PlannedEvent] {
        let store = EKEventStore()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let start = Date(), end = Calendar.current.date(byAdding: .day, value: days, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred).map { e in
            let s = DayStamp(date: e.startDate), en = DayStamp(date: e.endDate.addingTimeInterval(e.isAllDay ? -1 : 0))
            return PlannedEvent(title: e.title ?? "Event", date: s, endDate: en > s ? en : nil, location: e.location ?? "",
                                notes: "", isTravel: PredictionCategory.infer(from: e.title ?? "") == .travel, isPublic: false,
                                source: .appleCalendar, sourceReference: "ek:\(e.calendarItemIdentifier)")
        }
    }
}

// MARK: Face ID app lock

enum AppLock {
    static func authenticate() async -> Bool {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { return true }
        return (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your Magic Books library")) ?? false
    }
}

// MARK: Encrypted backups (AES-GCM, PBKDF2-SHA256 key derivation)

enum BackupService {
    static let magic = Data("ZMFB1".utf8)
    static let rounds: UInt32 = 310_000

    static func deriveKey(_ password: String, salt: Data) -> SymmetricKey {
        var key = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        _ = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { Int8(bitPattern: $0) }, pw.count,
                                 s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &key, key.count)
        }
        return SymmetricKey(data: key)
    }

    static func encrypt(_ state: LibraryState, password: String) throws -> Data {
        let plain = try BookExporter.jsonArchive(state)
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let sealed = try AES.GCM.seal(plain, using: deriveKey(password, salt: salt))
        guard let combined = sealed.combined else { throw CocoaError(.coderInvalidValue) }
        return magic + salt + combined
    }

    static func decrypt(_ data: Data, password: String) throws -> LibraryState {
        guard data.count > 5 + 16 + 28, data.prefix(5) == magic else { throw CocoaError(.fileReadCorruptFile) }
        let salt = data.subdata(in: 5..<21)
        let box = try AES.GCM.SealedBox(combined: data.subdata(in: 21..<data.count))
        let plain = try AES.GCM.open(box, using: deriveKey(password, salt: salt))
        return try JSONFileStore.decoder.decode(LibraryState.self, from: plain)
    }
}
