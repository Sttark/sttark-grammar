import AppKit
import Security

enum Kind: String {
    case spelling, grammar, capitals, tidy

    var label: String {
        switch self {
        case .spelling: return "Spelling"
        case .grammar: return "Grammar"
        case .capitals: return "Capitals"
        case .tidy: return "Tidy up"
        }
    }

    /// Sttark brand status colors: red for a wrong word, yellow for grammar and capitals, blue for a tidy-up offer.
    /// The card always says which in words too.
    var color: NSColor {
        switch self {
        case .spelling: return Brand.red
        case .grammar, .capitals: return Brand.yellow
        case .tidy: return Brand.blue
        }
    }
}

struct Issue {
    var id = UUID()
    var range: NSRange          // UTF-16 range, same units the Accessibility API uses
    let original: String
    let suggestion: String
    let kind: Kind
    let reason: String

    var ignoreKey: String { original + "\u{1}" + suggestion }
    var hasFix: Bool { original != suggestion }

    func shifted(by d: Int) -> Issue {
        var c = self
        c.id = UUID()
        c.range.location += d
        return c
    }
}

/// A Claude model from the two lower tiers (Haiku and Sonnet). The menu offers the newest two of each that
/// the API lists (refreshed daily), so a new Haiku or Sonnet shows up without an app update.
struct Model: RawRepresentable, Hashable {
    let rawValue: String
    init?(rawValue: String) {
        guard rawValue.hasPrefix("claude-haiku-") || rawValue.hasPrefix("claude-sonnet-") else { return nil }
        self.rawValue = rawValue
    }

    /// Takes over when another model's safety check declines a message.
    static let haiku = Model(rawValue: "claude-haiku-4-5")!
    /// The last list from the API, or this one until the first list arrives.
    static var available: [Model] = UserDefaults.standard.stringArray(forKey: "models")?.compactMap(Model.init)
        ?? ["claude-haiku-5-5", "claude-haiku-4-5", "claude-sonnet-5-6", "claude-sonnet-5-5"].compactMap(Model.init) {
        didSet { UserDefaults.standard.set(available.map(\.rawValue), forKey: "models") }
    }

    static func newest(sonnet: Bool, in list: [Model] = available) -> Model? {
        list.filter { $0.isSonnet == sonnet }.max { $1.isNewer(than: $0) }
    }

    /// The model to use: the newest Sonnet until the user picks one, then their pick, until a newer model of the
    /// same kind comes out. `newestThen` is the newest of that kind when they picked, so an older model picked
    /// on purpose stays until the next release. A pick saved without it moves to the newest.
    static func toUse(picked: Model?, newestThen: Model?, in list: [Model] = available) -> Model {
        guard let picked else { return newest(sonnet: true, in: list) ?? Model(rawValue: "claude-sonnet-5-6")! }
        guard let now = newest(sonnet: picked.isSonnet, in: list) else { return picked }
        if let newestThen, !now.isNewer(than: newestThen) { return picked }
        return now.isNewer(than: picked) ? now : picked
    }

    var isSonnet: Bool { rawValue.hasPrefix("claude-sonnet-") }
    /// "5.5" from "claude-haiku-5-5"; a date on the end (older ids) is left off.
    var version: String { rawValue.split(separator: "-").dropFirst(2).filter { $0.count < 8 }.joined(separator: ".") }
    func isNewer(than other: Model) -> Bool { version.compare(other.version, options: .numeric) == .orderedDescending }
    /// The next older model of the same kind.
    var older: Model? {
        Model.available.filter { $0.isSonnet == isSonnet && isNewer(than: $0) }.max { $1.isNewer(than: $0) }
    }
    var label: String { "\(isSonnet ? "Sonnet" : "Haiku") \(version)\(isSonnet ? " (slower, smarter)" : " (fast)")" }

    /// Dollars per million tokens, input and output, for the cost in the menu.
    var price: (Double, Double) {
        switch rawValue {
        case "claude-haiku-5-5": return (0.10, 0.50)
        case _ where rawValue.hasPrefix("claude-haiku-4"): return (1, 5)
        case "claude-sonnet-4-6": return (3, 15)
        case _ where isSonnet: return (2, 10)
        default: return (1, 5)
        }
    }

    /// The least thinking each model allows. Sonnet 5.5 takes "between_tools"; Haiku 5.5 and Sonnet 5 take
    /// "disabled"; Haiku 4.5 doesn't think unless asked and has no effort setting. Sonnet 5.6 refuses to turn
    /// thinking off, so it and every later model just get low effort.
    func settings(_ body: inout [String: Any], _ outputConfig: inout [String: Any]) {
        if rawValue.hasPrefix("claude-haiku-4") { return }
        outputConfig["effort"] = "low"
        switch rawValue {
        case "claude-sonnet-5-5": body["thinking"] = ["type": "between_tools"]
        case "claude-haiku-5-5", "claude-sonnet-5", "claude-sonnet-4-6": body["thinking"] = ["type": "disabled"]
        default: break
        }
    }

    /// The newest two Haiku and newest two Sonnet models from the API's list, newest first within each.
    static func refresh(key: String) async {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]] else { return }
        // ids like claude-haiku-4-5-20251001 also answer to claude-haiku-4-5; keep the short form
        let ids = list.compactMap { $0["id"] as? String }.map { id -> String in
            let parts = id.split(separator: "-")
            return parts.last.map { $0.count == 8 && Int($0) != nil } == true ? parts.dropLast().joined(separator: "-") : id
        }
        // numbered releases only, so a preview or special version never becomes everyone's model
        let models = ids.compactMap(Model.init).filter { $0.version.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) != nil }
        let pick = { (sonnet: Bool) in Array(models.filter { $0.isSonnet == sonnet }.sorted { $0.isNewer(than: $1) }.prefix(2)) }
        let (haikus, sonnets) = (pick(false), pick(true))
        if !haikus.isEmpty && !sonnets.isEmpty { await MainActor.run { available = haikus + sonnets } }
    }
}

/// Claude's tidied-up copy of a whole message, as lines to put in the box.
struct Tidy {
    struct Line { var text: String; var marker: String?; var blankBefore: Bool }   // marker: "- " or "1. "
    var lines: [Line]
    var bold: [String]          // phrases to make bold
    var summary: String

    init(lines: [Line], bold: [String], summary: String) {
        self.lines = lines
        self.bold = bold
        self.summary = summary
    }

    /// The tidied text cut at its "[picture N]" lines: one piece for each run of text around the pictures, in
    /// order, or nil if the pictures didn't all come back once, in order.
    func split(pictures n: Int) -> [Tidy]? {
        var pieces: [[Line]] = [[]], next = 1
        for l in lines {
            if let m = l.text.range(of: #"^\[picture (\d+)\]$"#, options: .regularExpression), l.marker == nil {
                guard Int(l.text[m].dropFirst(9).dropLast()) == next else { return nil }
                next += 1
                pieces.append([])
            } else {
                pieces[pieces.count - 1].append(l)
            }
        }
        guard next == n + 1 else { return nil }
        return pieces.map { ls in
            var ls = ls
            if !ls.isEmpty { ls[0].blankBefore = false }
            return Tidy(lines: ls, bold: bold, summary: summary)
        }
    }

    /// Reads Claude's copy: "- " and "1. " lines are list items, empty lines are blank lines, **x** is bold.
    /// Then the fixed layout rules: a list's intro line is a line of its own right above its items, with a
    /// blank line above the intro and below the list wherever there's text there.
    init(_ text: String, summary: String) {
        self.summary = summary
        var bold: [String] = []
        var out: [Line] = []
        var blank = false
        for raw in text.components(separatedBy: "\n") {
            var t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { blank = !out.isEmpty; continue }
            var marker: String?
            if let m = t.range(of: #"^([-*•]|\d+[.)])\s+"#, options: .regularExpression) {
                marker = t[m].first!.isNumber ? "1. " : "- "
                t = String(t[m.upperBound...])
            }
            while let r = t.range(of: #"\*\*([^*]+)\*\*"#, options: .regularExpression) {
                let inner = String(t[r].dropFirst(2).dropLast(2))
                bold.append(inner)
                t.replaceSubrange(r, with: inner)
            }
            out.append(Line(text: t, marker: marker, blankBefore: blank))
            blank = false
        }
        // One numbered line on its own isn't a list: it's an answer to a numbered question ("1 yes"), and stays a
        // line of text with its number
        for i in out.indices where out[i].marker == "1. " {
            let alone = (i == 0 || out[i - 1].marker == nil) && (i == out.count - 1 || out[i + 1].marker == nil)
            if alone {
                let line = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { $0.hasSuffix(out[i].text) && $0.first?.isNumber == true }
                let n = line.map { String($0.prefix { $0.isNumber }) }
                out[i].text = "\(n ?? "1"). " + out[i].text
                out[i].marker = nil
            }
        }
        var k = 0
        while k < out.count {
            if out[k].marker != nil && (k == 0 || out[k - 1].marker == nil) {
                out[k].blankBefore = false                       // items sit right under their intro
                if k > 0 {
                    // an intro that shares its line with other sentences gets a line of its own
                    let intro = out[k - 1].text as NSString
                    let cut = intro.range(of: #"[.!?]\s+(?=[^.!?]*:$)"#, options: .regularExpression)
                    if cut.location != NSNotFound {
                        let before = intro.substring(to: cut.location + 1), rest = intro.substring(from: cut.upperBound)
                        out[k - 1].text = before
                        out.insert(Line(text: rest, marker: nil, blankBefore: true), at: k)
                        k += 1
                    } else if k > 1 { out[k - 1].blankBefore = true }
                }
                var e = k
                while e + 1 < out.count && out[e + 1].marker != nil { e += 1; out[e].blankBefore = false }
                if e + 1 < out.count { out[e + 1].blankBefore = true }
                k = e + 1
            } else { k += 1 }
        }
        lines = out
        self.bold = bold
    }

    /// The plain copy, for plain text boxes: list markers typed out and blank lines as empty lines.
    func plain(blankLines: Bool = true) -> String {
        var n = 0
        return lines.map { l in
            n = l.marker == "1. " ? n + 1 : 0
            let m = l.marker == "1. " ? "\(n). " : (l.marker ?? "")
            return (l.blankBefore && blankLines ? "\n" : "") + m + l.text
        }.joined(separator: "\n")
    }

    /// The formatted copy, for rich boxes (the Claude app, Slack, Asana, Gmail): paragraphs, real lists, bold,
    /// and an empty paragraph for each blank line unless the box already spaces its paragraphs.
    func html(blankLines: Bool = true) -> String {
        func esc(_ t: String) -> String {
            var e = t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            for b in bold { e = e.replacingOccurrences(of: esc0(b), with: "<strong>" + esc0(b) + "</strong>") }
            return e
        }
        func esc0(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        var out = "", open: String?
        for l in lines {
            let tag = l.marker == "1. " ? "ol" : l.marker == "- " ? "ul" : nil
            if open != tag, let o = open { out += "</\(o)>"; open = nil }
            if l.blankBefore && blankLines { out += "<p><br></p>" }
            if let tag {
                if open == nil { out += "<\(tag)>"; open = tag }
                // plain list items: Gmail spaces out a paragraph inside an item, and editors that need one add it
                out += "<li>\(esc(l.text))</li>"
            } else {
                out += "<p>\(esc(l.text))</p>"
            }
        }
        if let o = open { out += "</\(o)>" }
        return out
    }

    /// The spell check's fixes that the tidied text still lacks, put in: Claude's tidy-up doesn't always repeat
    /// them (it left "draft a google chat" alone while the spell check had Draft, Google and Chat). A fix goes in
    /// where its word sits the same number of times, whole and with the same capitals, in the message and the
    /// tidied text: the n-th one in the message is the n-th one there.
    func including(_ fixes: [Issue], from source: NSString) -> Tidy {
        var text = lines.map(\.text).joined(separator: "\n") as NSString
        var changed = false
        for f in fixes.sorted(by: { $0.range.location > $1.range.location }) where f.hasFix && !f.original.contains("\n") {
            let word = NSRegularExpression.escapedPattern(for: f.original)
            guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}'’])" + word + "(?![\\p{L}\\p{N}'’])") else { continue }
            let inSource = re.matches(in: source as String, range: NSRange(location: 0, length: source.length)).map(\.range)
            let inTidy = re.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map(\.range)
            guard !inSource.isEmpty, inSource.count == inTidy.count, let n = inSource.firstIndex(where: { $0.location == f.range.location }) else { continue }
            text = text.replacingCharacters(in: inTidy[n], with: f.suggestion) as NSString
            changed = true
        }
        guard changed else { return self }
        let fixed = (text as String).components(separatedBy: "\n")
        guard fixed.count == lines.count else { return self }
        var t = self
        for i in t.lines.indices { t.lines[i].text = fixed[i] }
        return t
    }

    /// Web and email addresses and paths exactly as you typed them: Claude's tidy-up sometimes capitalizes a
    /// dictionary name inside one ("docs.sttark.com" -> "docs.Sttark.com"), which breaks the link.
    func keepingAddresses(from source: String) -> Tidy {
        let src = source as NSString
        let addresses = Set(Diff.links(in: source).map { src.substring(with: $0) }.filter { !$0.hasPrefix("@") })
        guard !addresses.isEmpty else { return self }
        var t = self
        for i in t.lines.indices {
            let line = NSMutableString(string: t.lines[i].text)
            for a in addresses {
                var at = 0
                while at < line.length {
                    let r = line.range(of: a, options: .caseInsensitive, range: NSRange(location: at, length: line.length - at))
                    guard r.location != NSNotFound else { break }
                    line.replaceCharacters(in: r, with: a)
                    at = r.location + (a as NSString).length
                }
            }
            t.lines[i].text = line as String
        }
        return t
    }

    /// For the card: markers shown as they'll look, numbered within each list.
    var preview: String {
        var n = 0
        return lines.map { l in
            n = l.marker == "1. " ? n + 1 : 0
            let m = l.marker == "1. " ? "\(n). " : l.marker == "- " ? "\u{2022} " : ""
            return (l.blankBefore ? "\n" : "") + m + l.text
        }.joined(separator: "\n")
    }
}

/// The tidy-up check: Claude's cleaned-up copy of the whole message.
enum TidyChecker {
    static let system = """
    You tidy up the layout of a message the user is typing in another app, so it's easier to read. Return the whole message in "tidied".
    Work in two steps. First correct the words. Then decide the layout from the corrected message, as if it had been typed that way, and apply every rule below. A spelling fix is never the whole job when the layout rules call for more.
    - Fix clear spelling and grammar mistakes, in American spelling (judgment, color, organize), the same as the spell check. A misspelled word becomes the word its letters spell ("grammer" -> "grammar"), never a brand, product or name the message doesn't already use.
    - Split a paragraph that runs separate points together. In a message with several paragraphs, put a blank line between them.
    - Count the separate things the message lists, asks for or asks about. Three or more, whether in one sentence (a request naming four things to cover counts) or across a few in a row (three or more questions in a row count), always become a list; this is not a judgment call, with every one of those things in it: a line of its own introducing the list that ends with a colon, then one item per line starting with "- ", or "1. ", "2. " when the order matters. Items start with a capital letter and have no period.
    - Wrap in **double asterisks** the one or two things a reader must not miss in a long message: a deadline or a required action, or else the one sentence that states the main point, so someone skimming still gets it. Bold the whole sentence or phrase, copied exactly. None in a short or casual message.
    - An @mention at the start of the message stays first, on the same line as the words right after it.
    - A line that starts with a number answering a numbered question ("1 yes", "2: the blue one") is an answer, not a list. Keep its number at the start, as written.
    - A line like [picture 1] marks a picture in the message. Keep every one exactly as written, on a line of its own, in the same order, with the same text before and after it. Never move text across a picture.
    - Keep the user's words, voice and meaning. Reword only as much as a list needs to read well. Never add, drop or soften a point. Keep greetings and sign-offs as they are.
    If the layout is already fine, return the message unchanged and set "changed" to false. "summary" says what you changed in at most 12 plain words.
    """

    static let schema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["changed", "tidied", "summary"],
        "properties": ["changed": ["type": "boolean"], "tidied": ["type": "string"], "summary": ["type": "string"]],
    ]

    /// A dictionary word the text has (Sttark) that came back a letter off (Stark) is put back as the text spells it.
    static func keepWords(_ tidied: String, from text: String, words: [String]) -> String {
        let lower = Set(words.map { $0.lowercased() })
        let wordRe = try! NSRegularExpression(pattern: #"[\p{L}][\p{L}'’-]*"#)
        let found = { (s: String) in wordRe.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map { (s as NSString).substring(with: $0.range) } }
        let mine = found(text).filter { lower.contains($0.lowercased()) && $0.count >= 4 }
        guard !mine.isEmpty else { return tidied }
        let had = Set(found(text).map { $0.lowercased() })
        func oneOff(_ a: String, _ b: String) -> Bool {
            let x = Array(a.lowercased()), y = Array(b.lowercased())
            if x == y || abs(x.count - y.count) > 1 { return false }
            var i = 0, j = 0, edits = 0
            while i < x.count && j < y.count { if x[i] == y[j] { i += 1; j += 1 } else { edits += 1; if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 } } }
            return edits + (x.count - i) + (y.count - j) <= 1
        }
        let out = NSMutableString(string: tidied)
        for m in wordRe.matches(in: tidied, range: NSRange(location: 0, length: out.length)).reversed() {
            let w = out.substring(with: m.range)
            guard !had.contains(w.lowercased()), let mineWord = mine.first(where: { oneOff($0, w) }) else { continue }
            // the dictionary's spelling, with its capitals for a name (Sttark), else as typed
            out.replaceCharacters(in: m.range, with: words.first { $0.lowercased() == mineWord.lowercased() } ?? mineWord)
        }
        return out as String
    }

    /// nil when there's nothing to tidy. Also returns Claude's answer as it came, for the log.
    static func check(_ text: String, model: Model, words: [String] = [], second: Bool = true) async throws -> (Tidy?, Int, Int, String) {
        let sys = words.isEmpty ? system : system + "\nThe user's dictionary. These are spelled right, so never change their letters, but write each one as it's written here, with its capital letters: " + words.prefix(500).joined(separator: ", ")
        let (reply, inTokens, outTokens) = try await Checker.ask(system: sys, schema: schema, text: text, model: model)
        let raw = (try? JSONSerialization.data(withJSONObject: reply)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        // a bullet the box shows as "•" and Claude writes as "-" is the same layout, not a change to offer
        let same = { (x: String) in x.components(separatedBy: "\n").map { line -> String in
            let l = line.trimmingCharacters(in: .whitespaces)
            return l.hasPrefix("• ") ? "- " + l.dropFirst(2) : l
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard reply["changed"] as? Bool == true, let t = (reply["tidied"] as? String).map({ keepWords(Diff.matchQuotes($0, like: text), from: text, words: words) }),
              same(t) != same(text) else {
            // Now and then Claude calls a long one-paragraph message fine as it is, and splits the same text the
            // next time (1 in 27 on a 120-word message). Ask once more before saying there's nothing to tidy.
            let oneParagraph = !text.trimmingCharacters(in: .whitespacesAndNewlines).contains("\n")
            if second, oneParagraph, text.split(whereSeparator: \.isWhitespace).count >= 60,
               let (again, i2, o2, raw2) = try? await check(text, model: model, words: words, second: false) {
                return (again, inTokens + i2, outTokens + o2, raw + " | asked again: " + raw2)
            }
            return (nil, inTokens, outTokens, raw)
        }
        let tidy = Tidy(t, summary: reply["summary"] as? String ?? "")
        guard !tidy.lines.isEmpty else { return (nil, inTokens, outTokens, raw) }
        // A typo can keep Claude from seeing the layout: it fixes the word and leaves four points run together,
        // then lists them on the next press. When the first answer only fixed words, ask once more about the
        // corrected text, so one press does both.
        let lines = { (x: String) in x.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.count }
        if second, lines(t) == lines(text), !tidy.lines.contains(where: { $0.marker != nil }) {
            if let (again, i2, o2, raw2) = try? await check(t, model: model, words: words, second: false), let again {
                var merged = again
                merged.summary = [tidy.summary, again.summary].filter { !$0.isEmpty }.joined(separator: " ")
                return (merged, inTokens + i2, outTokens + o2, raw + " | then " + raw2)
            }
        }
        return (tidy, inTokens, outTokens, raw)
    }
}

struct CheckResult {
    let issues: [Issue]         // ranges relative to the start of the paragraph
    let inputTokens: Int
    let outputTokens: Int
}

enum CheckError: Error, CustomStringConvertible {
    case noKey, http(Int, String), badReply(String)
    var description: String {
        switch self {
        case .noKey: return "No API key in Keychain"
        case .http(let code, let msg): return "API error \(code): \(msg)"
        case .badReply(let msg): return "Bad reply: \(msg)"
        }
    }
}

enum Checker {
    static let system = """
    You proofread text the user is typing in another app.
    First write "corrected": the full text with only clear mistakes fixed, in American spelling (judgment, color, organize). Fix misspellings, wrong grammar, wrong word forms, every "a" or "an" that doesn't match the sound of the next word ("an little" -> "a little", "a hour" -> "an hour"), doubled words ("the the"), missing hyphens, and words that need a capital letter (names, brands, products, short forms like HVAC, PDF and USB, the word I, sentence starts). Keep the user's words, tone and casual style. Leave web addresses, email addresses, file paths and code exactly as typed. Sttark is the user's company and is spelled right, as are its addresses like sttark.com. Do not reword, shorten, or improve style. Treat the text as finished: if the last sentence has no period, question mark or exclamation point at the end, add one, unless the text is a list item (it starts with a marker like "1.", "-" or "•"). Only leave it off when the text clearly stops partway, like ending on "the", "to" or "and". Keep punctuation that is already correct. Keep all spacing and line breaks. When a word or phrase needs quote marks, add both marks.
    Then list every change you made in "issues", in the order they appear. For each: "original" is the exact wrong text copied character for character from the input, as short as possible (only the wrong word or words). "suggestion" is what replaces it. "kind" is spelling, grammar, or capitals. "reason" is at most 12 plain words. If the same mistake appears more than once, list each one. Every word that is not a real word or a known name must be fixed or listed, even when you're unsure. Fix it to your best guess from the sentence, preferring words from the user's dictionary. A misspelled word becomes the word its letters spell ("grammer" -> "grammar"), never a brand, product or name the text doesn't already use. Only if you can't guess at all, like "somnerhqw", leave it as is in "corrected" and still list it, with "suggestion" the same as "original". Never list a word that is spelled right, including names of companies, products, apps and people (Asana, Onshape, Pantone); a word you would leave unchanged is not a mistake. If nothing is wrong, return the text unchanged and an empty list.
    The text may be unfinished: ignore a cut-off last word.
    """

    static let schema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["corrected", "issues"],
        "properties": [
            "corrected": ["type": "string"],
            "issues": ["type": "array", "items": [
                "type": "object", "additionalProperties": false,
                "required": ["original", "suggestion", "kind", "reason"],
                "properties": [
                    "original": ["type": "string"],
                    "suggestion": ["type": "string"],
                    "kind": ["type": "string", "enum": ["spelling", "grammar", "capitals"]],
                    "reason": ["type": "string"],
                ],
            ]],
        ],
    ]

    static var apiKey: String? = {
        if let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty { return k }
        return Keys.get("anthropic")
    }()

    static func saveKey(_ key: String) -> Bool {
        guard Keys.set("anthropic", key) else { return false }
        apiKey = key
        return true
    }

    /// Lists models, which costs nothing, to tell a typo'd key from a good one.
    static func keyWorks(_ key: String) async -> Bool {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    static func check(_ text: String, model: Model, words: [String] = []) async throws -> CheckResult {
        let sys = words.isEmpty ? system : system + "\nThe user's dictionary. These are spelled right, so never change their letters, but still give them a capital letter where one belongs, like a company or person's name: " + words.prefix(500).joined(separator: ", ")
        let (reply, inTokens, outTokens) = try await ask(system: sys, schema: schema, text: text, model: model)
        guard let corrected = reply["corrected"] as? String else { throw CheckError.badReply("no corrected copy") }
        let notes = (reply["issues"] as? [[String: Any]] ?? []).compactMap { d -> (String, String, Kind, String)? in
            guard let o = d["original"] as? String, let s = d["suggestion"] as? String,
                  let k = Kind(rawValue: d["kind"] as? String ?? ""), let r = d["reason"] as? String else { return nil }
            return (o, s, k, r)
        }
        var issues = Diff.issues(original: text, corrected: Diff.matchQuotes(corrected, like: text), notes: notes)
        // a "not a word" flag for a word the Mac's own spell checker knows (Asana, which Claude once flagged with
        // the reason "placeholder") is never shown
        let unknown = Diff.unknownWords(text, notes: notes, besides: issues)
        let known = await MainActor.run { Set(unknown.map(\.original).filter(Diff.macKnows)) }
        issues += unknown.filter { !known.contains($0.original) }
        // Claude now and then lets part of its own answer ("issues":[], "Issues: ...") leak into the corrected copy;
        // a fix that adds line breaks or that kind of text is never a real fix
        issues.removeAll { i in
            // a tag's invisible marker (Google Chat) is part of the tag: a fix that touches it would break the tag
            i.original.contains("\u{200B}") || i.suggestion.contains("\u{200B}") ||
            (i.original != i.suggestion && Diff.plainQuotes(i.original) == Diff.plainQuotes(i.suggestion))
                || (i.suggestion.contains("\n") && !i.original.contains("\n"))
                || ["\"issues\"", "\"corrected\"", "Issues:", "{", "}"].contains { i.suggestion.contains($0) && !i.original.contains($0) }
        }
        issues = Diff.pairQuotes(issues.sorted { $0.range.location < $1.range.location }, in: text as NSString)
        return CheckResult(issues: issues, inputTokens: inTokens, outputTokens: outTokens)
    }

    /// One request to Claude with a JSON reply. Returns the reply and the tokens used.
    static func ask(system: String, schema: [String: Any], text: String, model: Model, plain: Bool = false) async throws -> ([String: Any], Int, Int) {
        guard let key = apiKey else { throw CheckError.noKey }
        var outputConfig: [String: Any] = ["format": ["type": "json_schema", "schema": schema]]
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": "<text>\n\(text)\n</text>"]],
        ]
        if !plain { model.settings(&body, &outputConfig) }
        body["output_config"] = outputConfig

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? String(data: data, encoding: .utf8) ?? ""
            // People move to a new model by themselves, so one that refuses this app's requests can't stop the
            // checks: ask again without the settings, then ask the model before it.
            if (status == 400 || status == 404) && !msg.contains("credit balance") {
                if !plain {
                    note("\(model.rawValue) refused a request (\(status): \(msg.prefix(200))); asking without settings")
                    return try await ask(system: system, schema: schema, text: text, model: model, plain: true)
                }
                if let older = model.older {
                    note("\(model.rawValue) refused again (\(status): \(msg.prefix(200))); asking \(older.rawValue)")
                    return try await ask(system: system, schema: schema, text: text, model: older)
                }
            }
            throw CheckError.http(status, String(msg.prefix(200)))
        }
        // A safety check now and then declines a harmless message (a supplier request for CAD files, 10/16).
        // Ask Haiku 4.5 instead of failing, and note why.
        if json["stop_reason"] as? String == "refusal", model != .haiku {
            let d = json["stop_details"] as? [String: Any]
            note("\(model.rawValue) declined a check (\(d?["category"] as? String ?? "no reason given")); asking \(Model.haiku.rawValue)")
            return try await ask(system: system, schema: schema, text: text, model: .haiku)
        }
        guard json["stop_reason"] as? String == "end_turn",
              let blocks = json["content"] as? [[String: Any]],
              let txt = blocks.first(where: { $0["type"] as? String == "text" })?["text"] as? String,
              let reply = (try? JSONSerialization.jsonObject(with: Data(txt.utf8))) as? [String: Any] else {
            throw CheckError.badReply("stop_reason \(json["stop_reason"] ?? "none")")
        }
        let usage = json["usage"] as? [String: Any] ?? [:]
        return (Diff.unescaped(reply, like: text) as? [String: Any] ?? reply, usage["input_tokens"] as? Int ?? 0, usage["output_tokens"] as? Int ?? 0)
    }
}

/// Positions come from comparing the text with Claude's corrected copy word by word,
/// so underlines land on exactly the right characters. Claude's own list supplies the reasons.
enum Diff {
    /// Claude now and then writes a character as its code ("don\\u2019t" for "don’t") inside the JSON it sends
    /// back, so the code itself shows up in the text. Unless the user typed such a code, turn it back into the character.
    static func unescaped(_ v: Any, like text: String) -> Any {
        if text.contains("\\u") { return v }
        if let s = v as? String {
            guard s.contains("\\u"), let re = try? NSRegularExpression(pattern: #"\\u([0-9a-fA-F]{4})"#) else { return s }
            let out = NSMutableString(string: s)
            for m in re.matches(in: s, range: NSRange(location: 0, length: out.length)).reversed() {
                let hex = (s as NSString).substring(with: m.range(at: 1))
                if let code = UInt32(hex, radix: 16), let c = Unicode.Scalar(code) { out.replaceCharacters(in: m.range, with: String(Character(c))) }
            }
            return out as String
        }
        if let a = v as? [Any] { return a.map { unescaped($0, like: text) } }
        if let d = v as? [String: Any] { return d.mapValues { unescaped($0, like: text) } }
        return v
    }

    /// Tags (mention chips) as a box like Google Chat's reports them: an invisible marker, "@", the name, another
    /// marker, with line breaks between. Each comes back with its range and as plain "@Name".
    static func tags(in s: NSString) -> [(NSRange, String)] {
        guard let re = try? NSRegularExpression(pattern: "\u{200B}\\s*@\\s*([^\\n\u{200B}]{1,60}?)\\s*\u{200B}") else { return [] }
        return re.matches(in: s as String, range: NSRange(location: 0, length: s.length)).map { m in
            (m.range, "@" + s.substring(with: m.range(at: 1)))
        }
    }

    /// The text with each tag written as "@Name", as you'd read it.
    static func flattenTags(_ s: String) -> String {
        let ns = s as NSString, out = NSMutableString(string: s)
        for (r, name) in tags(in: ns).reversed() { out.replaceCharacters(in: r, with: name) }
        return out as String
    }

    /// Where an email's forwarded or quoted part starts ("---------- Forwarded message ---------", "On Mon, Oct 12,
    /// 2026 at 10:18 AM Dan Frist <dan@…> wrote:", Outlook's "-----Original Message-----" or its From:/Sent:
    /// header): the start of that line. Nothing from there on is yours to check.
    static func quoteStart(_ s: NSString) -> Int? {
        let patterns = [
            #"^[ \t]*-{3,}[ \t]*(Forwarded message|Original Message)[ \t]*-{3,}"#,
            #"^[ \t]*Begin forwarded message:"#,
            #"^[ \t]*On [^\n]{4,200}\n?[^\n]{0,120}wrote:[ \t]*$"#,
            #"^[ \t]*From:[^\n]+\n(?:[^\n]*\n)?[ \t]*(Sent|Date):"#,
        ]
        var first: Int?
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p, options: [.anchorsMatchLines, .caseInsensitive]),
                  let m = re.firstMatch(in: s as String, range: NSRange(location: 0, length: s.length)) else { continue }
            first = min(first ?? m.range.location, m.range.location)
        }
        return first
    }

    /// The part of a message that's yours: everything before a forwarded or quoted email.
    static func ownPart(_ s: String) -> String {
        let ns = s as NSString
        return quoteStart(ns).map { ns.substring(to: $0) } ?? s
    }

    /// Every tag sits at the start, with nothing but spaces between them: Tidy up can replace just the text after.
    static func tagsAtStart(_ s: NSString) -> Bool {
        guard let last = tags(in: s).last else { return false }
        let head = NSMutableString(string: s.substring(to: last.0.upperBound))
        for (r, _) in tags(in: head).reversed() { head.replaceCharacters(in: r, with: "") }
        return (head as String).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Quote marks put around words come back as two fixes, one per mark, so they went in one at a time and the
    /// text sat with a quote left open. A fix that only adds a quote mark joins the next one that does (on the
    /// same line), as one fix over the words between. One with no partner stays only if it closes a quote the
    /// text already opened.
    static func pairQuotes(_ list: [Issue], in text: NSString) -> [Issue] {
        let marks: Set<Character> = ["\"", "“", "”"]
        func addsQuote(_ i: Issue) -> Bool {
            let o = Array(i.original), s = Array(i.suggestion)
            guard s.count == o.count + 1 else { return false }
            for k in s.indices where marks.contains(s[k]) { var t = s; t.remove(at: k); if t == o { return true } }
            return false
        }
        var out: [Issue] = [], k = 0
        while k < list.count {
            let a = list[k]
            if addsQuote(a), k + 1 < list.count, addsQuote(list[k + 1]) {
                let b = list[k + 1]
                let gap = NSRange(location: a.range.upperBound, length: b.range.location - a.range.upperBound)
                if gap.length >= 0, gap.length <= 80, !text.substring(with: gap).contains("\n") {
                    let between = text.substring(with: gap)
                    out.append(Issue(range: NSRange(location: a.range.location, length: b.range.upperBound - a.range.location),
                                     original: a.original + between + b.original, suggestion: a.suggestion + between + b.suggestion,
                                     kind: a.kind, reason: "Quote marks on both sides"))
                    k += 2
                    continue
                }
            }
            if addsQuote(a) {
                // alone: keep it only if the line it's on then has its quotes closed
                let line = text.substring(with: text.lineRange(for: a.range)) as NSString
                let at = a.range.location - text.lineRange(for: a.range).location
                let after = line.replacingCharacters(in: NSRange(location: at, length: a.range.length), with: a.suggestion)
                if after.filter({ $0 == "\"" }).count % 2 != 0 || after.filter({ $0 == "“" }).count != after.filter({ $0 == "”" }).count { k += 1; continue }
            }
            out.append(a)
            k += 1
        }
        return out
    }

    static func plainQuotes(_ s: String) -> String {
        String(s.map { "’‘".contains($0) ? "'" : "“”".contains($0) ? "\"" : $0 })
    }

    /// Claude tends to send back straight quotes (didn't) for curly ones (didn’t) or the other way round.
    /// Give its copy the text's own style, so a quote swap is never shown as a fix: a word the text has
    /// (didn’t, Here's) is spelled the text's way, and anything new takes the style the text uses most.
    static func matchQuotes(_ copy: String, like text: String) -> String {
        let count = { (set: String) in text.filter { set.contains($0) }.count }
        let single: Character? = count("’‘") > count("'") ? "’" : count("'") > count("’‘") ? "'" : nil
        let double: Bool? = count("“”") > count("\"") ? true : count("\"") > count("“”") ? false : nil
        // words with an apostrophe in them or at the end (Griffins’), as the text spells them
        let word = try! NSRegularExpression(pattern: #"[\p{L}\p{N}]+(?:['’‘][\p{L}\p{N}]+)+['’]?|[\p{L}\p{N}]+['’](?![\p{L}\p{N}])"#)
        let t = text as NSString
        var forms: [String: String] = [:]
        for m in word.matches(in: text, range: NSRange(location: 0, length: t.length)) {
            let w = t.substring(with: m.range)
            if forms[plainQuotes(w)] == nil { forms[plainQuotes(w)] = w }
        }
        let out = NSMutableString(string: copy)
        for m in word.matches(in: copy, range: NSRange(location: 0, length: out.length)).reversed() {
            let w = out.substring(with: m.range)
            if let f = forms[plainQuotes(w)] { out.replaceCharacters(in: m.range, with: f) }
            else if let q = single { out.replaceCharacters(in: m.range, with: String(w.map { "'’‘".contains($0) ? q : $0 })) }
        }
        // quote marks outside words: single ones that open (not right after a letter), and all double ones
        var result = "", prev: Character? = nil
        for c in out as String {
            let opens = prev == nil || prev!.isWhitespace || "([{“‘-".contains(prev!)
            let afterWord = prev.map { $0.isLetter || $0.isNumber } ?? false
            if "'’‘".contains(c), !afterWord, let q = single {
                result.append(q == "’" ? (opens ? "‘" : "’") : "'")
            } else if "\"“”".contains(c), let curly = double {
                result.append(curly ? (opens ? "“" : "”") : "\"")
            } else {
                result.append(c)
            }
            prev = c
        }
        return result
    }

    struct Token { let range: NSRange; let text: String; let isWord: Bool }

    static func isWordChar(_ c: unichar) -> Bool {
        if c == 0x27 || c == 0x2019 { return true }                     // ' and ’
        if UTF16.isLeadSurrogate(c) || UTF16.isTrailSurrogate(c) { return true }
        guard let s = Unicode.Scalar(c) else { return false }
        return CharacterSet.alphanumerics.contains(s)
    }

    static func tokenize(_ str: String) -> [Token] {
        let ns = str as NSString
        var out: [Token] = []
        var i = 0
        while i < ns.length {
            let c = ns.character(at: i)
            var j = i + 1
            let word = isWordChar(c)
            let space = !word && CharacterSet.whitespaces.contains(Unicode.Scalar(c) ?? " ")
            if word { while j < ns.length && isWordChar(ns.character(at: j)) { j += 1 } }
            else if space {
                while j < ns.length, let s = Unicode.Scalar(ns.character(at: j)), CharacterSet.whitespaces.contains(s) { j += 1 }
            }
            let r = NSRange(location: i, length: j - i)
            out.append(Token(range: r, text: ns.substring(with: r), isWord: word))
            i = j
        }
        return out
    }

    /// Web and email addresses and file paths: docs.sttark.com, dan@sttark.com, ~/src/app. Nothing in them gets flagged.
    /// Web and email addresses, paths, and @mentions with the name after them ("@Kevin MacDonald"): never flagged.
    static func links(in s: String) -> [NSRange] {
        let all = NSRange(location: 0, length: (s as NSString).length)
        let addresses = (try? NSRegularExpression(pattern: #"\S*(?:://|@|/)\S*|\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\b"#))?
            .matches(in: s, range: all).map(\.range) ?? []
        let mentions = (try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}.])@[\p{L}][\p{L}'’.-]*(?:[ \u00A0]+\p{Lu}[\p{L}'’.-]*){0,3}"#))?
            .matches(in: s, range: all).map(\.range) ?? []
        return addresses + mentions
    }

    static let abbreviations: Set<String> = ["e.g", "i.e", "etc", "vs", "approx", "a.m", "p.m", "fig", "mr", "mrs", "ms", "dr", "st"]

    /// Claude misses a lowercase sentence start now and then, so the app checks it too.
    /// Only plain lowercase words: "iPhone" and addresses are left alone, as are words after "e.g." or "...".
    static func capitalIssues(_ text: String, besides claude: [Issue]) -> [Issue] {
        let ns = text as NSString
        let links = links(in: text)
        guard let re = try? NSRegularExpression(pattern: #"(?:^|[.!?]["'”’)\]]*\s+)([a-z]+(?:['’][a-z]+)?)(?=[\s,;:.!?"'”’)\]]|$)"#) else { return [] }
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let r = m.range(at: 1)
            // the match starts at the period, so the word before it plus "." is "e.g." or "thinking..."
            if m.range.location > 0, ns.substring(with: m.range).hasPrefix(".") {
                let prev = (ns.substring(to: m.range.location).split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "").lowercased() + "."
                if prev.hasSuffix("..") || abbreviations.contains(String(prev.dropLast())) { return nil }
            }
            if links.contains(where: { NSIntersectionRange($0, r).length > 0 }) { return nil }
            if claude.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { return nil }
            let word = ns.substring(with: r)
            return Issue(range: r, original: word, suggestion: word.prefix(1).uppercased() + word.dropFirst(),
                         kind: .capitals, reason: "Start the sentence with a capital letter.")
        }
    }

    /// Words Claude marked as not real and had no fix for ("somnerhqw"). They aren't in the corrected copy's
    /// changes, so they're found in the text by name. Addresses are skipped.
    /// The Mac's spell checker knows this word, in any of the user's languages. Main thread only.
    @MainActor static func macKnows(_ word: String) -> Bool {
        let c = NSSpellChecker.shared
        c.automaticallyIdentifiesLanguages = true
        return c.checkSpelling(of: word, startingAt: 0).location == NSNotFound
    }

    static func unknownWords(_ text: String, notes: [(String, String, Kind, String)], besides found: [Issue]) -> [Issue] {
        let ns = text as NSString
        let links = links(in: text)
        var out: [Issue] = []
        for (o, s, _, _) in notes where o == s && !o.isEmpty && !o.contains(" ") {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: o) + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let r = m.range
                if (found + out).contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { continue }
                if links.contains(where: { NSIntersectionRange($0, r).length > 0 }) { continue }
                // the card says what this flag means, not whatever Claude wrote (once just "placeholder")
                out.append(Issue(range: r, original: o, suggestion: o, kind: .spelling,
                                 reason: "Not a word Claude knows, and it has no guess. If it's right, add it to your dictionary."))
            }
        }
        return out
    }

    /// The smallest change that does the fix, never starting or ending with a space. Some boxes (Asana, for
    /// one) drop spaces at the ends of pasted text, which would join two words. So only the part that changes is
    /// replaced, and a neighboring letter is taken along on any side that would start or end with a space.
    static func tighten(_ r: NSRange, _ suggestion: String, in v: NSString) -> (NSRange, String) {
        let o = Array(v.substring(with: r).utf16), s = Array(suggestion.utf16)
        // leave text with emoji and other paired characters alone rather than risk splitting one
        if (o + s).contains(where: { UTF16.isLeadSurrogate($0) || UTF16.isTrailSurrogate($0) }) { return (r, suggestion) }
        var p = 0
        while p < o.count && p < s.count && o[p] == s[p] { p += 1 }
        var q = 0
        while q < o.count - p && q < s.count - p && o[o.count - 1 - q] == s[s.count - 1 - q] { q += 1 }
        var lo = r.location + p, hi = r.upperBound - q
        var mid = Array(s[p..<(s.count - q)])
        if hi - lo == 0 && mid.isEmpty { return (r, suggestion) }
        func space(_ c: unichar) -> Bool { c == 32 || c == 9 || c == 0xA0 }
        // never a bare cursor: at a line end it can land on the next line. Keep a letter selected.
        if hi == lo {
            if lo > 0 && v.character(at: lo - 1) != 10 { lo -= 1; mid.insert(v.character(at: lo), at: 0) }
            else if hi < v.length && v.character(at: hi) != 10 { mid.append(v.character(at: hi)); hi += 1 }
        }
        func edgeLeft() -> Bool { mid.first.map(space) ?? true }
        func edgeRight() -> Bool { mid.last.map(space) ?? true }
        // take letters from the left while the text would start with a space (or is empty, a deletion)
        while edgeLeft() && lo > 0 && v.character(at: lo - 1) != 10 { lo -= 1; mid.insert(v.character(at: lo), at: 0); if !space(mid[0]) { break } }
        while edgeRight() && hi < v.length && v.character(at: hi) != 10 { mid.append(v.character(at: hi)); hi += 1; if !space(mid.last!) { break } }
        // at a line start, the left can't be widened: take from the right
        while edgeLeft() && hi < v.length && v.character(at: hi) != 10 { mid.append(v.character(at: hi)); hi += 1; if !space(mid.last!) { break } }
        // never part of a word: Messages and other Mac text boxes add a space when a paste starts or ends right
        // against letters ("s," over the "s" of "always" came out "alway s,"). Take the whole word.
        while lo > 0, let f = mid.first, isWordChar(f), isWordChar(v.character(at: lo - 1)) { lo -= 1; mid.insert(v.character(at: lo), at: 0) }
        while hi < v.length, let l = mid.last, isWordChar(l), isWordChar(v.character(at: hi)) { mid.append(v.character(at: hi)); hi += 1 }
        return (NSRange(location: lo, length: hi - lo), String(utf16CodeUnits: mid, count: mid.count))
    }

    /// A name from the dictionary (like Sttark) written another way ("sttark") gets the name's own case. Not
    /// inside an address like sttark.com.
    static func nameIssues(_ text: String, names: [String], besides claude: [Issue]) -> [Issue] {
        let ns = text as NSString
        let links = links(in: text)
        var out: [Issue] = []
        for name in names {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: name) + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let r = m.range, found = ns.substring(with: r)
                if found == name || (found.count > 1 && found == found.uppercased()) { continue }    // all caps is on purpose
                if links.contains(where: { NSIntersectionRange($0, r).length > 0 }) { continue }
                if (claude + out).contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { continue }
                out.append(Issue(range: r, original: found, suggestion: name, kind: .capitals, reason: "\(name) is a name."))
            }
        }
        return out
    }

    /// Words a sentence can't end on, so text ending on one is still being typed.
    static let unfinished: Set<String> = ["a", "an", "the", "to", "and", "or", "but", "nor", "of", "for", "with", "in", "on", "at",
        "from", "by", "into", "onto", "about", "as", "so", "because", "than", "that", "which", "who", "whose", "if", "when",
        "while", "whether", "where", "like", "can", "could", "would", "should", "will", "shall", "may", "might", "must",
        "is", "are", "was", "were", "be", "been", "am", "do", "does", "did", "have", "has", "had", "my", "your", "our",
        "their", "his", "her", "its", "this", "these", "those", "some", "any", "every", "each", "no", "not", "very", "i", "we",
        "you", "they", "he", "she", "it's", "i'm", "we're", "you're", "they're", "there's", "let's", "per", "via", "vs"]
    static let questionStarts: Set<String> = ["can", "could", "would", "will", "should", "shall", "do", "does", "did", "is",
        "are", "was", "were", "have", "has", "had", "what", "why", "how", "when", "where", "who", "which", "whose", "am"]

    /// Claude misses a missing period at the end now and then, so the app checks it too.
    static func endIssues(_ text: String, besides claude: [Issue]) -> [Issue] {
        // a list item ("1. Order the units", "- Book the crane") doesn't take a period
        if text.range(of: #"^\s*(\d+[.)]|[-*•])\s"#, options: .regularExpression) != nil { return [] }
        let ns = text as NSString
        guard let last = text.unicodeScalars.reversed().first(where: { !CharacterSet.whitespacesAndNewlines.contains($0) }),
              CharacterSet.alphanumerics.contains(last) else { return [] }
        let r = ns.range(of: #"[\p{L}\p{N}'’]+(?=\s*$)"#, options: .regularExpression)
        guard r.location != NSNotFound else { return [] }
        let word = ns.substring(with: r)
        if unfinished.contains(word.lowercased().replacingOccurrences(of: "’", with: "'")) { return [] }
        if claude.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { return [] }
        let start = ns.range(of: #"[.!?]\s+"#, options: [.regularExpression, .backwards], range: NSRange(location: 0, length: r.location))
        let sentence = ns.substring(from: start.location == NSNotFound ? 0 : start.upperBound)
        let first = sentence.split(whereSeparator: { !($0.isLetter || $0 == "'") }).first.map { $0.lowercased() } ?? ""
        let mark = questionStarts.contains(first) ? "?" : "."
        return [Issue(range: r, original: word, suggestion: word + mark, kind: .grammar,
                      reason: mark == "?" ? "End the question with a question mark." : "End the sentence with a period.")]
    }

    static func issues(original: String, corrected: String, notes: [(String, String, Kind, String)]) -> [Issue] {
        // Claude sometimes ends its copy with a space or line break the text doesn't have, even when it
        // adds a period. Give the copy the text's own spacing at both ends so "outside." -> "outside. " never shows.
        func edge(_ x: String, _ fromEnd: Bool) -> String {
            String(fromEnd ? x.reversed().prefix { $0.isWhitespace }.reversed() : Array(x.prefix { $0.isWhitespace }))
        }
        let core = corrected.trimmingCharacters(in: .whitespacesAndNewlines)
        let corrected = core.isEmpty ? corrected : edge(original, false) + core + edge(original, true)
        let a = tokenize(original), b = tokenize(corrected)
        let n = a.count, m = b.count
        guard n > 0, n <= 2000, m <= 2400 else { return [] }

        // longest common subsequence over tokens
        var dp = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i][j] = a[i].text == b[j].text ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        // walk it into hunks of changed tokens: (aStart, aEnd, bStart, bEnd)
        var hunks: [(Int, Int, Int, Int)] = []
        var i = 0, j = 0
        var open: (Int, Int)? = nil
        while i < n || j < m {
            if i < n && j < m && a[i].text == b[j].text {
                if let o = open { hunks.append((o.0, i, o.1, j)); open = nil }
                i += 1; j += 1
            } else {
                if open == nil { open = (i, j) }
                if j < m && (i == n || dp[i][j + 1] >= dp[i + 1][j]) { j += 1 } else { i += 1 }
            }
        }
        if let o = open { hunks.append((o.0, n, o.1, m)) }
        // "mac os" -> "macOS" comes out as two changes split by a space; join changes that only spaces separate
        var merged: [(Int, Int, Int, Int)] = []
        for h in hunks {
            let oneSided = { (x: (Int, Int, Int, Int)) in x.0 == x.1 || x.2 == x.3 }
            if let last = merged.last, h.0 > last.1, oneSided(h) || oneSided(last),
               a[last.1..<h.0].allSatisfy({ !$0.isWord && $0.text.allSatisfy(\.isWhitespace) }) {
                merged[merged.count - 1] = (last.0, h.1, last.2, h.3)
            } else {
                merged.append(h)
            }
        }
        hunks = merged

        // Claude rewrote the paragraph instead of proofreading it: show nothing.
        let changed = hunks.reduce(0) { $0 + ($1.1 - $1.0) }
        if changed > max(8, n / 2) { return [] }

        // Claude may "fix" a name inside an address, like sttark in docs.sttark.com
        let links = links(in: original)

        var used = Set<Int>()
        var result: [Issue] = []
        for h in hunks {
            var (as_, ae, bs, be) = h
            // Claude added or dropped spaces or line breaks at the start or end, or swapped one run of
            // spacing for another: not a mistake. A space added between "test,ok" still counts.
            if (a[as_..<ae].map(\.text) + b[bs..<be].map(\.text)).joined().allSatisfy(\.isWhitespace),
               as_ == 0 || ae == n || (as_ < ae && bs < be) { continue }
            // A change with no word in it (a hyphen, a comma) is shown on the words around it:
            // an added comma on the word before it, a changed space on the words either side.
            // Punctuation between them, like the period in "once.)", is taken along.
            if !a[as_..<ae].contains(where: { $0.isWord }) {
                let inserted = as_ == ae
                let punct = { (t: Token) in !t.isWord && !t.text.allSatisfy(\.isWhitespace) }
                var l = as_
                while l > 0 && punct(a[l - 1]) { l -= 1 }
                let left = l > 0 && a[l - 1].isWord
                if left { bs -= as_ - (l - 1); as_ = l - 1 }
                if !inserted || !left {
                    var r = ae
                    while r < n && punct(a[r]) { r += 1 }
                    if r < n && a[r].isWord { be += r + 1 - ae; ae = r + 1 }
                }
            }
            // trim leading and trailing spaces that did not change
            while as_ < ae && bs < be && a[as_].text == b[bs].text && !a[as_].isWord { as_ += 1; bs += 1 }
            while as_ < ae && bs < be && a[ae - 1].text == b[be - 1].text && !a[ae - 1].isWord { ae -= 1; be -= 1 }
            guard as_ < ae else { continue }
            let start = a[as_].range.location
            let range = NSRange(location: start, length: a[ae - 1].range.upperBound - start)
            let orig = (original as NSString).substring(with: range)
            let sugg = b[bs..<be].map(\.text).joined()
            guard orig != sugg else { continue }
            // a change inside an address is dropped; a period added after one still counts
            if links.contains(where: { NSIntersectionRange($0, range).length > 0 }) && !sugg.hasPrefix(orig) { continue }

            let note = notes.indices.first { k in
                guard !used.contains(k) else { return false }
                let o = notes[k].0.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
                return !o.isEmpty && (orig.contains(o) || o.contains(orig))
            }
            var kind: Kind, reason: String
            if let k = note {
                used.insert(k)
                kind = notes[k].2
                reason = notes[k].3
            } else if orig.lowercased() == sugg.lowercased() {
                kind = .capitals; reason = "Needs a capital letter."
            } else if !orig.contains(" ") && !sugg.contains(" ") && a[as_..<ae].allSatisfy({ $0.isWord }) {
                kind = .spelling; reason = "Spelling."
            } else {
                kind = .grammar; reason = "Grammar."
            }
            if orig.lowercased() == sugg.lowercased() && kind == .grammar { kind = .capitals }
            result.append(Issue(range: range, original: orig, suggestion: sugg, kind: kind, reason: reason))
        }
        return result
    }
}
