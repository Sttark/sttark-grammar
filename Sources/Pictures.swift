import AppKit

/// A selection with a picture in it, for Translate and the two rewrites. A paste over it would take the picture
/// out, so only the text around the pictures is replaced, the way Tidy up does it.
struct PictureSelection {
    let element: AXUIElement
    let value: NSString             // the box's text when it was read
    let selected: NSRange           // the selection, in the box's own positions
    /// Every run of text around the box's pictures, cut to the selection: empty where nothing is selected. No runs
    /// at all when the pictures couldn't be placed; then nothing may be pasted.
    let runs: [NSRange]
    let texts: [String]             // the text of each run, as you see it
    let whole: String               // the selected text as the box gives it, without its pictures

    /// The selected text, with a "[picture N]" line wherever pictures sit between two pieces of it.
    var text: String {
        let parts = texts.filter { !$0.isEmpty }
        if parts.isEmpty { return whole }
        return parts.enumerated().map { ($0 == 0 ? "" : "\n\n[picture \($0)]\n\n") + $1 }.joined()
    }

    /// Goes after the instructions when the text has "[picture N]" lines.
    var rule: String {
        texts.filter { !$0.isEmpty }.count < 2 ? "" : "\nA line like [picture 1] marks a picture in the text. Keep every one exactly as written, in English, on a line of its own, in the same order, with the same text before and after it. Never move text across a picture."
    }

    /// Claude's text cut at its "[picture N]" lines, one piece per run, or nil when they didn't all come back once,
    /// in order, with text around each. Empty for a run that stays as it is.
    func pieces(_ reply: String) -> [Tidy]? {
        let filled = texts.indices.filter { !texts[$0].isEmpty }
        guard !filled.isEmpty, let cut = Tidy(asWritten: reply).split(pictures: filled.count - 1),
              cut.allSatisfy({ !$0.lines.isEmpty }) else { return nil }
        var out = texts.map { _ in Tidy(asWritten: "") }
        for (i, var piece) in zip(filled, cut) {
            // a piece starts at its run's first letter, after any indent
            piece.lines[0].text = String(piece.lines[0].text.drop(while: \.isWhitespace))
            if piece.plain() != Tidy(asWritten: texts[i]).plain() { out[i] = piece }
        }
        return out
    }

    /// The text without its "[picture N]" lines, for the clipboard and the card.
    static func withoutMarks(_ s: String) -> String {
        s.replacingOccurrences(of: #"(?m)^[ \t]*\[picture \d+\][ \t]*\n*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Each run cut to the selection, without the spaces and line breaks at its ends.
    static func cut(_ runs: [NSRange], to selection: NSRange, in value: NSString) -> [NSRange] {
        return runs.map { run in
            let r = NSIntersectionRange(run, selection)
            guard r.length > 0 else { return NSRange(location: run.location, length: 0) }
            var a = r.location, z = r.upperBound
            while a < z, isBlank(value.character(at: a)) { a += 1 }
            while z > a, isBlank(value.character(at: z - 1)) { z -= 1 }
            return NSRange(location: a, length: z - a)
        }
    }

    /// Mac apps like TextEdit keep a picture in their text as one character (U+FFFC): the runs between them.
    static func runsBetweenMarks(_ value: NSString) -> [NSRange] {
        var runs: [NSRange] = [], from = 0
        for i in 0..<value.length where value.character(at: i) == 0xFFFC {
            runs.append(NSRange(location: from, length: i - from))
            from = i + 1
        }
        return runs + [NSRange(location: from, length: value.length - from)]
    }

    /// The length of the bullet or number at the start of a line, typed or from a real list.
    static func marker(_ line: String) -> Int {
        let r = (line as NSString).range(of: #"^\s*(?:[•◦▪■○‣*-]|\d+[.)]|[A-Za-z][.)])\s+(?=\S)"#, options: .regularExpression)
        return r.location == NSNotFound ? 0 : r.length
    }

    /// The length of the bullet or number right before a run. A real list's isn't in the run, as it can't be selected.
    static func markerBefore(_ r: NSRange, in value: NSString) -> Int {
        guard r.length > 0 else { return 0 }
        let start = value.lineRange(for: NSRange(location: r.location, length: 0)).location
        let n = marker(value.substring(with: NSRange(location: start, length: r.upperBound - start)))
        return n > 0 && start + n == r.location ? n : 0
    }

    /// A run with a list in it, line by line: where each line's text sits, without its bullet, and what goes there.
    /// Each goes in on its own, so the list stays a list and the lines around it stay out of it. Nil when there's no
    /// list, or when the new text has another number of lines. Lines that stay the same are left out.
    static func listLines(_ run: NSRange, _ piece: Tidy, in value: NSString) -> [(NSRange, Tidy)]? {
        var old: [NSRange] = [], at = run.location, list = markerBefore(run, in: value) > 0
        for line in value.substring(with: run).components(separatedBy: "\n") {
            let length = (line as NSString).length, n = marker(line)
            if n > 0 { list = true }
            if !line.allSatisfy(\.isWhitespace) { old += cut([NSRange(location: at, length: length)], to: NSRange(location: at + n, length: length - n), in: value) }
            at += length + 1
        }
        guard list, old.count == piece.lines.count else { return nil }
        return zip(old, piece.withoutMarkers.lines).compactMap { r, l in
            let t = l.text.trimmingCharacters(in: .whitespaces)
            if t == value.substring(with: r), !piece.bold.contains(where: t.contains) { return nil }
            return (r, Tidy(lines: [Tidy.Line(text: t, marker: nil, blankBefore: false)], bold: piece.bold, summary: ""))
        }
    }

    /// The text without the bullets of empty list items: those have no text, so they're in no run.
    static func withoutEmptyItems(_ s: String) -> String {
        s.replacingOccurrences(of: #"(?m)^[ \t]*(?:[•◦▪■○‣]|\d+\.)[ \t]*$"#, with: "", options: .regularExpression)
    }

    static func isBlank(_ c: unichar) -> Bool { Unicode.Scalar(c).map(CharacterSet.whitespacesAndNewlines.contains) ?? false }

    /// Where the selected text sits in ours, found by its letters: the match nearest to `near`. Chrome counts the
    /// pictures in a selection's length but not in its positions, so its range ends too far.
    static func locate(_ selected: String, near: Int, in value: NSString) -> NSRange? {
        let want = selected.utf16.filter { $0 != 0xFFFC && !isBlank($0) }
        let at = (0..<value.length).filter { value.character(at: $0) != 0xFFFC && !isBlank(value.character(at: $0)) }
        guard !want.isEmpty, at.count >= want.count else { return nil }
        let have = at.map { value.character(at: $0) }
        let starts = (0...(have.count - want.count)).filter { s in want.indices.allSatisfy { have[s + $0] == want[$0] } }
        guard let s = starts.min(by: { abs(at[$0] - near) < abs(at[$1] - near) }) else { return nil }
        return NSRange(location: at[s], length: at[s + want.count - 1] + 1 - at[s])
    }

    static func letters(_ s: String) -> String { s.filter { !$0.isWhitespace && $0 != "\u{FFFC}" } }
}

/// How Translate and the rewrites reach the box's pictures; the controller fills it in.
struct PictureAccess {
    var find: () -> PictureSelection? = { nil }
    var replace: (PictureSelection, String, @escaping (Bool) -> Void) -> Void = { _, _, done in done(false) }
}

extension Tidy {
    /// Text line by line, just as written: list numbers, marks and indents stay part of their lines.
    init(asWritten text: String) {
        var lines: [Line] = [], blank = false
        for raw in text.components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { blank = !lines.isEmpty; continue }
            let isMark = t.range(of: #"^\[picture \d+\]$"#, options: .regularExpression) != nil
            lines.append(Line(text: isMark ? t : String(raw.prefix(while: \.isWhitespace)) + t, marker: nil, blankBefore: blank))
            blank = false
        }
        self.init(lines: lines, bold: [], summary: "")
    }

    /// The same lines without the bullets and numbers written in front of them.
    var withoutMarkers: Tidy {
        var t = self
        for i in t.lines.indices { t.lines[i].text = (t.lines[i].text as NSString).substring(from: PictureSelection.marker(t.lines[i].text)) }
        return t
    }
}

extension Controller {
    var pictureAccess: PictureAccess {
        PictureAccess(find: { [weak self] in self?.picturesInSelection() },
                      replace: { [weak self] p, reply, done in
                          guard let self else { return done(false) }
                          self.replaceAroundPictures(p, with: reply, done: done)
                      })
    }

    /// The selection in the box you're in, when it has a picture in it or right beside it. Nil when there's none, so
    /// the selection can be replaced whole.
    func picturesInSelection() -> PictureSelection? {
        guard !editing, let el = AX.focused(), AX.pid(el) != getpid() || AX.testBox != nil, isTextBox(el),
              let raw = AX.selectedRange(el), raw.length > 0 else { return nil }
        watch(el)
        // a picture is one character (U+FFFC) in the selected text. Chrome leaves it out of the text at a range.
        let seen = AX.string(el, kAXSelectedTextAttribute) ?? AX.string(el, for: raw) ?? ""
        let marked = seen.contains("\u{FFFC}")
        let native = value.range(of: "\u{FFFC}").location != NSNotFound
        if native && !marked { return nil }
        guard let all = native ? PictureSelection.runsBetweenMarks(value) : pictureSplit(el)?.runs else { return nil }  // none, or only emoji
        let whole = seen.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let unplaced = PictureSelection(element: el, value: value, selected: raw, runs: [], texts: [], whole: whole)
        guard !all.isEmpty, boxMap(el) != nil, let near = selection(el),
              let range = native ? near : PictureSelection.locate(seen, near: near.location, in: value), range.upperBound <= value.length else {
            note("pictures: couldn't place the ones in the selection in \(appName)")
            return unplaced
        }
        let runs = PictureSelection.cut(all, to: range, in: value)
        // Chrome doesn't say so when the selection takes in a picture at the end of the box, so a selection that
        // reaches a picture counts as having it
        let full = PictureSelection.cut(all, to: NSRange(location: 0, length: value.length), in: value)
        let besidePicture = runs.indices.contains { i in
            runs[i].length > 0 && (i > 0 && runs[i].location == full[i].location || i < runs.count - 1 && runs[i].upperBound == full[i].upperBound)
        }
        guard marked || besidePicture else { return nil }
        // everything selected has to be in a run: text in a quoted email below, say, isn't
        guard PictureSelection.letters(PictureSelection.withoutEmptyItems(value.substring(with: range))) == PictureSelection.letters(runs.map { r in
            let n = PictureSelection.markerBefore(r, in: value), from = r.location - n
            return value.substring(with: from >= range.location ? NSRange(location: from, length: r.length + n) : r)
        }.joined()) else {
            note("pictures: the selection in \(appName) reaches past the text around its pictures")
            return unplaced
        }
        return PictureSelection(element: el, value: value, selected: raw, runs: runs, texts: runs.map { r in
            let n = PictureSelection.markerBefore(r, in: value)
            return value.substring(with: NSRange(location: r.location - n, length: n)) + displayText(el, in: r)
        }, whole: whole)
    }

    /// Puts Claude's text over the selected text around the pictures. Nothing is pasted when the selection changed
    /// or a picture's place got lost.
    func replaceAroundPictures(_ p: PictureSelection, with reply: String, done: @escaping (Bool) -> Void) {
        guard !editing, let el = AX.focused(), CFEqual(el, p.element), AX.selectedRange(el) == p.selected,
              AX.string(el, kAXValueAttribute) == p.value as String else {
            note("pictures: the selection changed; nothing pasted")
            return done(false)
        }
        guard let pieces = p.pieces(reply) else {
            note("pictures: Claude's copy lost or moved a picture; nothing pasted")
            return done(false)
        }
        watch(el)
        hideCard()
        editing = true
        let runs = zip(p.runs, pieces).map { $1.lines.isEmpty ? NSRange(location: $0.location, length: 0) : $0 }
        applyTidyAroundPictures(el, pieces, runs: runs, blankLines: true, formatted: false, done: done)
    }

    /// Reads the box now, watched or not: the menu's actions also work in a skipped app or while paused.
    private func watch(_ el: AXUIElement) {
        if element.map({ !CFEqual($0, el) }) ?? true {
            element = el
            issues = []
            boxMapFor = nil
        }
        refresh(el)
    }
}
