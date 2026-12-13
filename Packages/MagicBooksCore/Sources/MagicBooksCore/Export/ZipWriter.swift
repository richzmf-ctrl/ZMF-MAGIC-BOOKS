import Foundation

/// Minimal ZIP (stored, no compression) writer — enough for valid EPUB and DOCX containers.
public struct ZipWriter {
    private struct Entry { let name: Data; let crc: UInt32; let size: UInt32; let offset: UInt32 }
    private var body = Data()
    private var entries: [Entry] = []

    public init() {}

    private static func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

    // Fixed DOS timestamp (2026-01-01) keeps exports reproducible.
    private static let dosTime: UInt16 = 0
    private static let dosDate: UInt16 = UInt16(((2026 - 1980) << 9) | (1 << 5) | 1)

    public mutating func add(_ path: String, _ data: Data) {
        let name = Data(path.utf8)
        let crc = Hashing.crc32(data)
        let offset = UInt32(body.count)
        var h = Data()
        h += Self.le32(0x04034b50); h += Self.le16(20); h += Self.le16(0x0800); h += Self.le16(0)
        h += Self.le16(Self.dosTime); h += Self.le16(Self.dosDate)
        h += Self.le32(crc); h += Self.le32(UInt32(data.count)); h += Self.le32(UInt32(data.count))
        h += Self.le16(UInt16(name.count)); h += Self.le16(0)
        body += h; body += name; body += data
        entries.append(Entry(name: name, crc: crc, size: UInt32(data.count), offset: offset))
    }

    public mutating func add(_ path: String, _ text: String) { add(path, Data(text.utf8)) }

    public func finish() -> Data {
        var out = body
        let cdStart = UInt32(out.count)
        var cd = Data()
        for e in entries {
            cd += Self.le32(0x02014b50); cd += Self.le16(20); cd += Self.le16(20); cd += Self.le16(0x0800); cd += Self.le16(0)
            cd += Self.le16(Self.dosTime); cd += Self.le16(Self.dosDate)
            cd += Self.le32(e.crc); cd += Self.le32(e.size); cd += Self.le32(e.size)
            cd += Self.le16(UInt16(e.name.count)); cd += Self.le16(0); cd += Self.le16(0); cd += Self.le16(0); cd += Self.le16(0)
            cd += Self.le32(0); cd += Self.le32(e.offset); cd += e.name
        }
        out += cd
        out += Self.le32(0x06054b50); out += Self.le16(0); out += Self.le16(0)
        out += Self.le16(UInt16(entries.count)); out += Self.le16(UInt16(entries.count))
        out += Self.le32(UInt32(cd.count)); out += Self.le32(cdStart); out += Self.le16(0)
        return out
    }

    /// Lists entry names (used by tests to validate archives).
    public static func entryNames(in zip: Data) -> [String] {
        var names: [String] = []
        let bytes = [UInt8](zip)
        var i = 0
        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        while i + 30 <= bytes.count, u32(i) == 0x04034b50 {
            let size = u32(i + 18), nlen = u16(i + 26), xlen = u16(i + 28)
            names.append(String(decoding: bytes[(i + 30)..<(i + 30 + nlen)], as: UTF8.self))
            i += 30 + nlen + xlen + size
        }
        return names
    }
}
