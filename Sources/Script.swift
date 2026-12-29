import Foundation

/// One speakable word in a script.
struct ScriptWord {
    let text: String      // as displayed
    let norm: String      // lowercased letters and digits only, for voice matching
    let emphasis: Bool
}

enum Segment {
    case word(Int)        // index into ParsedScript.words
    case text(String)     // punctuation-only token, e.g. an em dash
    case cue(String)      // [PAUSE], [SLIDE], [LOOK UP] …
}

enum Block {
    case heading(String)
    case paragraph([Segment])
}

struct ParsedScript {
    var blocks: [Block] = []
    var words: [ScriptWord] = []
    var norms: [String] = []
    /// Seconds to hold before reaching the word at this index (constant-speed mode).
    var holds: [Int: Double] = [:]
}

/// Turns a Markdown-ish script into blocks, words and cues.
///
/// Syntax:
///   # Heading           section label (not spoken)
///   [PAUSE] [PAUSE 3]   cue; pauses hold the scroll (default 2 s)
///   [SLIDE] [ANYTHING]  coloured cue marker
///   **word** or *word*  emphasis
///   // note             ignored
///   blank line          new paragraph
enum ScriptParser {
    static func parse(_ text: String) -> ParsedScript {
        var out = ParsedScript()
        var paragraph: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.joined(separator: " ")
            paragraph.removeAll()
            let segments = tokenize(joined, into: &out)
            if !segments.isEmpty { out.blocks.append(.paragraph(segments)) }
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flushParagraph(); continue }
            if line.hasPrefix("//") || line.hasPrefix("<!--") { continue }
            if line.hasPrefix("#") {
                flushParagraph()
                let title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { out.blocks.append(.heading(title)) }
                continue
            }
            if line.count >= 3 && line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" }) {
                flushParagraph()
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                flushParagraph()
                paragraph.append(String(line.dropFirst(2)))
                flushParagraph()
                continue
            }
            if line.hasPrefix(">") {
                paragraph.append(line.drop(while: { $0 == ">" }).trimmingCharacters(in: .whitespaces))
                continue
            }
            paragraph.append(line)
        }
        flushParagraph()
        out.norms = out.words.map { $0.norm }
        return out
    }

    private static func tokenize(_ s: String, into out: inout ParsedScript) -> [Segment] {
        var segments: [Segment] = []
        var emphasis = false
        var current = ""
        var currentEmphasis = false
        let chars = Array(s)

        func flushWord() {
            guard !current.isEmpty else { return }
            let n = normalise(current)
            if n.isEmpty {
                segments.append(.text(current))
            } else {
                out.words.append(ScriptWord(text: current, norm: n, emphasis: currentEmphasis))
                segments.append(.word(out.words.count - 1))
            }
            current = ""
        }

        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "[", let close = chars[(i + 1)...].firstIndex(of: "]") {
                flushWord()
                let label = String(chars[(i + 1)..<close]).trimmingCharacters(in: .whitespaces)
                if !label.isEmpty {
                    segments.append(.cue(label))
                    if let hold = holdSeconds(for: label) { out.holds[out.words.count] = hold }
                }
                i = close + 1
                continue
            }
            let atBoundary = current.isEmpty || i + 1 == chars.count || !chars[i + 1].isLetter
            if c == "*" || (c == "_" && atBoundary) {
                var j = i
                while j < chars.count && chars[j] == c { j += 1 }
                emphasis.toggle()
                i = j
                continue
            }
            if c.isWhitespace {
                flushWord()
                i += 1
                continue
            }
            if current.isEmpty { currentEmphasis = emphasis }
            current.append(c)
            i += 1
        }
        flushWord()
        return segments
    }

    static func normalise(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func holdSeconds(for label: String) -> Double? {
        let u = label.uppercased()
        guard u.contains("PAUSE") || u.contains("BREATH") || u.contains("BEAT") else { return nil }
        let numbers = u.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
        if let n = numbers.first, n > 0 { return min(n, 30) }
        return u.contains("BREATH") ? 1.5 : 2
    }
}

/// Finds where the speaker is in the script from the last few recognised words.
enum VoiceMatcher {
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.count >= 4, b.count >= 4 else { return false }
        if a.hasPrefix(b) || b.hasPrefix(a) { return true }
        return distance(a, b) <= (max(a.count, b.count) >= 8 ? 2 : 1)
    }

    /// Returns the index of the next word to be read, or nil without a confident match.
    static func nextIndex(spoken raw: [String], script: [String], current: Int) -> Int? {
        let spoken = raw.filter { !$0.isEmpty }
        guard let last = spoken.last, !script.isEmpty else { return nil }
        let lo = max(0, current - 2)
        let hi = min(script.count - 1, current + 30)
        guard lo <= hi else { return nil }

        var bestEnd = -1
        var bestScore = -Double.infinity
        var bestMatched = 0
        for end in lo...hi where similar(last, script[end]) {
            var matched = 1
            var s = spoken.count - 2
            var j = end - 1
            var misses = 0
            while s >= 0, j >= 0, misses <= 2 {
                if similar(spoken[s], script[j]) {
                    matched += 1; s -= 1; j -= 1
                } else if s > 0 && similar(spoken[s - 1], script[j]) {
                    s -= 1; misses += 1          // an extra spoken word (ad-lib)
                } else {
                    j -= 1; misses += 1          // a skipped script word
                }
            }
            let score = Double(matched) - Double(abs(end - current)) * 0.05
            if score > bestScore {
                bestScore = score; bestEnd = end; bestMatched = matched
            }
        }
        guard bestEnd >= 0 else { return nil }
        let jump = bestEnd - current
        if bestMatched >= 2 || (jump >= -1 && jump <= 2) { return bestEnd + 1 }
        return nil
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }
}
