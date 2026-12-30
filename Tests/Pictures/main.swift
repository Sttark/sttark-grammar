import AppKit

// Translate and the rewrites on a selection with pictures in it, in a real text box of this test's own (off
// screen). Claude is mocked and key presses go straight to the box, so nothing reaches the app in front.
final class MockAnthropic: URLProtocol {
    static var reply: (String) -> String = { $0 }
    static var system = "", sent = ""
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "api.anthropic.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let stream = request.httpBodyStream!
        stream.open()
        let body = try! JSONSerialization.jsonObject(with: stream) as! [String: Any]
        stream.close()
        Self.system = body["system"] as! String
        Self.sent = (body["messages"] as! [[String: Any]])[0]["content"] as! String
        let given = Self.sent.replacingOccurrences(of: "<text>\n", with: "").replacingOccurrences(of: "\n</text>", with: "")
        let out = Self.reply(given)
        let text = try! JSONSerialization.data(withJSONObject: ["chinese": out, "english": given, "message": out, "prompt": out])
        let data = try! JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": String(data: text, encoding: .utf8)!]], "usage": ["input_tokens": 1, "output_tokens": 1]] as [String: Any])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    if !ok { print("FAIL \(what())"); exit(1) }
}

setenv("ANTHROPIC_API_KEY", "local-test-placeholder", 1)
URLProtocol.registerClass(MockAnthropic.self)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
let box = NSTextView(frame: window.contentView!.bounds)
box.allowsUndo = true
window.contentView!.addSubview(box)
window.orderBack(nil)
window.makeFirstResponder(box)
let mark = "\u{FFFC}"

/// Fills the box; each "#" is a picture. Selects `selected`, or everything.
func fill(_ s: String, select selected: NSRange? = nil) {
    let all = NSMutableAttributedString()
    for c in s {
        guard c == "#" else { all.append(NSAttributedString(string: String(c))); continue }
        let a = NSTextAttachment()
        a.image = NSImage(size: NSSize(width: 80, height: 60))
        all.append(NSAttributedString(attachment: a))
    }
    box.textStorage!.setAttributedString(all)
    box.setSelectedRange(selected ?? NSRange(location: 0, length: all.length))
}
func pictures() -> [NSTextAttachment] {
    var out: [NSTextAttachment] = []
    box.textStorage!.enumerateAttribute(.attachment, in: NSRange(location: 0, length: box.textStorage!.length)) { a, _, _ in
        if let a = a as? NSTextAttachment { out.append(a) }
    }
    return out
}
func spin(_ seconds: Double = 8, until ok: () -> Bool) {
    let end = Date().addingTimeInterval(seconds)
    while !ok() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

// a locked Mac answers every Accessibility question with the app itself
check((CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] == nil || getenv("PICTURES_WHILE_LOCKED") != nil, "this test can't read its text box while the Mac is locked; unlock it and run it again")
func textArea(_ e: AXUIElement) -> AXUIElement? {
    if AX.string(e, kAXRoleAttribute) == "AXTextArea" { return e }
    for c in AX.children(e) { if let hit = textArea(c) { return hit } }
    return nil
}
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
AX.testBox = (AX.attr(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement])?.compactMap(textArea).first
check(AX.testBox != nil, "can't read this test's own text box: \(AX.attr(AXUIElementCreateApplication(getpid()), kAXRoleAttribute) as? String ?? "no app") \((AX.attr(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement])?.count ?? -1) windows")

let controller = Controller()
let menu = NSStatusBar.system.statusItem(withLength: 0)
controller.statusItem = menu
var pastes = 0, lostPaste = 0       // the paste with this number never lands
Controller.pressKey = { code, flags in
    DispatchQueue.main.async {              // like a real key press, it lands a moment later
        switch (code, flags) {
        case (9, .maskCommand):
            pastes += 1
            if pastes == lostPaste { return }
            box.breakUndoCoalescing()
            box.pasteAsPlainText(nil)
            box.breakUndoCoalescing()
        case (6, .maskCommand): box.undoManager?.undo()
        case (51, []): box.deleteBackward(nil)
        case (117, []): box.deleteForward(nil)
        case (124, .maskShift): box.moveRightAndModifySelection(nil)
        default: check(false, "unexpected key \(code)")
        }
    }
}
let translator = controller.translator
translator.pictures = controller.pictureAccess
let clipboard = NSPasteboard.general.string(forType: .string)

/// Translates the selection and gives back whether it was replaced.
func translate() -> Bool {
    var replaced: Bool?
    var access = controller.pictureAccess
    let go = access.replace
    access.replace = { p, reply, done in go(p, reply) { replaced = $0; done($0) } }
    translator.pictures = access
    let around = translator.pictures.find()
    check(around != nil, "the picture in the selection wasn't seen")
    translator.run("unused", editable: true, anchor: .zero, around: around)
    spin { replaced != nil }
    check(replaced != nil, "no answer")
    return replaced!
}
let chinese = ["Please check this part.": "请检查这个零件。", "The hole is too small.": "孔太小了。", "Thanks": "谢谢", "OK": "好的"]
let toChinese = { (s: String) in chinese.reduce(s) { $0.replacingOccurrences(of: $1.key, with: $1.value) } }

MockAnthropic.reply = toChinese
fill("Please check this part.\n#\nThe hole is too small.\n#\nThanks")
var before = pictures()
check(translate(), "not replaced")
check(MockAnthropic.sent == "Please check this part.\n\n[picture 1]\n\nThe hole is too small.\n\n[picture 2]\n\nThanks", "sent \(MockAnthropic.sent.debugDescription)")
check(MockAnthropic.system.contains("[picture 1]"), "Claude wasn't told about the picture lines")
check(box.string == "请检查这个零件。\n\(mark)\n孔太小了。\n\(mark)\n谢谢", "box has \(box.string.debugDescription)")
check(zip(pictures(), before).allSatisfy { $0 === $1 } && pictures().count == 2, "the pictures changed")
check(!translator.result.contains("[picture") && NSPasteboard.general.string(forType: .string) == translator.result, "clipboard or card has picture lines")
print("PASS Translate keeps the pictures between the lines it replaces")

fill("#\nPlease check this part.\n#")
before = pictures()
check(translate(), "not replaced")
check(!MockAnthropic.system.contains("[picture 1]"), "picture lines rule sent with none in the text")
check(box.string == "\(mark)\n请检查这个零件。\n\(mark)" && zip(pictures(), before).allSatisfy { $0 === $1 }, "box has \(box.string.debugDescription)")
print("PASS pictures at the ends of the selection stay")

fill("Hi. Please check this part.\n#\nP11345\n#\nThanks Bob", select: NSRange(location: 4, length: 45 - 4))
check(translate(), "not replaced")
check(box.string == "Hi. 请检查这个零件。\n\(mark)\nP11345\n\(mark)\n谢谢 Bob" && pictures().count == 2, "box has \(box.string.debugDescription)")
print("PASS only the selected part changes; a piece that stays the same is left alone")

for bad in ["零件。\n\n孔太小了。", "[picture 1]\n零件。孔太小了。", "零件。\n[picture 2]\n孔太小了。"] {
    MockAnthropic.reply = { _ in bad }
    fill("Please check this part.\n#\nThe hole is too small.")
    let text = box.string
    check(!translate() && box.string == text && pictures().count == 1, "pasted \(bad.debugDescription)")
}
MockAnthropic.reply = { s in DispatchQueue.main.sync { box.setSelectedRange(NSRange(location: 0, length: 3)) }; return toChinese(s) }
fill("Please check this part.\n#\nThe hole is too small.")
check(!translate() && pictures().count == 1 && box.string.hasPrefix("Please"), "pasted over a changed selection")
print("PASS nothing is pasted when Claude loses a picture or the selection changes")

for rewriter in [controller.communicationRewriter, controller.promptRewriter] {
    rewriter.pictures = controller.pictureAccess
    MockAnthropic.reply = { $0.replacingOccurrences(of: "chk this", with: "Please check this part.").replacingOccurrences(of: "hole 2 small", with: "The hole is too small.") }
    fill("chk this\n#\nhole 2 small")
    before = pictures()
    rewriter.rewriteSelection(anchor: .zero, model: .haiku)
    spin { rewriter.presentation == "notice" }
    check(box.string == "Please check this part.\n\(mark)\nThe hole is too small." && zip(pictures(), before).allSatisfy { $0 === $1 }, "box has \(box.string.debugDescription)")
    check((rewriter.panel.contentView as? ClickThroughHostingView<PromptNotice>)?.rootView.message.hasSuffix("pictures kept") == true, "wrong notice")
    rewriter.close()
}
print("PASS both rewrites keep the picture")

fill("No picture here")
check(controller.picturesInSelection() == nil, "saw a picture in plain text")
fill("#")
check(controller.picturesInSelection()?.text == "", "a picture alone counts as text")
fill("Text\n#", select: NSRange(location: 0, length: 4))
check(controller.picturesInSelection() == nil, "a picture outside the selection counted")
print("PASS a selection with no picture goes the usual way")

// MARK: Chrome

/// Reports the box the way Chrome does. Its text leaves out pictures and blank lines. Its positions leave out
/// pictures and line breaks, but count a blank line as one. The selected text has each picture as U+FFFC, and so does
/// the selection's length, so its range ends too far. A picture at the very end of the box is left out of the selected
/// text, though a paste takes it. A position beside a picture is on both sides of it: a selection that starts there
/// takes the picture in, and so does one that ends at the end of the box's text. A selection that ends at the end of a
/// line goes on to the start of the next one, so a paste takes the line break too.
final class ChromeBox: NSView {
    var all: NSString { box.string as NSString }
    var shown: String { box.string.replacingOccurrences(of: mark, with: "").split(separator: "\n").joined(separator: "\n") }
    /// The places in the real box that Chrome's positions count.
    var counted: [Int] {
        (0..<all.length).filter { i in
            let c = all.character(at: i)
            return c != 0xFFFC && (c != 10 || i == 0 || all.character(at: i - 1) == 10)
        }
    }
    /// A position in Chrome's count -> the first and the last place in the real box that it can be.
    func places(_ p: Int) -> (Int, Int) {
        let c = counted
        return (p == 0 ? 0 : c[p - 1] + 1, p == c.count ? all.length : c[p])
    }

    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilitySelectorAllowed(_ s: Selector) -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityValue() -> Any? { shown }
    override func setAccessibilityValue(_ v: Any?) {}
    override func accessibilityNumberOfCharacters() -> Int { (shown as NSString).length }
    override func accessibilityString(for r: NSRange) -> String? {
        let c = counted.map { all.character(at: $0) }
        return NSMaxRange(r) > c.count ? nil : String(utf16CodeUnits: Array(c[r.location..<NSMaxRange(r)]), count: r.length)
    }
    override func accessibilitySelectedText() -> String? {
        let r = box.selectedRange(), s = all.substring(with: r)
        guard r.upperBound == all.length, s.hasSuffix(mark) else { return s }
        return String(s.reversed().drop { String($0) == mark || $0.isWhitespace }.reversed())
    }
    override func accessibilitySelectedTextRange() -> NSRange {
        let start = box.selectedRange().location
        return NSRange(location: counted.filter { $0 < start }.count, length: (accessibilitySelectedText()! as NSString).length)
    }
    override func setAccessibilitySelectedTextRange(_ r: NSRange) {
        let count = counted.count
        guard r.upperBound <= count else { return }
        /// The last place a position can be, but not past a picture.
        func place(_ p: Int) -> Int {
            let (first, last) = places(p)
            let picture = all.range(of: mark, range: NSRange(location: first, length: last - first)).location
            return picture == NSNotFound ? last : picture
        }
        let a = place(r.location)
        let z = r.length == 0 ? a : r.upperBound == count ? all.length : place(r.upperBound)
        box.setSelectedRange(NSRange(location: a, length: max(0, z - a)))
    }
    var parts: [NSAccessibilityElement] = []        // kept, or they're gone before they're read
    override func accessibilityChildren() -> [Any]? {
        var out: [NSAccessibilityElement] = []
        func add(_ role: NSAccessibility.Role, _ value: String?) {
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(role)
            e.setAccessibilityParent(self)
            e.setAccessibilityFrame(NSRect(x: 0, y: 0, width: 80, height: role == .image ? 60 : 14))
            if let value { e.setAccessibilityValue(value) }
            out.append(e)
        }
        for line in box.string.components(separatedBy: "\n") where !line.isEmpty {
            for (k, part) in line.components(separatedBy: mark).enumerated() {
                if k > 0 { add(.image, nil) }
                if !part.isEmpty { add(.staticText, part) }
            }
        }
        parts = out
        return out
    }
}

let chromeWindow = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
let chrome = ChromeBox(frame: chromeWindow.contentView!.bounds)
chromeWindow.contentView!.addSubview(chrome)
window.orderOut(nil)
chromeWindow.orderBack(nil)
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
AX.testBox = (AX.attr(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement])?.compactMap(textArea).first
check(AX.testBox.map { AX.children($0).count } != nil && AX.string(AX.testBox!, kAXValueAttribute) == chrome.shown, "can't read the Chrome-like box")

MockAnthropic.reply = toChinese
let one = "Please check this part.", two = "The hole is too small."
/// Translates part of a box and checks what's in it after.
func chromeCase(_ name: String, _ given: String, selected: Int? = nil, _ want: String) {
    fill(given, select: selected.map { NSRange(location: 0, length: $0) })
    let had = pictures()
    check(translate(), "\(name): not replaced; box has \(box.string.debugDescription)")
    check(box.string == want.replacingOccurrences(of: "#", with: mark), "\(name): box has \(box.string.debugDescription)")
    check(pictures().count == had.count && zip(pictures(), had).allSatisfy { $0 === $1 }, "\(name): the pictures changed")
    print("PASS Chrome: \(name)")
}
chromeCase("a picture with text on both sides", "\(one)\n#\n\(two)", "请检查这个零件。\n#\n孔太小了。")
chromeCase("more text below the selection", "\(one)\n#\n\(two)\nThanks", selected: 48, "请检查这个零件。\n#\n孔太小了。\nThanks")
chromeCase("a picture at the end of the box", "\(one)\n#", "请检查这个零件。\n#")
chromeCase("a picture right after the text, at the end", "\(one)#", "请检查这个零件。#")
chromeCase("two pictures in a row", "\(one)\n#\n#\n\(two)", "请检查这个零件。\n#\n#\n孔太小了。")
chromeCase("a picture with only an empty line after it", "\(one)\n#\n\n", "请检查这个零件。\n#\n\n")
chromeCase("text between pictures and one at the end", "\(one)\n#\n\(two)\n#", "请检查这个零件。\n#\n孔太小了。\n#")
fill("\(one)\n#\n\(two)\nThanks", select: NSRange(location: 7, length: 5))
check(controller.picturesInSelection() == nil, "a few words away from the picture counted as having it")
print("PASS Chrome: a selection away from the pictures goes the usual way")

chromeCase("two letters between pictures", "\(one)\n#\nOK\n#\nThanks", "请检查这个零件。\n#\n好的\n#\n谢谢")

/// A Command-Z as the keyboard sends it; true when the app takes it.
func commandZ(_ code: CGKeyCode = 6, _ flags: CGEventFlags = .maskCommand) -> Bool {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
    e.flags = flags
    e.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
    return controller.takesUndo(e, Int64(code), flags)
}
let three = "\(one)\n#\n\(two)\n#\nThanks"
func undoCase(_ name: String, _ act: () -> Void) {
    box.undoManager?.removeAllActions()
    fill(three)
    act()
}
undoCase("one Command-Z") {
    let was = box.string, had = pictures()
    check(translate() && box.string != was, "not replaced")
    check(commandZ(), "Command-Z wasn't taken")
    spin { !controller.takingBack }
    check(box.string == was && zip(pictures(), had).allSatisfy { $0 === $1 }, "after Command-Z the box has \(box.string.debugDescription)")
    check(!commandZ(), "a second Command-Z was taken")
}
undoCase("typing first") {
    check(translate(), "not replaced")
    check(!commandZ(8) && controller.pictureUndo != nil, "copying ended the undo")
    check(!commandZ(0, []) && !commandZ(), "Command-Z was taken after typing")
}
undoCase("typing somewhere else first") {
    let was = box.string, here = AX.testBox
    check(translate(), "not replaced")
    AX.testBox = AXUIElementCreateApplication(getpid())
    check(!commandZ(0, []) && !commandZ(), "Command-Z was taken from somewhere else")
    AX.testBox = here
    check(commandZ(), "typing somewhere else ended the undo")
    spin { !controller.takingBack }
    check(box.string == was, "after typing somewhere else and Command-Z the box has \(box.string.debugDescription)")
}
undoCase("a lost paste") {
    let was = box.string
    lostPaste = pastes + 2
    check(!translate(), "said it was replaced")
    lostPaste = 0
    check(box.string == was && !controller.editing, "after a lost paste the box has \(box.string.debugDescription)")
}
print("PASS one Command-Z takes it all back, and so does a paste that never lands")

let list = "Do this:\n• Check width\n• Count rolls\n#\nThanks"
MockAnthropic.reply = { toChinese($0).replacingOccurrences(of: "Do this:", with: "请做：").replacingOccurrences(of: "Check width", with: "检查宽度").replacingOccurrences(of: "Count rolls", with: "清点卷数") }
chromeCase("a list right above a picture", list, "请做：\n• 检查宽度\n• 清点卷数\n#\n谢谢")
let listed = "Do this:\n• Check width\n• Count rolls" as NSString, all = NSRange(location: 0, length: listed.length)
let lines = PictureSelection.listLines(all, Tidy(asWritten: "请做：\n- 检查宽度\n- 清点卷数"), in: listed)
check(lines?.map { listed.substring(with: $0.0) } == ["Do this:", "Check width", "Count rolls"] && lines?.map { $0.1.plain() } == ["请做：", "检查宽度", "清点卷数"], "list lines \(String(describing: lines))")
check(PictureSelection.listLines(all, Tidy(asWritten: "请做：\n- 检查宽度"), in: listed) == nil, "a list went line by line with a line missing")
check(PictureSelection.listLines(NSRange(location: 0, length: 5), Tidy(asWritten: "a\nb"), in: "a b\nc") == nil, "text with no list went line by line")
// a real list's first bullet isn't in the run
let item = PictureSelection.listLines(NSRange(location: 11, length: listed.length - 11), Tidy(asWritten: "• 检查宽度\n• 清点卷数"), in: listed)
check(item?.map { listed.substring(with: $0.0) } == ["Check width", "Count rolls"] && item?.map { $0.1.plain() } == ["检查宽度", "清点卷数"], "first item \(String(describing: item))")
/// The pastes for a real list whose last item has a picture in it.
func edits(_ tidied: Tidy, _ formatted: Bool) -> [String] {
    let split = Controller.PictureSplit(runs: [all, NSRange(location: listed.length, length: 0)], text: "", inItem: [true], lists: [true, false])
    return PictureEdit.edits([tidied, Tidy(asWritten: "")], runs: split.runs, in: listed, split: split, formatted: formatted)
        .map { listed.substring(with: $0.range) + " > " + ($0.html(true) ?? $0.text.plain()) }
}
check(edits(Tidy("Do:\n- Width\n- Rolls", summary: ""), true) == ["Do this: > Do:", "Check width > Width", "Count rolls > Rolls"], "\(edits(Tidy("Do:\n- Width\n- Rolls", summary: ""), true))")
for (t, formatted) in [(Tidy("Now\nDo:\n- Width\n- Rolls", summary: ""), true), (Tidy(asWritten: "Now\nDo:\n• Width\n• Rolls"), false)] {
    let got = edits(t, formatted)
    check(got.count == 2 && got[0].hasPrefix("Do this:\n• Check width > <p>Now</p>") && got[0].hasSuffix("<ul><li>Width</li></ul>") && got[1] == "Count rolls > Rolls", "\(got)")
}
print("PASS a list goes in line by line, or as a real list, and never inside the picture's item")
MockAnthropic.reply = toChinese

// Tidy up, with its answer put in as if Claude's check had come back
func offer(_ given: String, _ tidied: String) {
    fill(given)
    controller.element = AX.testBox
    controller.value = chrome.shown as NSString
    controller.issues = []
    controller.boxMapFor = nil
    controller.tidyCache[chrome.shown] = Tidy(tidied, summary: "")
    controller.tidyChecked.insert(chrome.shown)
}
offer("\(one)\n#", "Please check this part today.\n\n[picture 1]")
controller.applyTidy()
spin { !controller.editing }
check(box.string == "Please check this part today.\n\(mark)" && pictures().count == 1, "Tidy up: box has \(box.string.debugDescription)")
print("PASS Chrome: Tidy up keeps a picture at the end")
for (given, tidied) in [("\(two)\n#\n#", "The hole is small.\n\n[picture 1]"), (two, "The hole is small.\n\n[picture 1]"), ("\(two)\n#", "The hole is small.")] {
    offer(given, tidied)
    let was = box.string
    controller.applyTidy()
    check(!controller.editing && box.string == was, "Tidy up pasted an answer for other pictures")
    check(controller.tidy == nil && !controller.tidyChecked.contains(chrome.shown), "Tidy up won't check the message again")
}
print("PASS Tidy up checks again when the pictures changed but the text didn't")

let indented = "Steps:\n- One\n    - Deeper"
check(Tidy(asWritten: indented).plain() == indented, "indents lost: \(Tidy(asWritten: indented).plain().debugDescription)")
print("PASS indents stay")

if let clipboard { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(clipboard, forType: .string) }
