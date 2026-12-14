import Foundation

public protocol LibraryStore: Sendable {
    func load() throws -> LibraryState?
    func save(_ state: LibraryState) throws
}

/// Atomic JSON persistence. On iOS the file is written with Complete file protection
/// (encrypted while the device is locked) inside the app's sandbox.
public final class JSONFileStore: LibraryStore, @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()

    public init(url: URL) { self.url = url }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ZMFMagicBooks", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("library.json")
    }

    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601withFractional
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601withFractional
        return d
    }

    public func load() throws -> LibraryState? {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Self.decoder.decode(LibraryState.self, from: Data(contentsOf: url))
        } catch {
            // Never let an unreadable file be silently overwritten by an empty library: keep a copy beside it.
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = url.deletingLastPathComponent().appendingPathComponent("library-unreadable-\(stamp).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            throw error
        }
    }

    public func save(_ state: LibraryState) throws {
        lock.lock(); defer { lock.unlock() }
        let data = try Self.encoder.encode(state)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }
}

public final class InMemoryStore: LibraryStore, @unchecked Sendable {
    private let lock = NSLock()
    private var state: LibraryState?
    public private(set) var saveCount = 0
    public init(_ s: LibraryState? = nil) { state = s }
    public func load() throws -> LibraryState? { lock.lock(); defer { lock.unlock() }; return state }
    public func save(_ s: LibraryState) throws { lock.lock(); state = s; saveCount += 1; lock.unlock() }
}

public extension JSONEncoder.DateEncodingStrategy {
    static var iso8601withFractional: JSONEncoder.DateEncodingStrategy {
        .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(date.iso8601)
        }
    }
}

public extension JSONDecoder.DateDecodingStrategy {
    static var iso8601withFractional: JSONDecoder.DateDecodingStrategy {
        .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: s) { return d }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
    }
}
