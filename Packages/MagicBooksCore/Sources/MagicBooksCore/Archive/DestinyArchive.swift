import Foundation

public enum ArchiveRecordKind: String, Codable, Sendable {
    case predictionCreated = "Prediction created"
    case predictionRevised = "Prediction revision (original preserved)"
    case outcomeRecorded = "Outcome recorded"
    case chapterPublished = "Chapter published"
}

/// One link in the tamper-evident chain. `hash = SHA256(previousHash + canonical payload)`.
public struct ArchiveRecord: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var sequence: Int
    public var kind: ArchiveRecordKind
    public var subjectID: UUID
    public var recordedAt: Date
    public var expectedDate: DayStamp?
    public var payload: String
    public var payloadHash: String
    public var modelVersion: String
    public var previousHash: String
    public var hash: String
    /// Payload removed after a profile deletion. The chain stays verifiable through payloadHash.
    public var redacted: Bool = false
}

/// ZMF Destiny Archive: append-only, hash-chained log.
///
/// Honesty note: hashes make later edits *detectable* on this device, but the
/// timestamps come from the device clock. They are not independent proof that a
/// prediction existed at a given time (the clock or the whole chain could be
/// regenerated). Export the head hash somewhere external for stronger evidence.
public enum DestinyArchive {
    public static let genesisHash = String(repeating: "0", count: 64)
    public static let honestyNotice = "Local timestamps and SHA-256 hash chains make tampering on this device detectable, but they are not independent proof against device-clock manipulation or wholesale regeneration of the archive."

    public static func append(_ kind: ArchiveRecordKind, subject: UUID, payload: String, expectedDate: DayStamp?, model: String,
                              at date: Date, to chain: inout [ArchiveRecord]) -> ArchiveRecord {
        let prev = chain.last?.hash ?? genesisHash
        let payloadHash = Hashing.sha256Hex(payload)
        var rec = ArchiveRecord(sequence: chain.count, kind: kind, subjectID: subject, recordedAt: date, expectedDate: expectedDate,
                                payload: payload, payloadHash: payloadHash, modelVersion: model, previousHash: prev, hash: "")
        rec.hash = linkHash(rec)
        chain.append(rec)
        return rec
    }

    static func linkHash(_ r: ArchiveRecord) -> String {
        let material = [r.previousHash, String(r.sequence), r.kind.rawValue, r.subjectID.uuidString, r.recordedAt.iso8601,
                        r.expectedDate?.iso ?? "-", r.payloadHash, r.modelVersion].joined(separator: "|")
        return Hashing.sha256Hex(material)
    }

    public enum Verification: Equatable, Sendable {
        case intact(count: Int, head: String)
        case broken(atSequence: Int, reason: String)
    }

    public static func verify(_ chain: [ArchiveRecord]) -> Verification {
        var prev = genesisHash
        for (i, r) in chain.enumerated() {
            if r.sequence != i { return .broken(atSequence: i, reason: "Sequence gap") }
            if r.previousHash != prev { return .broken(atSequence: i, reason: "Previous-hash mismatch") }
            if !r.redacted && Hashing.sha256Hex(r.payload) != r.payloadHash { return .broken(atSequence: i, reason: "Payload was modified") }
            if linkHash(r) != r.hash { return .broken(atSequence: i, reason: "Record hash mismatch") }
            prev = r.hash
        }
        return .intact(count: chain.count, head: prev)
    }

    /// Confirms a stored prediction still matches the content archived when it was created.
    public static func originalMatches(_ p: Prediction, in chain: [ArchiveRecord]) -> Bool {
        guard let rec = chain.first(where: { $0.kind == .predictionCreated && $0.subjectID == p.id }) else { return false }
        return rec.payload == p.canonicalContent
    }
}

/// Accuracy tracking. Fictional and horoscope entries are excluded; vague outcomes are excluded, never counted as hits.
public struct AccuracyReport: Sendable {
    public struct Bucket: Sendable, Hashable {
        public var label: String
        public var evaluated: Int
        public var score: Double
        public var accuracy: Double? { evaluated == 0 ? nil : score / Double(evaluated) }
    }

    public var overall: Bucket
    public var byCategory: [Bucket]
    public var bySource: [Bucket]
    public var byMethod: [Bucket]
    public var byPerson: [Bucket]
    /// Brier score of stated probabilities vs. a base-rate ("climatology") baseline. Nil without probabilistic forecasts.
    public var brierModel: Double?
    public var brierBaseline: Double?
    public var excludedFictional: Int
    public var excludedVagueOrUnresolved: Int

    public static func build(predictions: [Prediction], people: [Person], includeTestData: Bool = false) -> AccuracyReport {
        let pool = predictions.filter { includeTestData || !$0.isTestData }
        let factual = pool.filter { $0.layer.countsTowardAccuracy && !$0.isRetrospective }
        let scored = factual.compactMap { p in p.status.score.map { (p, $0) } }

        func bucket(_ label: String, _ items: [(Prediction, Double)]) -> Bucket {
            Bucket(label: label, evaluated: items.count, score: items.reduce(0) { $0 + $1.1 })
        }
        func group(_ key: (Prediction) -> String) -> [Bucket] {
            Dictionary(grouping: scored, by: { key($0.0) }).map { bucket($0.key, $0.value) }.sorted { $0.label < $1.label }
        }
        let names = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.fullName) })

        // Brier: only predictions with an explicit probability.
        let prob = scored.filter { $0.0.probability != nil }
        var brierModel: Double?
        var brierBase: Double?
        if !prob.isEmpty {
            let baseRate = scored.map { $0.1 }.reduce(0, +) / Double(scored.count)
            brierModel = prob.map { pow($0.0.probability! - $0.1, 2) }.reduce(0, +) / Double(prob.count)
            brierBase = prob.map { pow(baseRate - $0.1, 2) }.reduce(0, +) / Double(prob.count)
        }

        return AccuracyReport(
            overall: bucket("All evidence-based forecasts", scored),
            byCategory: group { $0.category.rawValue },
            bySource: group { $0.evidence.first?.source.rawValue ?? "No source" },
            byMethod: group { $0.method.rawValue },
            byPerson: group { names[$0.personID] ?? "Unknown" },
            brierModel: brierModel, brierBaseline: brierBase,
            excludedFictional: pool.filter { !$0.layer.countsTowardAccuracy }.count,
            excludedVagueOrUnresolved: factual.filter { $0.status.score == nil }.count
        )
    }
}
