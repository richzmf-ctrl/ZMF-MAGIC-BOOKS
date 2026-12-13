import Foundation

/// Small language models often wrap JSON in prose or code fences.
/// These helpers pull the first balanced JSON object/array out of a reply.
public enum JSONExtraction {
    public static func firstJSONObject(in text: String) -> String? {
        extractBalanced(text, open: "{", close: "}")
    }

    public static func firstJSONArray(in text: String) -> String? {
        extractBalanced(text, open: "[", close: "]")
    }

    public static func decode<T: Decodable>(_ type: T.Type, from text: String) -> T? {
        let candidates = [firstJSONObject(in: text), firstJSONArray(in: text), completeTruncated(text), text].compactMap { $0 }
        let decoder = JSONDecoder()
        for c in candidates {
            if let data = c.data(using: .utf8), let v = try? decoder.decode(T.self, from: data) { return v }
            // Repair common small-model mistakes: trailing commas and smart quotes.
            let repaired = repair(c)
            if let data = repaired.data(using: .utf8), let v = try? decoder.decode(T.self, from: data) { return v }
        }
        return nil
    }

    static func repair(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
        out = out.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)
        return out
    }

    /// A reply cut off by the token limit: close the open string and brackets so the
    /// complete leading part can still be decoded (later fields are simply missing).
    public static func completeTruncated(_ text: String) -> String? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        var stack: [Character] = []
        var inString = false, escape = false
        var out = ""
        var lastSafe = ""   // output up to the last complete value boundary
        for ch in text[start...] {
            out.append(ch)
            if inString {
                if escape { escape = false } else if ch == "\\" { escape = true } else if ch == "\"" { inString = false }
                continue
            }
            switch ch {
            case "\"": inString = true
            case "{", "[": stack.append(ch == "{" ? "}" : "]")
            case "}", "]":
                if !stack.isEmpty { stack.removeLast() }
                if stack.isEmpty { return out }
            case ",": lastSafe = String(out.dropLast())
            default: break
            }
        }
        guard !stack.isEmpty else { return nil }
        // Prefer dropping a half-written trailing element; fall back to closing the string.
        var candidate = lastSafe.isEmpty ? (inString ? out + "\"" : out) : lastSafe
        var depth: [Character] = []
        var s2 = false, e2 = false
        for ch in candidate {
            if s2 { if e2 { e2 = false } else if ch == "\\" { e2 = true } else if ch == "\"" { s2 = false }; continue }
            if ch == "\"" { s2 = true } else if ch == "{" { depth.append("}") } else if ch == "[" { depth.append("]") } else if ch == "}" || ch == "]" { if !depth.isEmpty { depth.removeLast() } }
        }
        if s2 { candidate += "\"" }
        candidate += String(depth.reversed())
        return candidate
    }

    private static func extractBalanced(_ text: String, open: Character, close: Character) -> String? {
        guard let start = text.firstIndex(of: open) else { return nil }
        var depth = 0
        var inString = false
        var escape = false
        var i = start
        while i < text.endIndex {
            let ch = text[i]
            if inString {
                if escape { escape = false }
                else if ch == "\\" { escape = true }
                else if ch == "\"" { inString = false }
            } else {
                if ch == "\"" { inString = true }
                else if ch == open { depth += 1 }
                else if ch == close {
                    depth -= 1
                    if depth == 0 { return String(text[start...i]) }
                }
            }
            i = text.index(after: i)
        }
        return nil
    }
}

public enum TextTools {
    public static func wordCount(_ s: String) -> Int {
        s.split { $0.isWhitespace || $0.isNewline }.count
    }

    /// Trims to roughly `maxWords` words, ending at a sentence boundary when possible.
    public static func truncate(_ s: String, maxWords: Int) -> String {
        let words = s.split(separator: " ", omittingEmptySubsequences: true)
        guard words.count > maxWords else { return s }
        var cut = words.prefix(maxWords).joined(separator: " ")
        if let r = cut.range(of: ".", options: .backwards), cut.distance(from: cut.startIndex, to: r.upperBound) > cut.count / 2 {
            cut = String(cut[..<r.upperBound])
        }
        return cut
    }

    public static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    public static func paragraphs(_ s: String) -> [String] {
        s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Removes chat-template artefacts some small models emit.
    public static func cleanModelOutput(_ s: String) -> String {
        var t = s
        for marker in ["<|im_end|>", "<|eot_id|>", "<end_of_turn>", "</s>", "<|endoftext|>", "<|end|>"] {
            t = t.replacingOccurrences(of: marker, with: "")
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
